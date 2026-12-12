defmodule LiveLift.Component.Compiler do
  @moduledoc false

  alias LiveLift.Diagnostic

  @reserved_batch_keys ~w(__changed__ __proto__ constructor prototype flash uploads streams socket myself)a

  def action!(event, params, socket, [do: result], file, line)
      when is_binary(event) do
    action = action_unchecked!(event, params, socket, [do: result], file, line)
    validate_action!(action, file, line)
    action
  end

  def action!(_event, _params, _socket, _body, file, line), do: invalid_handler!(file, line)

  def action_unchecked!(event, params, socket, [do: result], file, line)
      when is_binary(event) do
    update =
      case result do
        {:{}, _, [:noreply, update]} -> update
        {:noreply, update} -> update
        _ -> invalid_handler!(file, line)
      end

    body = update_to_state!(update, socket, file, line)

    {body, uses_params} =
      try do
        rewrite_params(body, params)
      rescue
        error in ArgumentError ->
          Diagnostic.error!("E057", file, source_line(params, line), Exception.message(error))
      end

    name = String.to_atom(event)
    args = if uses_params, do: [:state, :event], else: :state

    if used_variable?(params, body) do
      Diagnostic.error!(
        "E057",
        file,
        line,
        "@client supports params[\"name\"] and Map.get(params, \"name\"); move other parameter handling to the server"
      )
    end

    {name, args, body}
  end

  def action_unchecked!(_event, _params, _socket, _body, file, line),
    do: invalid_handler!(file, line)

  def validate_action!({name, args, body}, file, line) do
    try do
      LiveLift.Client.Compiler.compile_action(name, args, body)
    rescue
      error in ArgumentError ->
        reason = Exception.message(error)

        expression_error!(file, line, reason)
    end
  end

  defp expression_error!(file, line, "unsupported client changeset" <> _ = reason) do
    if String.contains?(reason, " (E052):") do
      raise ArgumentError,
            "#{file}:#{line}: unsupported @client handler: #{reason} " <>
              "Remove the @client marker to move it to a server handler."
    end

    Diagnostic.error!("E052", file, line, "unsupported @client handler: #{reason}")
  end

  defp expression_error!(file, line, reason),
    do: Diagnostic.error!("E056", file, line, "unsupported @client handler: #{reason}")

  defp invalid_handler!(file, line) do
    Diagnostic.error!(
      "E055",
      file,
      line,
      "@client handler must return {:noreply, assign/update(socket, ...)}; move other handlers to the server"
    )
  end

  defp update_to_state!(
         {:|>, _, [source, {operation, meta, args}]},
         socket_arg,
         file,
         line
       )
       when operation in [:assign, :update, :assign_new] and is_list(args) do
    update_to_state!({operation, meta, [source | args]}, socket_arg, file, line)
  end

  defp update_to_state!(
         {:assign_new, meta, [source, field, {:fn, _, [{:->, _, [[], fallback]}]}]} = call,
         socket_arg,
         file,
         line
       )
       when is_atom(field) do
    validate_assign_key!(field, :assign_new, file, source_line(call, line))
    state = state_source!(source, socket_arg, file, line)
    fallback = rewrite_original_socket_assigns(fallback, socket_arg)
    {:__live_lift_assign_new__, meta, [state, field, fallback]}
  end

  defp update_to_state!({:assign_new, _, _} = update, _socket_arg, file, line) do
    Diagnostic.error!(
      "E055",
      file,
      source_line(update, line),
      "@client assign_new/3 requires an atom key and a zero-argument function; keep other callbacks on the server"
    )
  end

  defp update_to_state!(
         {:update, meta, [source, field, {:&, _, [expression]}]} = call,
         socket_arg,
         file,
         line
       )
       when is_atom(field) do
    validate_assign_key!(field, :update, file, source_line(call, line))
    state = state_source!(source, socket_arg, file, line)
    replacement = {{:., [], [state, field]}, [], []}

    expression =
      expression
      |> rewrite_original_socket_assigns(socket_arg)
      |> Macro.prewalk(fn
        {:&, _, [1]} -> replacement
        other -> other
      end)

    map_update(state, field, expression, meta)
  end

  defp update_to_state!(
         {:assign, meta, [source, field, expression]} = call,
         {socket_name, _, _} = socket_arg,
         file,
         line
       )
       when is_atom(field) do
    validate_assign_key!(field, :assign, file, source_line(call, line))
    state = state_source!(source, socket_arg, file, line)

    expression = rewrite_original_socket_assigns(expression, {socket_name, [], nil})

    map_update(state, field, expression, meta)
  end

  defp update_to_state!({:assign, meta, [source, batch]} = call, socket, file, line) do
    fields =
      case batch do
        {:%{}, _, entries} -> entries
        other -> other
      end

    with true <- Keyword.keyword?(fields),
         keys = Keyword.keys(fields),
         true <- Enum.uniq(keys) == keys and Enum.all?(keys, &batch_key?/1) do
      state = state_source!(source, socket, file, line)

      fields =
        Enum.map(fields, fn {key, value} ->
          {key, rewrite_original_socket_assigns(value, socket)}
        end)

      {:__live_lift_assign_many__, meta, [state, {:%{}, meta, fields}]}
    else
      false ->
        Diagnostic.error!(
          "E055",
          file,
          source_line(call, line),
          "@client assign/2 requires a literal map or keyword list with distinct, safe atom keys"
        )
    end
  end

  defp update_to_state!(update, _socket, file, line) do
    Diagnostic.error!(
      "E055",
      file,
      source_line(update, line),
      "@client supports assign/3, literal assign/2 and update/3; move other handlers to the server"
    )
  end

  defp validate_assign_key!(field, operation, file, line) do
    unless batch_key?(field) do
      Diagnostic.error!(
        "E055",
        file,
        line,
        "@client #{operation}/3 requires a safe, non-reserved atom key; keep reserved LiveView or LiveLift assigns on the server"
      )
    end
  end

  defp batch_key?(key) when key in @reserved_batch_keys, do: false

  defp batch_key?(key) do
    name = Atom.to_string(key)

    Regex.match?(~r/\A[a-zA-Z_][a-zA-Z0-9_]*\z/, name) and
      not String.starts_with?(name, "__live_lift_")
  end

  defp state_source!({name, _, context}, {name, _, _}, _file, _line)
       when is_atom(context) or is_nil(context),
       do: {:state, [], nil}

  defp state_source!(source, socket_arg, file, line),
    do: update_to_state!(source, socket_arg, file, line)

  defp map_update(state, field, expression, meta) do
    {:%{}, meta, [{:|, meta, [state, [{field, expression}]]}]}
  end

  defp rewrite_original_socket_assigns(expression, {socket_name, _, _}) do
    Macro.prewalk(expression, fn
      {{:., _, [{{:., _, [{^socket_name, _, _}, :assigns]}, _, []}, key]}, _, []}
      when is_atom(key) ->
        # The lexical socket remains the original argument after an earlier pipe step.
        {{:., [], [{:state, [], nil}, key]}, [], []}

      other ->
        other
    end)
  end

  defp rewrite_params(body, {name, _, _}) when is_atom(name) and name != :%{} do
    Macro.prewalk(body, false, fn
      node, used ->
        case params_path(node, name) do
          {:ok, [_ | _] = path} -> {event_param(path), true}
          _ -> {node, used}
        end
    end)
  end

  defp rewrite_params(body, {:%{}, _, fields}) when is_list(fields) do
    bindings = pattern_bindings(fields, [])

    if length(bindings) != length(Enum.uniq_by(bindings, &elem(&1, 0))) do
      raise ArgumentError, "@client event pattern binds the same variable twice"
    end

    if bindings == [] do
      {body, false}
    else
      reads =
        Enum.map(bindings, fn {_, path} -> event_param(Enum.map(path, &{:required, &1})) end)

      indices = bindings |> Enum.with_index() |> Map.new(fn {{name, _}, i} -> {name, i} end)

      body = rewrite_bound_params(body, indices)

      {{:__live_lift_bind_params__, [line: source_line(body, nil)], [reads, body]}, true}
    end
  end

  defp rewrite_params(body, _params), do: {body, false}

  defp rewrite_bound_params(ast, indices) when map_size(indices) == 0, do: ast

  defp rewrite_bound_params({:fn, meta, clauses}, indices) when is_list(clauses) do
    {:fn, meta, Enum.map(clauses, &rewrite_clause(&1, indices))}
  end

  defp rewrite_bound_params({:case, meta, [subject, [do: clauses]]}, indices)
       when is_list(clauses) do
    {:case, meta,
     [
       rewrite_bound_params(subject, indices),
       [do: Enum.map(clauses, &rewrite_clause(&1, indices))]
     ]}
  end

  defp rewrite_bound_params({name, _, context} = node, indices)
       when is_atom(name) and is_atom(context) do
    case Map.fetch(indices, name) do
      {:ok, index} -> {:__live_lift_bound_param__, [], [index]}
      :error -> node
    end
  end

  defp rewrite_bound_params({form, meta, args}, indices) when is_list(args) do
    {rewrite_bound_params(form, indices), meta,
     Enum.map(args, &rewrite_bound_params(&1, indices))}
  end

  defp rewrite_bound_params({left, right}, indices) do
    {rewrite_bound_params(left, indices), rewrite_bound_params(right, indices)}
  end

  defp rewrite_bound_params(list, indices) when is_list(list) do
    Enum.map(list, &rewrite_bound_params(&1, indices))
  end

  defp rewrite_bound_params(other, _indices), do: other

  defp rewrite_clause({:->, meta, [[{:when, guard_meta, args}], clause_body]}, indices)
       when is_list(args) and length(args) >= 2 do
    {patterns, [guard]} = Enum.split(args, -1)
    inner_indices = Map.drop(indices, pattern_variables(patterns))

    {:->, meta,
     [
       [{:when, guard_meta, patterns ++ [rewrite_bound_params(guard, inner_indices)]}],
       rewrite_bound_params(clause_body, inner_indices)
     ]}
  end

  defp rewrite_clause({:->, meta, [patterns, clause_body]}, indices) when is_list(patterns) do
    inner_indices = Map.drop(indices, pattern_variables(patterns))
    {:->, meta, [patterns, rewrite_bound_params(clause_body, inner_indices)]}
  end

  defp rewrite_clause(other, indices), do: rewrite_bound_params(other, indices)

  defp pattern_variables({:^, _, [_]}), do: []
  defp pattern_variables({:_, _, context}) when is_atom(context), do: []
  defp pattern_variables({name, _, context}) when is_atom(name) and is_atom(context), do: [name]

  defp pattern_variables({:=, _, [left, right]}),
    do: pattern_variables(left) ++ pattern_variables(right)

  defp pattern_variables({:|, _, [head, tail]}),
    do: pattern_variables(head) ++ pattern_variables(tail)

  defp pattern_variables({:%{}, _, entries}) when is_list(entries),
    do: Enum.flat_map(entries, fn {_key, value} -> pattern_variables(value) end)

  defp pattern_variables({:{}, _, items}) when is_list(items),
    do: Enum.flat_map(items, &pattern_variables/1)

  defp pattern_variables({left, right}),
    do: pattern_variables(left) ++ pattern_variables(right)

  defp pattern_variables(list) when is_list(list),
    do: Enum.flat_map(list, &pattern_variables/1)

  defp pattern_variables(_other), do: []

  defp params_path({var, _, context}, name)
       when var == name and (is_atom(context) or is_nil(context)),
       do: {:ok, []}

  defp params_path({{:., _, [Access, :get]}, _, [source, key]}, name) when is_binary(key),
    do: append_param_path(source, name, {:access, key})

  defp params_path(
         {{:., _, [{:__aliases__, _, [:Map]}, :get]}, _, [source, key]},
         name
       )
       when is_binary(key),
       do: append_param_path(source, name, {:map, key})

  defp params_path(_node, _name), do: :error

  defp append_param_path(source, name, segment) do
    case params_path(source, name) do
      {:ok, path} -> {:ok, path ++ [segment]}
      _ -> :error
    end
  end

  defp pattern_bindings(fields, prefix) do
    Enum.flat_map(fields, fn
      {key, {name, _, context}}
      when is_binary(key) and is_atom(name) and (is_atom(context) or is_nil(context)) ->
        [{name, prefix ++ [key]}]

      {key, {:%{}, _, nested}} when is_binary(key) and is_list(nested) and nested != [] ->
        pattern_bindings(nested, prefix ++ [key])

      _ ->
        raise ArgumentError,
              "@client supports string-key event map patterns up to four segments; move other patterns to a server handler"
    end)
  end

  defp event_param(path) when is_list(path) do
    unless length(path) in 1..4 and
             Enum.all?(path, fn {_mode, key} ->
               Regex.match?(~r/^[a-zA-Z_][a-zA-Z0-9_]*\z/, key) and
                 key not in ~w(__proto__ constructor prototype _live_lift_seq)
             end) do
      names = Enum.map_join(path, ".", &elem(&1, 1))
      raise ArgumentError, "unsupported @client event parameter path: #{names}"
    end

    root = {{:., [], [{:event, [], nil}, :params]}, [], []}

    Enum.reduce(path, root, fn
      {:required, key}, source -> {{:., [], [source, String.to_atom(key)]}, [], []}
      {mode, key}, source -> {:__live_lift_param_read__, [], [source, key, mode]}
    end)
  end

  defp source_line({_, meta, _}, fallback) when is_list(meta),
    do: Keyword.get(meta, :line, fallback)

  defp source_line(_, fallback), do: fallback

  defp used_variable?({name, _, context}, ast)
       when is_atom(name) and (is_atom(context) or is_nil(context)) do
    {_ast, found} =
      Macro.prewalk(ast, false, fn
        {^name, _, variable_context} = node, _found
        when is_atom(variable_context) or is_nil(variable_context) ->
          {node, true}

        node, found ->
          {node, found}
      end)

    found
  end

  defp used_variable?(_, _), do: false
end

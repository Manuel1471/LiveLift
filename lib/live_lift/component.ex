defmodule LiveLift.Component do
  @moduledoc false

  alias LiveLift.Diagnostic
  alias LiveLift.Component.{ProcessTimer, TemplateSource, Timer}

  def on_definition(env, :def, :render, [_assigns], _guards, body) do
    if Module.get_attribute(env.module, :client) in [true, :local] do
      Diagnostic.error!(
        "E055",
        env.file,
        env.line,
        "@client must precede handle_event/3, not render/1"
      )
    end

    Module.put_attribute(env.module, :live_lift_render, {body, env.file, env.line})
  end

  def on_definition(env, :def, :handle_event, [event, params, socket], guards, body) do
    if is_binary(event), do: Module.put_attribute(env.module, :live_lift_literal_events, event)
    mode = Module.get_attribute(env.module, :client)

    if mode in [true, :local] do
      unless is_binary(event) and guards == [] do
        Diagnostic.error!(
          "E055",
          env.file,
          env.line,
          "@client requires a literal event name and no guard; move this handler to the server"
        )
      end

      timer =
        Timer.extract(body, params, socket, env) ||
          ProcessTimer.extract(body, params, socket, env)

      if timer && mode == :local do
        Diagnostic.error!("E055", env.file, env.line, "timers require @client true")
      end

      action =
        if timer do
          {String.to_atom(event), :state, {:state, [], nil}}
        else
          LiveLift.Component.Compiler.action_unchecked!(
            event,
            params,
            socket,
            body,
            env.file,
            env.line
          )
        end

      Module.put_attribute(
        env.module,
        :live_lift_marked_actions,
        {event, action, timer, env.file, env.line, mode}
      )
    end

    Module.delete_attribute(env.module, :client)
  end

  def on_definition(env, :def, :handle_info, [message, socket], guards, body) do
    if Module.get_attribute(env.module, :client) in [true, :local] do
      Diagnostic.error!(
        "E059",
        env.file,
        env.line,
        "mark the scheduling handle_event/3; LiveLift derives the referenced handle_info/2"
      )
    end

    Module.put_attribute(
      env.module,
      :live_lift_info_callbacks,
      {message, socket, guards, body, env.file, env.line}
    )
  end

  def on_definition(env, kind, name, [assigns_arg], guards, body)
      when kind in [:def, :defp] and is_atom(name) do
    if Module.get_attribute(env.module, :client) in [true, :local] do
      Diagnostic.error!(
        "E055",
        env.file,
        env.line,
        "@client must precede handle_event/3, not #{name}; move this handler to the server"
      )
    end

    if guards == [] and match?([do: {:sigil_H, _, _}], body) do
      unless plain_assigns_arg?(assigns_arg) do
        Diagnostic.error!(
          "E062",
          env.file,
          env.line,
          "client function component .#{name} cannot pattern match on assigns; accept a plain assigns argument or move it to the server"
        )
      end

      Module.put_attribute(
        env.module,
        :live_lift_local_components,
        {Atom.to_string(name), body, env.file, env.line}
      )
    else
      if kind == :defp do
        Module.put_attribute(
          env.module,
          :live_lift_local_helpers,
          {name, [assigns_arg], guards, body, env.file, env.line}
        )
      end
    end
  end

  def on_definition(env, :defp, name, args, guards, body) when is_atom(name) and is_list(args) do
    if Module.get_attribute(env.module, :client) in [true, :local] do
      Diagnostic.error!(
        "E055",
        env.file,
        env.line,
        "@client must precede handle_event/3, not #{name}; move this handler to the server"
      )
    end

    Module.put_attribute(
      env.module,
      :live_lift_local_helpers,
      {name, args, guards, body, env.file, env.line}
    )
  end

  def on_definition(env, _kind, name, _args, _guards, _body) do
    if Module.get_attribute(env.module, :client) in [true, :local] do
      Diagnostic.error!(
        "E055",
        env.file,
        env.line,
        "@client must precede handle_event/3, not #{name}; move this handler to the server"
      )
    end
  end

  defmacro __before_compile__(env) do
    actions = env.module |> Module.get_attribute(:live_lift_marked_actions) |> Enum.reverse()
    events = Enum.map(actions, &elem(&1, 0))
    # Use compile-time labels, never request-provided strings, for metric dimensions.
    telemetry_labels =
      Map.new(Module.get_attribute(env.module, :live_lift_literal_events), &{&1, &1})

    render = Module.get_attribute(env.module, :live_lift_render)

    local_components =
      env.module
      |> Module.get_attribute(:live_lift_local_components)
      |> Enum.reverse()
      |> TemplateSource.local_components!()

    if Module.get_attribute(env.module, :client) in [true, :local] do
      Diagnostic.error!(
        "E055",
        env.file,
        env.line,
        "@client must precede handle_event/3; no handler followed the marker"
      )
    end

    if actions == [] do
      Diagnostic.error!(
        "E055",
        env.file,
        env.line,
        "use LiveLift requires at least one @client handle_event/3"
      )
    end

    if event = List.first(events -- Enum.uniq(events)) do
      [_, duplicate | _] = Enum.filter(actions, &(elem(&1, 0) == event))
      {event, _, _, file, line, _mode} = duplicate

      Diagnostic.error!(
        "E055",
        file,
        line,
        "multiple marked handler clauses for #{inspect(event)}"
      )
    end

    {source, template_file, line, template_line} = render_template!(render, env)

    template =
      LiveLift.Template.compile_liveview(
        source,
        template_file,
        events,
        local_components,
        template_line
      )

    helpers = env.module |> Module.get_attribute(:live_lift_local_helpers) |> Enum.reverse()

    action_tuples =
      Enum.map(actions, fn {_event, {name, args, body}, _timer, file, line, _mode} ->
        expanded = LiveLift.Component.Helpers.expand!(body, helpers, file, line)
        action = {name, args, expanded}
        LiveLift.Component.Compiler.validate_action!(action, file, line)
        action
      end)

    action_sources =
      Map.new(actions, fn {event, _action, _timer, file, line, _mode} ->
        {event, {file, line}}
      end)

    callbacks = env.module |> Module.get_attribute(:live_lift_info_callbacks) |> Enum.reverse()

    timers =
      for {event, _action, {timer, line}, file, _, _mode} <- actions,
          into: %{},
          do: {event, {resolve_timer(timer, callbacks, helpers, file, line), line}}

    state_actions =
      action_tuples ++ for {_event, {%{action: action}, _line}} <- timers, do: action

    local_actions = local_actions!(actions, action_tuples, timers)

    fields =
      Enum.uniq(
        state_fields(template, state_actions) ++ Enum.flat_map(local_actions, &elem(&1, 1))
      )

    optional_fields = optional_state_fields(state_actions)

    timers =
      Map.new(
        for {event, {timer, line}} <- timers do
          Timer.validate!(timer, fields, env, line)
          {event, timer}
        end
      )

    lifecycle =
      if live_view?(env.module) do
        live_view_wrappers(env.module, map_size(timers) > 0)
      else
        [component_mount_wrapper(env.module), update_wrapper(env.module, map_size(timers) > 0)]
      end

    event_timer =
      if map_size(timers) > 0,
        do: quote(do: Map.get(__live_lift_component_timers__(), event)),
        else: nil

    quote do
      unquote_splicing(lifecycle)
      unquote(async_wrapper(env.module))

      @doc false
      def __live_lift_module_name__, do: unquote(inspect(env.module))

      @doc false
      def __live_lift_client_actions__, do: unquote(Macro.escape(action_tuples))

      @doc false
      def __live_lift_action_sources__, do: unquote(Macro.escape(action_sources))

      @doc false
      def __live_lift_local_actions__, do: unquote(Macro.escape(local_actions))

      @doc false
      def __live_lift_component_timers__, do: unquote(Macro.escape(timers))

      @doc false
      def __live_lift_client_template__, do: unquote(Macro.escape(template))

      @doc false
      def __live_lift_template_source__, do: {unquote(template_file), unquote(line)}

      @doc false
      def __live_lift_component_fields__, do: unquote(fields)

      @doc false
      def __live_lift_component_optional_fields__, do: unquote(optional_fields)

      defoverridable render: 1

      def render(var!(assigns)) do
        inner = super(var!(assigns))

        if LiveLift.Component.enabled?(__MODULE__, var!(assigns)) do
          state =
            LiveLift.Component.state_and_encode!(
              var!(assigns),
              __live_lift_component_fields__(),
              __live_lift_component_optional_fields__()
            )

          var!(assigns) =
            var!(assigns)
            |> Phoenix.Component.assign(:live_lift_inner, inner)
            |> Phoenix.Component.assign(
              :live_lift_dom_id,
              Map.get(var!(assigns), :__live_lift_dom_id, var!(assigns)[:id])
            )
            |> Phoenix.Component.assign(
              :live_lift_state_json,
              Jason.encode!(state)
            )
            |> Phoenix.Component.assign(
              :live_lift_revision,
              Map.get(var!(assigns), :__live_lift_revision, 0)
            )
            |> Phoenix.Component.assign(
              :live_lift_ack_seq,
              Map.get(var!(assigns), :__live_lift_ack_seq, 0)
            )

          ~H"""
          <div
            id={@live_lift_dom_id}
            phx-hook="LiveLift"
            phx-update="ignore"
            data-live-lift-mode="component"
            data-live-lift-module={__live_lift_module_name__()}
            data-live-lift-state={@live_lift_state_json}
            data-live-lift-server-fields="[]"
            data-live-lift-server-revision={@live_lift_revision}
            data-live-lift-ack-seq={@live_lift_ack_seq}
            data-live-lift-instance={Map.get(assigns, :__live_lift_instance)}
            data-live-lift-reconnect-conflict={LiveLift.Component.reconnect_conflict()}
            data-live-lift-timers={LiveLift.Component.timer_snapshot(var!(assigns))}
          >{@live_lift_inner}</div>
          """
        else
          inner
        end
      end

      defoverridable handle_event: 3

      def handle_event(event, params, socket) do
        if not LiveLift.Component.enabled?(__MODULE__, socket.assigns) do
          LiveLift.Component.handle_disabled(event, params, socket, unquote(events), fn ->
            super(event, params, socket)
          end)
        else
          LiveLift.Component.handle_marked_or_server(
            event,
            Map.get(unquote(Macro.escape(telemetry_labels)), event, :other),
            params,
            socket,
            __MODULE__,
            unquote(events),
            __live_lift_component_fields__(),
            __live_lift_component_optional_fields__(),
            unquote(event_timer),
            fn -> super(event, params, socket) end
          )
        end
      end
    end
  end

  defp plain_assigns_arg?(
         {:=, _,
          [
            {{:., _, [Phoenix.Component.Declarative, :__pattern__!]}, _, [_kind, {:_, _, _}]},
            arg
          ]}
       ),
       do: plain_assigns_arg?(arg)

  defp plain_assigns_arg?({name, _, context})
       when is_atom(name) and (is_atom(context) or is_nil(context)),
       do: true

  defp plain_assigns_arg?(_), do: false

  defp live_view?(module),
    do: Phoenix.LiveView in (Module.get_attribute(module, :behaviour) || [])

  defp resolve_timer(%{message: _} = timer, callbacks, helpers, file, line),
    do: ProcessTimer.compile!(timer, callbacks, helpers, file, line)

  defp resolve_timer(timer, _callbacks, _helpers, _file, _line), do: timer

  defp component_mount_wrapper(module) do
    if Module.defines?(module, {:mount, 1}, :def) do
      quote do
        defoverridable mount: 1

        def mount(socket) do
          LiveLift.Component.mount_instance(super(socket))
        end
      end
    else
      quote do
        def mount(socket), do: LiveLift.Component.mount_instance({:ok, socket})
      end
    end
  end

  defp async_wrapper(module) do
    if Module.defines?(module, {:handle_async, 3}, :def) do
      quote do
        defoverridable handle_async: 3

        def handle_async(name, result, socket) do
          LiveLift.Component.sync_view_callback(super(name, result, socket), socket, __MODULE__)
        end
      end
    end
  end

  defp live_view_wrappers(module, timed?) do
    mount =
      if Module.defines?(module, {:mount, 3}, :def) do
        quote do
          defoverridable mount: 3

          def mount(params, session, socket) do
            LiveLift.Component.mount_view_instance(super(params, session, socket), __MODULE__)
          end
        end
      else
        quote do
          def mount(_params, _session, socket) do
            LiveLift.Component.mount_view_instance({:ok, socket}, __MODULE__)
          end
        end
      end

    params =
      if Module.defines?(module, {:handle_params, 3}, :def) do
        quote do
          defoverridable handle_params: 3

          def handle_params(params, url, socket) do
            LiveLift.Component.sync_view_callback(
              super(params, url, socket),
              socket,
              __MODULE__
            )
          end
        end
      end

    [mount, params, live_view_message_wrapper(module, timed?)]
  end

  defp live_view_message_wrapper(module, timed?) do
    if Module.defines?(module, {:handle_info, 2}, :def) do
      timer_delivery =
        if timed? do
          quote do
            def handle_info({:__live_lift_timer, id, token}, socket) when is_reference(token) do
              case LiveLift.Component.Timer.take_delivery(socket, id, token) do
                {:ok, %{message: message}, updated} ->
                  LiveLift.Component.sync_view_callback(
                    super(message, updated),
                    socket,
                    __MODULE__
                  )

                :error ->
                  {:noreply, socket}
              end
            end
          end
        end

      quote do
        defoverridable handle_info: 2
        unquote(timer_delivery)

        def handle_info(message, socket) do
          LiveLift.Component.sync_view_callback(super(message, socket), socket, __MODULE__)
        end
      end
    end
  end

  defp update_wrapper(module, timed?) do
    cond do
      Module.defines?(module, {:update_many, 1}, :def) ->
        quote do
          defoverridable update_many: 1

          def update_many(entries) do
            LiveLift.Component.sync_updates(super(entries), entries, __MODULE__)
          end
        end

      Module.defines?(module, {:update, 2}, :def) ->
        quote do
          defoverridable update: 2

          def update(assigns, socket) do
            LiveLift.Component.sync_update(super(assigns, socket), socket, __MODULE__, assigns)
          end
        end

      true ->
        assign =
          if timed?,
            do: quote(do: LiveLift.Component.Timer.update(assigns, socket)),
            else: quote(do: Phoenix.Component.assign(socket, assigns))

        quote do
          def update(assigns, socket) do
            result = {:ok, unquote(assign)}
            LiveLift.Component.sync_update(result, socket, __MODULE__, assigns)
          end
        end
    end
  end

  @doc false
  def sync_update({:ok, %Phoenix.LiveView.Socket{} = next}, previous, module, incoming),
    do: {:ok, sync_updated_socket(next, previous, module, incoming)}

  def sync_update(result, _previous, _module, _incoming), do: result

  @doc false
  def sync_updates(results, entries, module)
      when is_list(results) and length(results) == length(entries) do
    Enum.zip_with(results, entries, fn
      %Phoenix.LiveView.Socket{} = next, {incoming, previous} ->
        sync_updated_socket(next, previous, module, incoming)

      other, _entry ->
        other
    end)
  end

  def sync_updates(results, _entries, _module), do: results

  defp sync_updated_socket(next, previous, module, incoming) do
    next = LiveLift.Rollout.admit(next, module, incoming)

    cond do
      not enabled?(module, next.assigns) ->
        next

      not Map.get(previous.assigns, :__live_lift_updated, false) ->
        Phoenix.Component.assign(next, :__live_lift_updated, true)

      true ->
        if changed_projection?(next, previous, module), do: advance_revision(next), else: next
    end
  end

  defp changed_projection?(next, previous, module) do
    fields = module.__live_lift_component_fields__()

    Timer.timers(next.assigns) != Timer.timers(previous.assigns) or
      not projection_equal?(fields, next.assigns, previous.assigns)
  end

  defp projection_equal?([], _next_assigns, _prev_assigns), do: true

  defp projection_equal?([field | rest], next_assigns, prev_assigns) do
    case {Map.fetch(next_assigns, field), Map.fetch(prev_assigns, field)} do
      {{:ok, a}, {:ok, b}} ->
        strict_equal?(a, b) and projection_equal?(rest, next_assigns, prev_assigns)

      {:error, :error} ->
        projection_equal?(rest, next_assigns, prev_assigns)

      _ ->
        false
    end
  end

  @doc false
  def strict_equal?(a, b) when is_float(a) and is_float(b), do: <<a::float>> == <<b::float>>
  def strict_equal?(a, b) when is_list(a) and is_list(b), do: strict_list_equal?(a, b)

  def strict_equal?(a, b) when is_map(a) and is_map(b) do
    map_size(a) == map_size(b) and strict_map_equal?(:maps.iterator(a), b)
  end

  def strict_equal?(a, b), do: a === b

  defp strict_list_equal?([], []), do: true

  defp strict_list_equal?([a | rest_a], [b | rest_b]),
    do: strict_equal?(a, b) and strict_list_equal?(rest_a, rest_b)

  defp strict_list_equal?(_, _), do: false

  defp strict_map_equal?(iter, b) do
    case :maps.next(iter) do
      {key, val_a, next_iter} ->
        case b do
          %{^key => val_b} -> strict_equal?(val_a, val_b) and strict_map_equal?(next_iter, b)
          _ -> false
        end

      :none ->
        true
    end
  end

  defp advance_revision(socket) do
    revision = Map.get(socket.assigns, :__live_lift_revision, 0) + 1
    Phoenix.Component.assign(socket, :__live_lift_revision, revision)
  end

  @doc false
  def timer_snapshot(assigns) do
    if Map.has_key?(assigns, :__live_lift_timers), do: Jason.encode!(Timer.snapshot(assigns))
  end

  @doc false
  def mount_instance({:ok, socket}), do: {:ok, put_instance(socket)}

  def mount_instance({:ok, socket, options}), do: {:ok, put_instance(socket), options}

  @doc false
  def mount_view_instance({:ok, socket}, module), do: {:ok, put_view_instance(socket, module)}

  def mount_view_instance({:ok, socket, options}, module),
    do: {:ok, put_view_instance(socket, module), options}

  defp put_view_instance(socket, module),
    do:
      socket
      |> put_instance()
      |> LiveLift.Rollout.admit(module, %{})
      |> Phoenix.Component.assign(:__live_lift_dom_id, "#{socket.id}-lift")

  @doc false
  def sync_view_callback({:noreply, next} = result, previous, module) do
    if enabled?(module, next.assigns) and changed_projection?(next, previous, module) do
      {:noreply, advance_revision(next)}
    else
      result
    end
  end

  def sync_view_callback(result, _previous, _module), do: result

  defp put_instance(socket) do
    instance = Base.url_encode64(:crypto.strong_rand_bytes(16), padding: false)
    Phoenix.Component.assign(socket, :__live_lift_instance, instance)
  end

  @doc false
  def reconnect_conflict do
    case Application.get_env(:live_lift, :reconnect_conflict, :replay_offline) do
      :replay_offline -> "replay_offline"
      :discard -> "discard"
      _ -> raise ArgumentError, "LiveLift reconnect_conflict must be :replay_offline or :discard"
    end
  end

  @doc false
  def handle_marked_or_server(
        event,
        telemetry_label,
        params,
        socket,
        component,
        events,
        fields,
        optional,
        timer,
        original
      ) do
    marked? = event in events
    started = System.monotonic_time()

    try do
      {result, outcome} =
        if marked? do
          sequence = LiveLift.Component.sequence!(params)
          previous = Map.get(socket.assigns, :__live_lift_ack_seq, 0)

          cond do
            sequence > 0 and sequence <= previous ->
              {LiveLift.Component.acknowledge_duplicate(socket, fields, optional), :duplicate}

            sequence > previous + 1 ->
              {:reply, snapshot, ^socket} =
                LiveLift.Component.acknowledge_duplicate(socket, fields, optional)

              {{:reply, Map.put(snapshot, :expected_seq, previous + 1), socket}, :gap}

            true ->
              result =
                if timer, do: Timer.schedule(socket, event, sequence, timer), else: original.()

              ack = if sequence == 0, do: previous, else: sequence
              {LiveLift.Component.reply!(result, ack, fields, optional), :ok}
          end
        else
          result = original.()
          {LiveLift.Component.sync_unmarked(result, socket, fields, optional), :ok}
        end

      emit_event(started, component, telemetry_label, marked?, outcome)
      result
    rescue
      error ->
        emit_event(started, component, telemetry_label, marked?, :error)
        reraise error, __STACKTRACE__
    end
  end

  defp emit_event(started, component, event, marked?, outcome) do
    :telemetry.execute(
      [:live_lift, :component, :event],
      %{duration: System.monotonic_time() - started},
      %{component: component, event: event, marked?: marked?, outcome: outcome}
    )
  end

  @doc false
  def enabled?(module) do
    Application.get_env(:live_lift, :enabled, true) != false and
      module not in Application.get_env(:live_lift, :disabled_components, [])
  end

  @doc false
  def enabled?(module, assigns) do
    enabled?(module) and LiveLift.Rollout.admitted?(assigns, module)
  end

  @doc false
  def handle_disabled(event, %{"_live_lift_seq" => _} = params, socket, events, original) do
    if event in events do
      sequence = sequence!(params)
      previous = Map.get(socket.assigns, :__live_lift_ack_seq, 0)

      cond do
        sequence == 0 ->
          original.()

        sequence == previous + 1 ->
          case original.() do
            {:noreply, updated} ->
              updated =
                updated
                |> advance_revision()
                |> Phoenix.Component.assign(:__live_lift_ack_seq, sequence)

              {:reply, %{disabled: true}, updated}

            other ->
              other
          end

        true ->
          # Retried and out-of-order optimistic actions must not change the
          # authoritative state while this client switches back to LiveView.
          {:reply, %{disabled: true}, socket}
      end
    else
      original.()
    end
  end

  def handle_disabled(_event, _params, _socket, _events, original), do: original.()

  defp render_template!(nil, env), do: render_template!({nil, env.file, env.line}, env)

  defp render_template!({body, definition_file, line}, env) do
    # Phoenix sets @file on its generated render and registers the same
    # template as an external resource. Keep Phoenix's implementation via super.
    with false <- definition_file == env.file,
         template when is_binary(template) <-
           TemplateSource.colocated_path(env.file, inspect(env.module)),
         ^template <- Path.expand(definition_file),
         true <-
           Enum.any?(Module.get_attribute(env.module, :external_resource), fn path ->
             Path.expand(path) == template
           end) do
      {File.read!(template), template, 1, 1}
    else
      _ ->
        {source, line, template_line} = TemplateSource.literal!(body, env.file, line)
        {source, env.file, line, template_line}
    end
  end

  @doc false
  def state_fields(tree, actions) do
    action_fields =
      Enum.flat_map(actions, fn {_name, _arg, body} ->
        {_body, fields} =
          Macro.prewalk(body, [], fn
            {{:., _, [{:state, _, _}, field]}, _, []} = node, acc when is_atom(field) ->
              {node, [Atom.to_string(field) | acc]}

            node, acc ->
              {node, acc}
          end)

        fields
      end)

    tree
    |> collect_fields(
      action_fields ++ Enum.map(optional_state_fields(actions), &Atom.to_string/1)
    )
    |> Enum.uniq()
    |> Enum.map(&String.to_atom/1)
  end

  defp local_actions!(definitions, actions, timers) do
    {local, synced} =
      definitions
      |> Enum.zip(actions)
      |> Enum.split_with(fn {{_, _, _, _, _, mode}, _} -> mode == :local end)

    if local == [] do
      %{}
    else
      synced_actions =
        Enum.map(synced, &elem(&1, 1)) ++
          for {_event, {%{action: action}, _line}} <- timers, do: action

      timer_writes =
        for {_event, {%{patch: patch}, _line}} <- timers, field <- Map.keys(patch), do: field

      synced_fields =
        MapSet.new(
          state_fields([], synced_actions) ++
            Enum.flat_map(synced_actions, fn {_, _, body} -> written_fields(body) end) ++
            timer_writes
        )

      Map.new(local, fn {{event, _, _, file, line, _}, {_, _, body}} ->
        writes = body |> written_fields() |> Enum.uniq()

        case Enum.find(writes, &MapSet.member?(synced_fields, &1)) do
          nil ->
            {event, writes}

          field ->
            Diagnostic.error!(
              "E055",
              file,
              line,
              "@client :local field #{inspect(field)} is also used by a synchronized action; use separate assigns"
            )
        end
      end)
    end
  end

  defp written_fields({:%{}, _, [{:|, _, [source, fields]}]}),
    do: Keyword.keys(fields) ++ written_fields(source)

  defp written_fields({:__live_lift_assign_new__, _, [source, field, _]}),
    do: [field | written_fields(source)]

  defp written_fields({:__live_lift_assign_many__, _, [source, {:%{}, _, fields}]}),
    do: Keyword.keys(fields) ++ written_fields(source)

  defp written_fields({:__live_lift_bind_params__, _, [_reads, body]}),
    do: written_fields(body)

  defp written_fields(_), do: []

  defp optional_state_fields(actions) do
    actions
    |> Enum.flat_map(fn {_name, _arg, body} ->
      {_body, fields} =
        Macro.prewalk(body, [], fn
          {:__live_lift_assign_new__, _, [_source, field, _fallback]} = node, acc
          when is_atom(field) ->
            {node, [field | acc]}

          {:__live_lift_assign_many__, _, [_source, {:%{}, _, fields}]} = node, acc ->
            {node, Keyword.keys(fields) ++ acc}

          node, acc ->
            {node, acc}
        end)

      fields
    end)
    |> Enum.uniq()
  end

  defp collect_fields(%{type: "path", root: "state", fields: [field | _]}, acc),
    do: [field | acc]

  defp collect_fields(map, acc) when is_map(map) do
    Enum.reduce(Map.values(map), acc, &collect_fields/2)
  end

  defp collect_fields(list, acc) when is_list(list), do: Enum.reduce(list, acc, &collect_fields/2)
  defp collect_fields(_value, acc), do: acc

  @doc false
  def state!(assigns, fields, optional \\ []) do
    assigns
    |> extract_state!(fields, optional)
    |> LiveLift.State.validate!()
  end

  @doc false
  def state_and_encode!(assigns, fields, optional \\ []) do
    assigns
    |> extract_state!(fields, optional)
    |> LiveLift.State.validate_and_encode!()
  end

  defp extract_state!(assigns, fields, optional) do
    Enum.reduce(fields, %{}, fn field, acc ->
      case Map.fetch(assigns, field) do
        {:ok, value} -> Map.put(acc, field, value)
        :error -> if field in optional, do: acc, else: Map.fetch!(assigns, field)
      end
    end)
  end

  @doc false
  def sequence!(params) when is_map(params) do
    validate_event_payload!(params)

    seq = Map.get(params, "_live_lift_seq", 0)

    unless is_integer(seq) and seq >= 0 and seq <= 9_007_199_254_740_991 do
      raise ArgumentError, "invalid LiveLift event sequence"
    end

    seq
  end

  def sequence!(_params), do: raise(ArgumentError, "LiveLift event params must be a map")

  # Charge the native form path as one leaf with dot separators without
  # traversing an unbounded list or allocating a joined copy. Keep the
  # original params untouched for the application's handler.
  defp validate_event_payload!(%{"_target" => target} = params)
       when not is_map_key(params, "_live_lift_seq") and is_list(target) do
    bytes = target_bytes!(target, 0, byte_size("_target"))
    validate_event_params!(Map.delete(params, "_target"), 0, {1, bytes})
  end

  defp validate_event_payload!(params),
    do: validate_event_params!(Map.delete(params, "_live_lift_seq"), 0, {0, 0})

  defp target_bytes!([], count, bytes) when count > 0, do: bytes

  defp target_bytes!([segment | rest], count, bytes) when is_binary(segment) and count < 4 do
    next = event_bytes!(bytes + byte_size(segment) + if(count == 0, do: 0, else: 1))
    unless String.valid?(segment), do: unsupported_param!("_target")
    target_bytes!(rest, count + 1, next)
  end

  defp target_bytes!(_, _, _), do: unsupported_param!("_target")

  defp event_bytes!(bytes) when bytes <= 65_536, do: bytes
  defp event_bytes!(_), do: raise(ArgumentError, "LiveLift event parameter size limit exceeded")

  defp unsupported_param!("_target"),
    do: raise(ArgumentError, "unsupported LiveLift event parameter: _target")

  defp unsupported_param!(_), do: raise(ArgumentError, "unsupported LiveLift event parameter")

  defp validate_event_params!(params, depth, budget) do
    if depth > 0 and map_size(params) == 0,
      do: raise(ArgumentError, "unsupported empty LiveLift event parameter map")

    :maps.fold(
      fn key, value, {fields, bytes} ->
        unless is_binary(key), do: raise(ArgumentError, "unsafe LiveLift event parameter")
        bytes = event_bytes!(bytes + byte_size(key))

        unless LiveLift.State.valid_ascii_identifier?(key) and
                 key not in ~w(__proto__ constructor prototype _live_lift_seq) do
          raise ArgumentError, "unsafe LiveLift event parameter"
        end

        {fields, bytes} =
          cond do
            is_binary(value) ->
              next = event_bytes!(bytes + byte_size(value))
              unless String.valid?(value), do: unsupported_param!(key)
              {fields + 1, next}

            is_map(value) and depth < 3 ->
              validate_event_params!(value, depth + 1, {fields, bytes})

            true ->
              unsupported_param!(key)
          end

        if fields > 64,
          do: raise(ArgumentError, "LiveLift event parameter limit exceeded")

        {fields, bytes}
      end,
      budget,
      params
    )
  end

  @doc false
  def reply!(result, seq, fields, optional \\ [])

  def reply!({:noreply, socket}, seq, fields, optional) do
    revision = Map.get(socket.assigns, :__live_lift_revision, 0) + 1

    socket =
      socket
      |> Phoenix.Component.assign(:__live_lift_revision, revision)
      |> Phoenix.Component.assign(:__live_lift_ack_seq, seq)

    state = state_and_encode!(socket.assigns, fields, optional)
    reply = %{revision: revision, ack_seq: seq, state: state}
    {:reply, with_timers(reply, socket), socket}
  end

  def reply!(_result, _seq, _fields, _optional) do
    raise ArgumentError, "@client handle_event/3 must return {:noreply, socket}"
  end

  @doc false
  def acknowledge_duplicate(socket, fields, optional \\ []) do
    state = state_and_encode!(socket.assigns, fields, optional)

    reply = %{
      revision: Map.get(socket.assigns, :__live_lift_revision, 0),
      ack_seq: Map.get(socket.assigns, :__live_lift_ack_seq, 0),
      state: state
    }

    {:reply, with_timers(reply, socket), socket}
  end

  defp with_timers(reply, socket) do
    if Map.has_key?(socket.assigns, :__live_lift_timers),
      do: Map.put(reply, :timers, Timer.snapshot(socket.assigns)),
      else: reply
  end

  @doc false
  def sync_unmarked(result, previous, fields, optional \\ [])

  def sync_unmarked({:noreply, next}, previous, fields, optional),
    do: {:noreply, revise_unmarked(next, previous, fields, optional)}

  def sync_unmarked({:reply, reply, next}, previous, fields, optional),
    do: {:reply, reply, revise_unmarked(next, previous, fields, optional)}

  def sync_unmarked(result, _previous, _fields, _optional), do: result

  defp revise_unmarked(next, previous, fields, optional) do
    # Validate what may be sent; the old projection isn't sent again. Compare
    # directly against the prior assigns without rebuilding and validating it.
    state!(next.assigns, fields, optional)

    if projection_equal?(fields, next.assigns, previous.assigns),
      do: next,
      else: advance_revision(next)
  end
end

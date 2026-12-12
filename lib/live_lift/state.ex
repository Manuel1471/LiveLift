defmodule LiveLift.State do
  @moduledoc "Validates values that may cross from Elixir into the browser."

  @max_safe_integer 9_007_199_254_740_991
  @max_list_length 10_000
  @max_map_fields 1_024
  @max_nodes 50_000
  @max_bytes 1_048_576
  @reserved ~w(__proto__ constructor prototype)
  @float_tag LiveLift.FloatWire.tag()

  @spec validate!(map()) :: map()
  def validate!(state) when is_map(state) do
    validate_map!(state, [], 0, {0, 0})
    state
  end

  def validate!(_), do: raise(ArgumentError, "LiveLift state must be a map")

  @spec validate_and_encode!(map()) :: map()
  def validate_and_encode!(state) when is_map(state) do
    case validate_encode_map!(state, [], 0, {0, 0}) do
      {:unchanged, _budget} -> state
      {:changed, encoded, _budget} -> encoded
    end
  end

  def validate_and_encode!(_), do: raise(ArgumentError, "LiveLift state must be a map")

  @doc false
  def valid_ascii_identifier?(<<c, rest::binary>>)
      when (c >= ?a and c <= ?z) or (c >= ?A and c <= ?Z) or c == ?_ do
    valid_ascii_identifier_rest?(rest)
  end

  def valid_ascii_identifier?(_), do: false

  defp valid_ascii_identifier_rest?(<<>>), do: true

  defp valid_ascii_identifier_rest?(<<c, rest::binary>>)
       when (c >= ?a and c <= ?z) or (c >= ?A and c <= ?Z) or (c >= ?0 and c <= ?9) or c == ?_ do
    valid_ascii_identifier_rest?(rest)
  end

  defp valid_ascii_identifier_rest?(_), do: false

  defp validate_value!(value, path, _depth, budget) when is_binary(value) do
    unless String.valid?(value),
      do: raise(ArgumentError, "invalid UTF-8 in LiveLift state at #{format_path(path)}")

    charge!(budget, 1, byte_size(value), path)
  end

  defp validate_value!(value, path, _depth, budget) when is_boolean(value) or is_nil(value),
    do: charge!(budget, 1, 0, path)

  defp validate_value!(value, path, _depth, budget)
       when is_integer(value) and abs(value) <= @max_safe_integer,
       do: charge!(budget, 1, 0, path)

  defp validate_value!(value, path, _depth, budget) when is_float(value),
    do: charge!(budget, 1, byte_size(Float.to_string(value)) + 16, path)

  defp validate_value!(value, path, depth, budget) when is_list(value) and depth < 16 do
    validate_list!(value, path, depth + 1, charge!(budget, 1, 0, path), 0)
  end

  defp validate_value!(value, path, depth, budget) when is_map(value) and depth < 16,
    do: validate_map!(value, path, depth, budget)

  defp validate_value!(_value, path, _depth, _budget),
    do: raise(ArgumentError, "unsupported LiveLift state value at #{format_path(path)}")

  defp validate_map!(map, path, depth, budget) do
    if map_size(map) > @max_map_fields,
      do: raise(ArgumentError, "LiveLift map field limit exceeded at #{format_path(path)}")

    :maps.fold(
      fn key, value, acc ->
        key_string = validate_key!(key, path)
        acc = charge!(acc, 0, byte_size(key_string), path)
        validate_value!(value, [key_string | path], depth + 1, acc)
      end,
      charge!(budget, 1, 0, path),
      map
    )
  end

  defp validate_list!([], _path, _depth, budget, _index), do: budget

  defp validate_list!(_list, path, _depth, _budget, @max_list_length),
    do: raise(ArgumentError, "LiveLift list length limit exceeded at #{format_path(path)}")

  defp validate_list!([item | rest], path, depth, budget, index) do
    budget = validate_value!(item, [index | path], depth, budget)
    validate_list!(rest, path, depth, budget, index + 1)
  end

  defp validate_encode_value!(value, path, _depth, budget) when is_binary(value) do
    unless String.valid?(value),
      do: raise(ArgumentError, "invalid UTF-8 in LiveLift state at #{format_path(path)}")

    {:unchanged, charge!(budget, 1, byte_size(value), path)}
  end

  defp validate_encode_value!(value, path, _depth, budget)
       when is_boolean(value) or is_nil(value),
       do: {:unchanged, charge!(budget, 1, 0, path)}

  defp validate_encode_value!(value, path, _depth, budget)
       when is_integer(value) and abs(value) <= @max_safe_integer,
       do: {:unchanged, charge!(budget, 1, 0, path)}

  defp validate_encode_value!(value, path, _depth, budget) when is_float(value) do
    encoded = Float.to_string(value)
    {:changed, %{@float_tag => encoded}, charge!(budget, 1, byte_size(encoded) + 16, path)}
  end

  defp validate_encode_value!(value, path, depth, budget) when is_list(value) and depth < 16 do
    validate_encode_list_fast!(value, value, path, depth + 1, charge!(budget, 1, 0, path), 0)
  end

  defp validate_encode_value!(value, path, depth, budget) when is_map(value) and depth < 16,
    do: validate_encode_map!(value, path, depth, budget)

  defp validate_encode_value!(_value, path, _depth, _budget),
    do: raise(ArgumentError, "unsupported LiveLift state value at #{format_path(path)}")

  defp validate_encode_map!(map, path, depth, budget) do
    if map_size(map) > @max_map_fields,
      do: raise(ArgumentError, "LiveLift map field limit exceeded at #{format_path(path)}")

    {updates, final_budget} =
      :maps.fold(
        fn key, value, {updates, acc} ->
          key_string = validate_key!(key, path)
          acc = charge!(acc, 0, byte_size(key_string), path)

          case validate_encode_value!(value, [key_string | path], depth + 1, acc) do
            {:unchanged, next_acc} ->
              {updates, next_acc}

            {:changed, encoded_value, next_acc} ->
              {[{key, encoded_value} | updates], next_acc}
          end
        end,
        {[], charge!(budget, 1, 0, path)},
        map
      )

    case updates do
      [] -> {:unchanged, final_budget}
      _ -> {:changed, apply_map_updates(map, updates), final_budget}
    end
  end

  defp apply_map_updates(map, []), do: map

  defp apply_map_updates(map, [{key, value} | rest]),
    do: apply_map_updates(Map.put(map, key, value), rest)

  defp validate_encode_list_fast!([], _orig, _path, _depth, budget, _index),
    do: {:unchanged, budget}

  defp validate_encode_list_fast!(_list, _orig, path, _depth, _budget, @max_list_length),
    do: raise(ArgumentError, "LiveLift list length limit exceeded at #{format_path(path)}")

  defp validate_encode_list_fast!([item | rest], orig, path, depth, budget, index) do
    case validate_encode_value!(item, [index | path], depth, budget) do
      {:unchanged, next_budget} ->
        validate_encode_list_fast!(rest, orig, path, depth, next_budget, index + 1)

      {:changed, encoded_item, next_budget} ->
        prefix_rev = take_reversed(orig, index, [])

        validate_encode_list_changed!(
          rest,
          [encoded_item | prefix_rev],
          path,
          depth,
          next_budget,
          index + 1
        )
    end
  end

  defp validate_encode_list_changed!([], acc_rev, _path, _depth, budget, _index),
    do: {:changed, :lists.reverse(acc_rev), budget}

  defp validate_encode_list_changed!(_list, _acc_rev, path, _depth, _budget, @max_list_length),
    do: raise(ArgumentError, "LiveLift list length limit exceeded at #{format_path(path)}")

  defp validate_encode_list_changed!([item | rest], acc_rev, path, depth, budget, index) do
    case validate_encode_value!(item, [index | path], depth, budget) do
      {:unchanged, next_budget} ->
        validate_encode_list_changed!(rest, [item | acc_rev], path, depth, next_budget, index + 1)

      {:changed, encoded_item, next_budget} ->
        validate_encode_list_changed!(
          rest,
          [encoded_item | acc_rev],
          path,
          depth,
          next_budget,
          index + 1
        )
    end
  end

  defp take_reversed(_list, 0, acc), do: acc
  defp take_reversed([head | tail], n, acc), do: take_reversed(tail, n - 1, [head | acc])

  defp validate_key!(key, path) when is_atom(key) do
    key_string = Atom.to_string(key)

    if valid_ascii_identifier?(key_string) and key_string not in @reserved do
      key_string
    else
      raise ArgumentError, "unsafe LiveLift state key at #{format_path(path)}: #{inspect(key)}"
    end
  end

  defp validate_key!(key, path) do
    raise ArgumentError, "unsafe LiveLift state key at #{format_path(path)}: #{inspect(key)}"
  end

  defp format_path(path) do
    "state" <>
      (path
       |> Enum.reverse()
       |> Enum.map_join(fn
         index when is_integer(index) -> "[#{index}]"
         key -> "." <> key
       end))
  end

  defp charge!({nodes, bytes}, more_nodes, more_bytes, path) do
    next_nodes = nodes + more_nodes
    next_bytes = bytes + more_bytes

    if next_nodes > @max_nodes or next_bytes > @max_bytes,
      do: raise(ArgumentError, "LiveLift state size limit exceeded at #{format_path(path)}")

    {next_nodes, next_bytes}
  end
end

defmodule LiveLift.StateTest do
  use ExUnit.Case, async: true

  alias LiveLift.{Component, FloatWire, State}

  describe "valid_ascii_identifier?/1" do
    test "accepts valid ASCII identifiers and rejects invalid inputs" do
      for valid <- ["a", "Z", "_", "_field2", "foo_Bar_123", "A0_z9"] do
        assert State.valid_ascii_identifier?(valid), "expected #{inspect(valid)} to be valid"
      end

      for invalid <- [
            "",
            "1abc",
            "0",
            "_field2\n",
            "\n_field2",
            "foo-bar",
            "foo bar",
            "café",
            "foo\0",
            nil,
            :atom,
            123
          ] do
        refute State.valid_ascii_identifier?(invalid),
               "expected #{inspect(invalid)} to be invalid"
      end
    end
  end

  describe "validate_and_encode!/1" do
    test "returns float-free maps and lists with structural sharing" do
      items = [
        %{id: "a", done: false, count: :erlang.phash2(:a)},
        %{id: "b", done: true, count: nil}
      ]

      state = %{items: items, meta: %{label: "ready", empty: []}}

      encoded = State.validate_and_encode!(state)

      assert encoded === state
      assert :erts_debug.same(encoded, state)
      assert :erts_debug.same(encoded.items, state.items)
      assert :erts_debug.same(encoded.meta, state.meta)
    end

    test "encodes floats identically to FloatWire.encode/1 while sharing float-free subtrees" do
      untouched = %{tags: ["a", "b"], count: :erlang.phash2(:untouched)}
      state = %{untouched: untouched, zero: 0.0, neg_zero: -0.0, int: 1, flt: 1.0}

      encoded = State.validate_and_encode!(state)

      assert encoded == FloatWire.encode(state)
      assert encoded.zero == %{"$live_lift_float" => "0.0"}
      assert encoded.neg_zero == %{"$live_lift_float" => "-0.0"}
      assert encoded.int === 1
      assert encoded.flt == %{"$live_lift_float" => "1.0"}
      assert :erts_debug.same(encoded.untouched, state.untouched)
    end

    test "encodes floats at start, middle, and end of lists and inside nested maps" do
      untouched_item = %{id: :erlang.phash2(:item), label: "ok"}

      state = %{
        at_start: [-0.0, 1, "x"],
        at_middle: [1, 2.5, 3],
        at_end: ["a", "b", 0.0],
        nested: [untouched_item, %{id: 2, score: 3.14}]
      }

      encoded = State.validate_and_encode!(state)

      assert encoded == FloatWire.encode(state)
      assert encoded.at_start == [%{"$live_lift_float" => "-0.0"}, 1, "x"]
      assert encoded.at_middle == [1, %{"$live_lift_float" => "2.5"}, 3]
      assert encoded.at_end == ["a", "b", %{"$live_lift_float" => "0.0"}]
      assert :erts_debug.same(hd(encoded.nested), hd(state.nested))
    end

    test "enforces the same validation rules and limits as validate!/1" do
      assert_raise ArgumentError, "LiveLift state must be a map", fn ->
        State.validate_and_encode!([1, 2, 3])
      end

      for key <- ~w(__proto__ constructor prototype) do
        assert_raise ArgumentError, ~r/unsafe LiveLift state key/, fn ->
          State.validate_and_encode!(%{String.to_atom(key) => 1})
        end
      end

      assert_raise ArgumentError, ~r/unsafe LiveLift state key/, fn ->
        State.validate_and_encode!(%{:"_field2\n" => 1})
      end

      assert_raise ArgumentError, ~r/unsafe LiveLift state key/, fn ->
        State.validate_and_encode!(%{"string_key" => 1})
      end

      assert_raise ArgumentError, "invalid UTF-8 in LiveLift state at state.items[1].label", fn ->
        State.validate_and_encode!(%{items: [%{label: "valid"}, %{label: <<255>>}]})
      end

      assert_raise ArgumentError, ~r/unsupported LiveLift state value/, fn ->
        State.validate_and_encode!(%{count: 9_007_199_254_740_992})
      end

      assert_raise ArgumentError, ~r/unsupported LiveLift state value/, fn ->
        State.validate_and_encode!(%{tuple: {1, 2}})
      end

      assert State.validate_and_encode!(%{items: List.duplicate(nil, 10_000)}) |> map_size() == 1

      assert_raise ArgumentError, ~r/list length limit exceeded/, fn ->
        State.validate_and_encode!(%{items: List.duplicate(nil, 10_001)})
      end

      assert_raise ArgumentError, ~r/list length limit exceeded/, fn ->
        State.validate_and_encode!(%{items: [1.5 | List.duplicate(nil, 10_000)]})
      end

      too_many_fields = Map.new(1..1_025, fn index -> {:"field_#{index}", nil} end)

      assert_raise ArgumentError, ~r/map field limit exceeded/, fn ->
        State.validate_and_encode!(%{item: too_many_fields})
      end

      text = String.duplicate("é", 524_273)
      boundary = %{text: text, amount: -0.0}

      assert State.validate_and_encode!(boundary) == %{
               text: text,
               amount: %{"$live_lift_float" => "-0.0"}
             }

      assert_raise ArgumentError, ~r/state size limit exceeded/, fn ->
        State.validate_and_encode!(%{boundary | text: text <> "x"})
      end
    end
  end

  describe "Component.strict_equal?/2" do
    test "distinguishes -0.0 from 0.0 and integers from floats" do
      refute Component.strict_equal?(-0.0, 0.0)
      refute Component.strict_equal?(0.0, -0.0)
      assert Component.strict_equal?(-0.0, -0.0)
      assert Component.strict_equal?(0.0, 0.0)

      refute Component.strict_equal?(1, 1.0)
      refute Component.strict_equal?(1.0, 1)
      assert Component.strict_equal?(1, 1)
      assert Component.strict_equal?(1.0, 1.0)
    end

    test "recursively compares nested lists and maps" do
      assert Component.strict_equal?(
               %{a: [1, -0.0, %{b: "ok", c: nil}]},
               %{a: [1, -0.0, %{b: "ok", c: nil}]}
             )

      refute Component.strict_equal?(
               %{a: [1, -0.0, %{b: "ok"}]},
               %{a: [1, 0.0, %{b: "ok"}]}
             )

      refute Component.strict_equal?(
               %{a: [1, 2]},
               %{a: [1.0, 2]}
             )

      refute Component.strict_equal?([1, 2], [1, 2, 3])
      refute Component.strict_equal?(%{a: 1}, %{a: 1, b: 2})
      refute Component.strict_equal?(%{a: 1}, %{b: 1})
    end
  end
end

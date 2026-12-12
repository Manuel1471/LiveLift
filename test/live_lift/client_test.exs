defmodule LiveLift.ClientTest do
  use ExUnit.Case, async: true

  alias LiveLift.Client.Compiler

  test "legacy client modules emit a source-located migration warning" do
    module = "LegacyWarning#{System.unique_integer([:positive])}"

    warning =
      ExUnit.CaptureIO.capture_io(:stderr, fn ->
        Code.compile_string(
          "defmodule #{module} do\n  use LiveLift.Client\nend",
          "legacy_view.ex"
        )
      end)

    assert warning =~ "legacy_view.ex:2"
    assert warning =~ "use LiveLift.Client is deprecated"
    assert warning =~ "docs/native-livecomponent.md"
  end

  defmodule CounterActions do
    use LiveLift.Client

    defclient(increment(count), do: count + 1)
    defclient(decrement(count), do: count - 1)
    defclient(double_plus_one(count), do: count * 2 + 1)
    defclient(advance(state), do: %{count: state.count + state.step, step: state.step})
  end

  defmodule TemplatedActions do
    use LiveLift.Client

    client_template("<output>{@count}</output>")
    defclient(increment(state), do: %{count: state.count + 1})
  end

  defmodule MissingAction do
    use LiveLift.Client

    client_template("<button $click=\"missing\">Go</button>")
  end

  defmodule ReadOnlyView do
    use LiveLift.Client

    client_template("<p>{@value}</p>")
  end

  defmodule ConditionalView do
    use LiveLift.Client

    defclient(label(state), do: if(state.enabled == true, do: "on", else: "off"))
    defclient(optional(state), do: if(state.name, do: state.name, else: "anonymous"))
  end

  defmodule ParityActions do
    use LiveLift.Client

    defclient(sum(state), do: %{value: state.value + state.step})
    defclient(same(state), do: %{same: state.left == state.right})
    defclient(choose(state), do: %{value: if(state.flag, do: "yes", else: "no")})
  end

  defmodule ListActions do
    use LiveLift.Client

    defclient(add(state),
      do: %{
        items: state.items ++ [%{id: state.next_id, name: state.draft}],
        next_id: state.next_id + 1,
        draft: ""
      }
    )

    defclient(remove(state, event),
      do: %{
        items: Enum.reject(state.items, fn item -> item.id == event.params.id end),
        next_id: state.next_id,
        draft: state.draft
      }
    )
  end

  defmodule ButtonComponent do
    use LiveLift.Client.Component
    client_template("<button $click=\"missing\">Go</button>")
  end

  defmodule ComponentParent do
    use LiveLift.Client
    client_template("<LiveLift.ClientTest.ButtonComponent />")
  end

  defmodule ValidComponent do
    use LiveLift.Client.Component
    client_template("<button $click=\"go\">Go</button>")
  end

  defmodule ValidParent do
    use LiveLift.Client
    client_template("<LiveLift.ClientTest.ValidComponent />")
    defclient(go(state), do: state)
  end

  defmodule ExtendedParity do
    use LiveLift.Client

    defclient(transform(state),
      do: %{
        doubled: Enum.map(state.items, fn item -> Map.put(item, :n, item.n * 2) end),
        reversed: Enum.reverse(state.items),
        size: length(state.items),
        minus: state.count - 2,
        negative: -state.count,
        positive: +state.count,
        toggled: !state.flag,
        different: state.count != 0
      }
    )
  end

  defmodule NativeParity do
    use LiveLift.Client

    defclient(logic(state),
      do: %{and_value: state.left && state.right, or_value: state.left || state.right}
    )

    defclient(update(state),
      do: %{
        state
        | count: state.count + 1,
          parity: rem(state.count, 2),
          label: state.label <> "!",
          active: state.count >= 0 && state.enabled
      }
    )

    defclient(collections(state),
      do: %{
        filtered: Enum.filter(state.items, fn item -> item.keep end),
        any: Enum.any?(state.items, fn item -> item.keep end),
        all: Enum.all?(state.items, fn item -> item.keep end),
        member: Enum.member?(state.items, state.target),
        fallback: Map.get(state.optional, :missing, "none"),
        present: Map.get(state.optional, :present)
      }
    )
  end

  defmodule TreeShakeRichActions do
    use LiveLift.Client

    defclient(
      transform(state),
      do: %{
        parts: String.split(state.text, ","),
        sorted: Enum.sort_by(state.items, fn item -> item.rank end),
        tag:
          case state.kind do
            "a" -> "alpha"
            other -> other
          end
      }
    )
  end

  defmodule ReservedWordsActions do
    use LiveLift.Client

    defclient(
      delete(state),
      do: %{
        mapped: Enum.map(state.items, fn class -> %{class: class, default: class + 1} end),
        reduced: Enum.reduce(state.items, 0, fn default, return -> default + return end),
        indexed: Enum.with_index(state.items, fn new, switch -> %{new: new, switch: switch} end),
        found: Enum.find(state.items, fn delete -> delete == 2 end),
        replaced: String.replace(state.text, "a", fn eval -> eval <> "!" end),
        matched:
          case state.box do
            %{class: class, default: default} -> class + default
            arguments -> arguments
          end
      }
    )
  end

  test "defines normal Elixir functions and compiles their expressions" do
    assert CounterActions.increment(10) == 11
    assert CounterActions.decrement(10) == 9
    assert CounterActions.double_plus_one(10) == 21
    assert CounterActions.advance(%{count: 10, step: 3}) == %{count: 13, step: 3}

    javascript = Compiler.compile_module(CounterActions)
    assert javascript =~ "function __liveLiftInt"
    assert javascript =~ "function __liveLiftGet"
    assert javascript =~ "increment: (count) => __liveLiftArithmetic"
    assert javascript =~ ~s|__liveLiftGet(state, "count")|
  end

  test "rejects trailing line feeds in generated JavaScript identifiers and map keys" do
    assert Compiler.compile_action(:safe, :state, quote(do: %{ok: 1})) =~ "safe:"

    assert_raise ArgumentError, ~r/unsupported client identifier/, fn ->
      Compiler.compile_action(:"unsafe\n", :state, quote(do: %{ok: 1}))
    end

    assert_raise ArgumentError, ~r/unsupported client identifier/, fn ->
      Compiler.compile_action(:safe, :state, quote(do: %{outer: %{:"bad\n" => 1}}))
    end

    assert_raise ArgumentError, ~r/unsupported client case map key/, fn ->
      Compiler.compile_action(
        :safe,
        :state,
        quote do
          case state do
            %{:"bad\n" => value} -> value
          end
        end
      )
    end
  end

  test "rejects unsupported syntax" do
    assert_raise ArgumentError, ~r/unsupported client expression/, fn ->
      Code.compile_string("""
      defmodule UnsupportedAction do
        use LiveLift.Client
        defclient halve(count), do: div(count, 2)
      end
      """)
    end

    assert_raise ArgumentError, ~r/unsupported client expression.*String.contains\?/, fn ->
      Code.compile_string("""
      defmodule UnsupportedContains do
        use LiveLift.Client
        defclient(check(state), do: String.contains?(state.label, "a", "b"))
      end
      """)
    end

    assert_raise ArgumentError, ~r/unsupported client expression.*String.trim/, fn ->
      Code.compile_string("""
      defmodule UnsupportedTrim do
        use LiveLift.Client
        defclient(clean(state), do: String.trim(state.label, "x"))
      end
      """)
    end

    assert_raise ArgumentError, ~r/unsupported client expression.*String.length/, fn ->
      Code.compile_string("""
      defmodule UnsupportedStringLength do
        use LiveLift.Client
        defclient(size(state), do: String.length(state.label, 2))
      end
      """)
    end

    assert_raise ArgumentError, ~r/unsupported client expression.*Enum.take/, fn ->
      Code.compile_string("""
      defmodule UnsupportedTake do
        use LiveLift.Client
        defclient(select(state), do: Enum.take(state.items, 1, 2))
      end
      """)
    end

    assert_raise ArgumentError, ~r/unsupported client expression.*Map.delete/, fn ->
      Code.compile_string("""
      defmodule UnsupportedMapDelete do
        use LiveLift.Client
        defclient(remove(state), do: Map.delete(state.map, state.key))
      end
      """)
    end

    assert_raise ArgumentError, ~r/unsupported client expression.*Map.merge/, fn ->
      Code.compile_string("""
      defmodule UnsupportedMapMerge do
        use LiveLift.Client
        defclient(merge(state), do: Map.merge(state.left, state.right, fn _, _, _ -> nil end))
      end
      """)
    end

    assert_raise ArgumentError, ~r/Map.take\/2 keys: use a literal list of atom keys/, fn ->
      Code.compile_string("""
      defmodule UnsupportedMapTake do
        use LiveLift.Client
        defclient(pick(state), do: Map.take(state.map, state.keys))
      end
      """)
    end
  end

  test "rejects a pipe without a supported call target" do
    assert_raise ArgumentError, ~r/unsupported client pipe target/, fn ->
      Compiler.compile_action(:bad, :state, {:|>, [], [{:state, [], nil}, 1]})
    end
  end

  test "compiles primitive values and Elixir conditional truthiness" do
    assert ConditionalView.label(%{enabled: true}) == "on"
    assert ConditionalView.label(%{enabled: false}) == "off"
    assert ConditionalView.optional(%{name: nil}) == "anonymous"

    javascript = Compiler.compile_module(ConditionalView)
    assert javascript =~ ~s|__liveLiftEqual(__liveLiftGet(state, "enabled"), true)|
    assert javascript =~ "!== false"
    assert javascript =~ "!== null"
    assert javascript =~ ~s(? "on" : "off")
  end

  test "includes the app template in generated JavaScript" do
    javascript = Compiler.compile_module(TemplatedActions)

    assert javascript =~ "export const template = "
    assert javascript =~ ~s("type":"binding")
    assert javascript =~ "increment: (state) => ({count: __liveLiftArithmetic"
  end

  test "rejects a template event without a matching action" do
    assert_raise ArgumentError, ~r/unknown client template action: missing/, fn ->
      Compiler.compile_module(MissingAction)
    end
  end

  test "builds a registry without manual JavaScript module mapping" do
    javascript = Compiler.compile_registry([TemplatedActions, ReadOnlyView])

    assert javascript =~ "export const views = {"
    assert javascript =~ "\"LiveLift.ClientTest.TemplatedActions\""
    assert javascript =~ "\"LiveLift.ClientTest.ReadOnlyView\""
    assert javascript =~ "actions: {increment: (state) => ({count: __liveLiftArithmetic"
    assert javascript =~ "template: "
  end

  test "generated registry has a source map with original Elixir sources" do
    {javascript, source_map} =
      Compiler.compile_registry_with_map([TemplatedActions], "generated_views.js")

    decoded = Jason.decode!(source_map)
    assert decoded["version"] == 3
    assert decoded["file"] == "generated_views.js"
    assert Enum.any?(decoded["sources"], &String.ends_with?(&1, "client_test.exs"))

    assert Enum.any?(
             decoded["sourcesContent"],
             &String.contains?(&1, "defmodule LiveLift.ClientTest")
           )

    assert decoded["mappings"] != ""
    assert javascript =~ "LiveLift.ClientTest.TemplatedActions"
  end

  test "generated JavaScript agrees with Elixir on supported values" do
    cases = [
      {"sum", %{value: 10, step: 2}, ParityActions.sum(%{value: 10, step: 2})},
      {"same", %{left: %{a: [1, false]}, right: %{a: [1, false]}}, %{same: true}},
      {"same", %{left: [1, nil], right: [1, false]}, %{same: false}},
      {"choose", %{flag: false}, %{value: "no"}},
      {"choose", %{flag: nil}, %{value: "no"}},
      {"choose", %{flag: 0}, %{value: "yes"}}
    ]

    javascript = Compiler.compile_module(ParityActions)

    for {name, input, expected} <- cases do
      source =
        javascript <>
          "\nconsole.log(JSON.stringify(actions[#{Jason.encode!(name)}](#{Jason.encode!(input)})));"

      {output, 0} = System.cmd("node", ["--input-type=module", "--eval", source])
      assert Jason.decode!(output) == Jason.decode!(Jason.encode!(expected))
    end
  end

  test "if without else returns nil in both runtimes" do
    body = quote(do: if(state, do: 7))
    action = Compiler.compile_action(:optional, :state, body)

    script =
      "const __liveLiftTruthy = value => value !== false && value !== null; const actions = {#{action}}; console.log(JSON.stringify([false, true].map(enabled => actions.optional(enabled))));"

    {output, 0} = System.cmd("node", ["--eval", script])
    assert Jason.decode!(output) == [nil, 7]
    assert Enum.map([false, true], &if(&1, do: 7)) == [nil, 7]
  end

  test "generated JavaScript rejects unsafe arithmetic instead of changing Elixir semantics" do
    javascript = Compiler.compile_module(ParityActions)
    source = javascript <> "\nactions.sum({value: Number.MAX_SAFE_INTEGER, step: 1});"

    {_output, status} =
      System.cmd("node", ["--input-type=module", "--eval", source], stderr_to_stdout: true)

    assert status != 0
  end

  test "compiled list actions agree with Elixir and receive typed event parameters" do
    state = %{items: [%{id: 1, name: "A"}], next_id: 2, draft: "B"}
    event = %{params: %{id: 1}, value: nil, checked: false}
    expected = state |> ListActions.add() |> ListActions.remove(event)
    javascript = Compiler.compile_module(ListActions)

    source =
      javascript <>
        "\nconst state = actions.add(#{Jason.encode!(state)}); console.log(JSON.stringify(actions.remove(state, #{Jason.encode!(event)})));"

    {output, 0} = System.cmd("node", ["--input-type=module", "--eval", source])
    assert Jason.decode!(output) == Jason.decode!(Jason.encode!(expected))
  end

  test "checks nested component actions against the parent and bundles dependencies" do
    assert_raise ArgumentError, ~r/unknown client template action: missing/, fn ->
      Compiler.compile_registry([ComponentParent])
    end

    javascript = Compiler.compile_registry([ValidParent])
    assert javascript =~ "LiveLift.ClientTest.ValidComponent"
  end

  test "extended list, map, unary, arithmetic, and comparison expressions keep parity" do
    state = %{items: [%{n: 2}, %{n: 3}], count: 5, flag: false}
    expected = ExtendedParity.transform(state)
    javascript = Compiler.compile_module(ExtendedParity)

    source =
      javascript <> "\nconsole.log(JSON.stringify(actions.transform(#{Jason.encode!(state)})));"

    {output, 0} = System.cmd("node", ["--input-type=module", "--eval", source])
    assert Jason.decode!(output) == Jason.decode!(Jason.encode!(expected))
  end

  test "native map updates, collections, strings, and truthiness keep parity" do
    cases = [
      {"update", %{count: 2, parity: 0, label: "ok", active: false, enabled: true}},
      {"update", %{count: -1, parity: 0, label: "", active: false, enabled: nil}},
      {"logic", %{left: nil, right: 0}},
      {"logic", %{left: 0, right: false}},
      {"logic", %{left: false, right: "fallback"}},
      {"collections",
       %{
         items: [%{keep: true}, %{keep: false}],
         target: %{keep: false},
         optional: %{present: nil}
       }},
      {"collections", %{items: [], target: %{keep: true}, optional: %{present: "yes"}}}
    ]

    javascript = Compiler.compile_module(NativeParity)

    for {action, state} <- cases do
      expected = apply(NativeParity, String.to_existing_atom(action), [state])

      source =
        javascript <>
          "\nconsole.log(JSON.stringify(actions[#{Jason.encode!(action)}](#{Jason.encode!(state)})));"

      {output, 0} = System.cmd("node", ["--input-type=module", "--eval", source])
      assert Jason.decode!(output) == Jason.decode!(Jason.encode!(expected))
    end
  end

  test "tree-shakes unused helpers in compiled modules and registries while keeping transitive dependencies" do
    counter_js = Compiler.compile_module(CounterActions)
    assert counter_js =~ "function __liveLiftArithmetic("
    assert counter_js =~ "function __liveLiftInt("
    assert counter_js =~ "function __liveLiftGet("
    refute counter_js =~ "function __liveLiftSplit("
    refute counter_js =~ "function __liveLiftReplace("
    refute counter_js =~ "function __liveLiftSortBy("
    refute counter_js =~ "function __liveLiftTermCompare("
    refute counter_js =~ "function __liveLiftMatch("
    refute counter_js =~ "function __liveLiftUniq("
    refute counter_js =~ "let __liveLiftGraphemes;"

    registry_js = Compiler.compile_registry([TemplatedActions])
    assert registry_js =~ "function __liveLiftArithmetic("
    refute registry_js =~ "function __liveLiftSplit("
    refute registry_js =~ "function __liveLiftSortBy("
    refute registry_js =~ "function __liveLiftReplace("

    rich_js = Compiler.compile_module(TreeShakeRichActions)
    assert rich_js =~ "function __liveLiftSplit("
    assert rich_js =~ "function* __liveLiftSplitPositions("
    assert rich_js =~ "function __liveLiftSplitFromMatches("
    assert rich_js =~ "let __liveLiftGraphemes;"
    assert rich_js =~ "function __liveLiftSortBy("
    assert rich_js =~ "function __liveLiftTermCompare("
    assert rich_js =~ "function __liveLiftTermRank("
    assert rich_js =~ "function __liveLiftStringCompare("
    assert rich_js =~ "function __liveLiftMatch("
    assert rich_js =~ "function __liveLiftCaseFailure("
    refute rich_js =~ "function __liveLiftReplace("
    refute rich_js =~ "function __liveLiftUniq("
    assert byte_size(counter_js) < byte_size(rich_js)

    state = %{
      text: "b,a,c",
      items: [%{rank: 2, id: "second"}, %{rank: 1, id: "first"}],
      kind: "a"
    }

    expected = TreeShakeRichActions.transform(state)

    script =
      rich_js <>
        "\nconsole.log(JSON.stringify(actions.transform(#{Jason.encode!(state)})));"

    {output, 0} = System.cmd("node", ["--input-type=module", "--eval", script])
    assert Jason.decode!(output) == Jason.decode!(Jason.encode!(expected))
  end

  test "JavaScript reserved words as Elixir callback and case variables compile to valid JS with parity" do
    compiled = Compiler.compile_module(ReservedWordsActions)

    for box <- [%{class: 10, default: 5}, 42] do
      state = %{items: [1, 2, 3], text: "aba", box: box}
      expected = ReservedWordsActions.delete(state)

      script =
        compiled <>
          "\nconsole.log(JSON.stringify(actions.delete(#{Jason.encode!(state)})));"

      {output, 0} = System.cmd("node", ["--input-type=module", "--eval", script])
      assert Jason.decode!(output) == Jason.decode!(Jason.encode!(expected))
    end
  end
end

alias LiveLift.Template
alias LiveLift.Client.Compiler
alias LiveLift.Template.{FallbackParser, Parser}
alias Phoenix.LiveView.TagEngine.Parser, as: LiveViewParser

cases = [
  {"pre", "literal LF", "\nfirst\nsecond", ""},
  {"pre", "literal CRLF", "\r\nfirst\r\nsecond", ""},
  {"pre", "two literal line breaks", "\r\n\nfirst", ""},
  {"pre", "leading comment", "<!-- note -->\nfirst", ""},
  {"pre", "binding LF and CRLF", "{@value}", "\nfirst\r\nsecond"},
  {"pre", "binding without a leading newline", "{@value}", "first\nsecond"},
  {"pre", "empty binding before LF", "{@value}\nfirst", ""},
  {"pre", "comment after empty binding", "{@value}<!-- note -->\nfirst", ""},
  {"pre", "conditional child before binding", ~S(<span :if={@shown}>first</span>{@value}),
   "\nnext"},
  {"pre", "adjacent binding line breaks", "{@value}{@value}", "\nfirst\r"},
  {"textarea", "literal LF", "\nfirst\nsecond", ""},
  {"textarea", "literal CRLF", "\r\nfirst\r\nsecond", ""},
  {"textarea", "literal CR", "\rfirst\rsecond", ""},
  {"textarea", "binding LF and CRLF", "{@value}", "\nfirst\r\nsecond"},
  {"textarea", "binding without a leading newline", "{@value}", "first\nsecond"},
  {"textarea", "empty binding before LF", "{@value}\nfirst", ""},
  {"textarea", "adjacent binding line breaks", "{@value}{@value}", "\nfirst\r"}
]

fixtures =
  cases
  |> Enum.with_index()
  |> Enum.map(fn {{tag, name, body, value}, index} ->
    source = "<#{tag}>#{body}</#{tag}>"
    file = "preformatted_text_spike.heex"
    module = Module.concat(LiveLift.PreformattedTextSpike, "Fixture#{index}")

    mode = {:liveview, []}

    tree =
      source |> Parser.parse_with!(file, LiveViewParser) |> Template.compile_parsed(file, mode)

    fallback = source |> FallbackParser.parse!(file) |> Template.compile_parsed(file, mode)
    if tree != fallback, do: raise("Parser disagreement in #{tag}: #{name}")

    Module.create(
      module,
      quote do
        use Phoenix.Component
        def render(var!(assigns)), do: sigil_H(unquote({:<<>>, [], [source]}), [])
        def __live_lift_client_actions__, do: []
        def __live_lift_client_template__, do: unquote(Macro.escape(tree))
      end,
      Macro.Env.location(__ENV__)
    )

    state = %{value: value, shown: true}

    render = fn state ->
      state |> module.render() |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
    end

    updates =
      if String.contains?(body, "{@value}") do
        for {value, shown} <- [
              {"plain", true},
              {"\r\nsecond\rthird", false},
              {"", true},
              {"\n\nlast", false}
            ] do
          state = %{value: value, shown: shown}
          %{state: state, html: render.(state)}
        end
      else
        []
      end

    %{
      name: "#{tag}: #{name}",
      tag: tag,
      module: module |> Atom.to_string() |> String.replace_prefix("Elixir.", ""),
      state: state,
      html: render.(state),
      updates: updates
    }
  end)

modules = Enum.map(fixtures, &Module.concat([&1.module]))

if Compiler.compile_registry([hd(modules)]) =~ "__liveLiftPrepareText" do
  raise "A literal-only view should not ship the dynamic text helper"
end

IO.puts(Jason.encode!(%{fixtures: fixtures, registry: Compiler.compile_registry(modules)}))

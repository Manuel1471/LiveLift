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
  {"textarea", "adjacent binding line breaks", "{@value}{@value}", "\nfirst\r"},
  {"table", "direct row", "\n<tr><td>First</td></tr>\n<tfoot><tr><td>End</td></tr></tfoot>", ""},
  {"table", "explicit body", "<tbody><tr><td>First</td></tr></tbody>", ""},
  {"table", "conditional row",
   ~S(<caption>Items</caption><tr :if={@shown}><td>{@value}</td></tr>), "one"},
  {"table", "preformatted cell", "<tr><td><pre>{@value}</pre></td></tr>", "\nfirst\r\nsecond"},
  {"table", "keyed row edits",
   ~S(<thead><tr><th>Item</th></tr></thead><tr :for={row <- @rows} id={row.id}><td><input value={row.label} /></td></tr>),
   ""},
  {"svg", "icon title", ~S(<title>{@value}</title><path d="M0 0L10 10" />), "Icon"},
  {"svg", "gradient and reference",
   ~S(<defs><lineargradient id="paint" gradientunits="userSpaceOnUse"><stop stop-color="red" /></lineargradient><path id="symbol" d="M0 0L10 10" /></defs><use xlink:href="#symbol" xml:lang="en" />),
   ""},
  {"svg", "conditional groups",
   ~S(<g :if={@shown}><text xml:space="preserve">{@value}</text></g>), " Label "},
  {"svg", "keyed groups", ~S(<g :for={row <- @rows} id={row.id}><text>{row.label}</text></g>),
   ""},
  {"select", "insert selected option",
   ~S(<option value="first">First</option><option :if={@shown} value="second" selected>Second</option>),
   ""},
  {"select", "keyed options",
   ~S(<option :for={row <- @rows} id={row.id} value={row.id} selected={row.selected}>{row.label}</option>),
   ""},
  {"select", "duplicate option values",
   ~S(<option value="shared">First</option><option :if={@shown} value="shared" selected>Second</option>),
   ""},
  {"select", "skip disabled optgroup",
   ~S(<optgroup label="Unavailable" disabled><option value="grouped">Grouped</option></optgroup><option :if={@shown} value="available">Available</option><option value="last">Last</option>),
   ""},
  {"select", "list box with explicit selection",
   ~S(<option value="first">First</option><option :if={@shown} value="second" selected>Second</option>),
   ""},
  {"select", "multiple defaults",
   ~S(<option value="first" selected>First</option><option :if={@shown} value="second" selected>Second</option><option value="third">Third</option>),
   ""}
]

fixtures =
  cases
  |> Enum.with_index()
  |> Enum.map(fn {{tag, name, body, value}, index} ->
    opening =
      case {tag, name} do
        {"svg", _} -> ~s(<svg viewbox="0 0 10 10" xmlns="http://www.w3.org/2000/svg">)
        {"select", "list box with explicit selection"} -> ~s(<select size="3">)
        {"select", "multiple defaults"} -> ~s(<select multiple>)
        _ -> "<#{tag}>"
      end

    source = "#{opening}#{body}</#{tag}>"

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

    rows = [
      %{id: "one", label: "First", selected: false},
      %{id: "two", label: "Second", selected: true}
    ]

    state = %{value: value, shown: true, rows: rows}

    render = fn state ->
      state |> module.render() |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
    end

    updates =
      if String.contains?(body, "{") do
        for {value, shown} <- [
              {"plain", true},
              {"\r\nsecond\rthird", false},
              {"", true},
              {"\n\nlast", false}
            ] do
          state = %{
            state
            | value: value,
              shown: shown,
              rows: if(shown, do: Enum.reverse(rows), else: [])
          }

          %{state: state, html: render.(state)}
        end
      else
        []
      end

    %{
      name: "#{tag}: #{name}",
      tag: tag,
      check_row_edit: name == "keyed row edits",
      check_keyed_identity: name in ["keyed groups", "keyed options"],
      check_svg_attribute: name == "gradient and reference",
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

if Compiler.compile_registry([hd(modules)]) =~ "__liveLiftPrepareSvg" do
  raise "An HTML-only view should omit the SVG helper"
end

if Compiler.compile_registry([hd(modules)]) =~ "__liveLiftPrepareSelects" do
  raise "A view without a select should omit the selection helper"
end

explicit_table = Enum.find(fixtures, &(&1.name == "table: explicit body"))

if Compiler.compile_registry([Module.concat([explicit_table.module])]) =~
     "__liveLiftPrepareTables" do
  raise "A table with explicit sections should omit the implicit table body helper"
end

IO.puts(Jason.encode!(%{fixtures: fixtures, registry: Compiler.compile_registry(modules)}))

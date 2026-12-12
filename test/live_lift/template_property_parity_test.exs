defmodule LiveLift.TemplatePropertyParityTest do
  use ExUnit.Case, async: true

  alias LiveLift.Template
  alias LiveLift.Template.FallbackParser
  alias LiveLift.Template.Parser

  test "static attribute entities keep Phoenix values after client rendering" do
    sources = [
      ~S(<a href="/docs?page=1&copy=plain">Docs</a>),
      ~S(<a href="/docs?page=1&amp;copy=plain">Docs</a>),
      ~S(<a title="&not=plain &amp; more" href="/docs">Docs</a>)
    ]

    cases =
      Enum.map(sources, fn source ->
        tree = Template.compile_liveview(source, "attribute_entities.ex", [])
        %{tree: tree, state: %{}, html: render_html(tree, %{})}
      end)

    assert_dom_parity(cases)
  end

  test "1,000 generated template states match server and browser DOM" do
    item =
      StreamData.fixed_map(%{
        id: StreamData.integer(0..100),
        label: StreamData.member_of(["", "<&>", "é", "😀", "a &amp; b"]),
        visible: StreamData.member_of([true, false, nil, 0])
      })

    state =
      StreamData.fixed_map(%{
        label: StreamData.member_of(["", "<&>", "é", "😀", "a &amp; b"]),
        title: StreamData.member_of(["", "<&>", "a &amp; b"]),
        visible: StreamData.member_of([true, false, nil, 0]),
        items: StreamData.uniq_list_of(item, uniq_fun: & &1.id, max_length: 5)
      })

    templates = [
      ~s(<p title="A &amp; B">{@label}</p>),
      ~s(<section :if={@visible} title="{@title}">{@label}</section>),
      ~s(<ul><li :for={item <- @items} :key={item.id}>{@item.label}</li></ul>),
      ~s(<div><p :for={item <- @items} :key={item.id} :if={item.visible}>{@item.label}</p><output>{@label}</output></div>)
    ]

    samples = state |> StreamData.seeded(20_261_106) |> Enum.take(250)

    cases =
      for source <- templates,
          state <- samples do
        tree = Template.compile(source, "property_template.ex")
        html = tree |> Template.render_server(state) |> Phoenix.HTML.safe_to_string()
        %{tree: tree, state: state, html: html}
      end

    assert_dom_parity(cases)
  end

  test "generated native HEEx shapes agree across parsers and DOM renderers" do
    body = [
      ~S(<p title={@title} aria-label={@label}>{@label}<br />A &amp; B</p>),
      ~S(<section id={@id} :if={@visible} class={["base", @active && "active"]}>Hello</section>),
      ~S(<ul><li :for={item <- @items} :if={item.visible} id={item.id}>{item.label}</li></ul>),
      ~S(<.badge label={@title} />),
      ~S(<.card title={@title}><span>{@label}</span></.card>),
      ~S(<button phx-click="open" phx-target={@myself} phx-value-id={@id}>Open</button>),
      ~S'<button phx-click={Phoenix.LiveView.JS.focus(to: {:inner, "#entry"})}>Focus</button>',
      ~S'<button phx-click={Phoenix.LiveView.JS.toggle_class("active")}>Toggle</button>',
      ~S'<button phx-click={Phoenix.LiveView.JS.dispatch("demo:preview", bubbles: false)}>Preview</button>',
      ~S(<input name="query" value={@label} phx-change="validate" phx-debounce="blur" />),
      ~S(<form id="edit" phx-submit="save" phx-change="validate"><textarea name="profile[note]" phx-debounce="100">{@label}</textarea><button type="submit">Save</button></form>),
      ~S(<form id="prefs" phx-submit="save"><input name="note" value={@label} data-live-lift-draft={@scope} /></form>),
      ~S(<div><input type="checkbox" checked={@active} /><select><option selected={@active}>A</option></select></div>)
    ]

    components = %{
      "badge" => %{file: "property_template.ex", line: 1, source: ~S(<strong>{@label}</strong>)},
      "card" => %{
        file: "property_template.ex",
        line: 1,
        source: ~S'<article title={@title}>{render_slot(@inner_block)}</article>'
      }
    }

    variations =
      StreamData.fixed_map(%{
        label: StreamData.member_of(["", "é", "😀", "A & B", ~s(<hello "there">)]),
        title: StreamData.member_of([nil, false, "", "Title", ~s(<A "B">)]),
        visible: StreamData.member_of([true, false, nil, 0]),
        active: StreamData.member_of([true, false, nil]),
        id: StreamData.member_of(["row-a", "row-b"]),
        scope: StreamData.member_of(["record-1", "record-2"]),
        wrappers:
          StreamData.list_of(StreamData.member_of(~w(div section article)), max_length: 4),
        items: StreamData.list_of(StreamData.member_of(["", "one & two", "É"]), max_length: 4)
      })
      |> StreamData.seeded(20_261_124)
      |> Enum.take(80)

    cases =
      for fragment <- body, variation <- variations do
        {wrappers, state} = Map.pop!(variation, :wrappers)

        state =
          Map.update!(state, :items, fn labels ->
            Enum.with_index(labels, 1)
            |> Enum.map(fn {label, index} ->
              %{id: "item-#{index}", label: label, visible: rem(index, 2) == 1}
            end)
          end)

        source = Enum.reduce(wrappers, fragment, &"<#{&1}>\n#{&2}\n</#{&1}>")
        file = "property_template.ex"
        mode = {:liveview, ["open", "validate", "save"], components}
        tree = Parser.parse!(source, file) |> Template.compile_parsed(file, mode)
        fallback = FallbackParser.parse!(source, file) |> Template.compile_parsed(file, mode)

        assert tree == fallback, "Parser disagreement for #{source}"
        html = tree |> Template.render_server(state) |> Phoenix.HTML.safe_to_string()
        %{tree: tree, state: state, html: html}
      end

    assert length(cases) == 1_040
    assert_dom_parity(cases)
  end

  test "unsupported component and slot :let bindings have parser parity diagnostics" do
    file = "let_template.heex"
    start_line = 30

    cases = [
      {~S(<.list :let={item} entries={@items}>{item.name}</.list>), start_line,
       "move directives or slots to the server"},
      {~S(<.list :let={%{name: name}} entries={@items}>{name}</.list>), start_line,
       "move directives or slots to the server"},
      {"<.table rows={@rows}>\n  <:column :let={row} label=\"Name\">{row.name}</:column>\n</.table>",
       start_line + 1, "slot column is not supported"}
    ]

    mode = {:liveview, [], %{}}

    for {source, line, detail} <- cases do
      diagnostics =
        for parser <- [Parser, FallbackParser] do
          error =
            assert_raise ArgumentError, fn ->
              parser.parse!(source, file, start_line)
              |> Template.compile_parsed(file, mode)
            end

          message = Exception.message(error)
          assert message =~ "#{file}:#{line}:"
          assert message =~ detail

          [_, diagnostic_line, code] =
            Regex.run(~r/^#{Regex.escape(file)}:(\d+)(?::\d+)?:.*\((E\d+)\)/, message)

          {diagnostic_line, code}
        end

      assert diagnostics == [{Integer.to_string(line), "E062"}, {Integer.to_string(line), "E062"}]
    end
  end

  test "raw-text HTML tags are rejected with parser parity diagnostics" do
    file = "raw_text_template.heex"

    tags = [
      {"xmp", "xMp"},
      {"noembed", "noEmbed"},
      {"noframes", "noFrames"},
      {"plaintext", "plainText"},
      {"noscript", "noScript"}
    ]

    for {lowercase, mixed_case} <- tags,
        tag <- [lowercase, mixed_case] do
      source = "<#{tag}>safe text</#{tag}>"

      diagnostics =
        for parser <- [Parser, FallbackParser] do
          nodes = parser.parse!(source, file, 40)

          error =
            assert_raise ArgumentError, fn ->
              Template.compile_parsed(nodes, file, {:liveview, []})
            end

          message = Exception.message(error)
          assert message =~ "#{file}:40:"
          assert message =~ "unsafe client template tag"
          assert message =~ "use a supported HTML element"
          assert message =~ "render this markup in LiveView"

          [_, line, code] =
            Regex.run(~r/^#{Regex.escape(file)}:(\d+)(?::\d+)?:.*\((E\d+)\)/, message)

          {line, code}
        end

      assert diagnostics == [{"40", "E064"}, {"40", "E064"}]
    end

    for {source, tag} <- [
          {~S(<pre>{@value}</pre>), "pre"},
          {~S(<textarea>{@value}</textarea>), "textarea"}
        ],
        parser <- [Parser, FallbackParser] do
      assert [%{tag: ^tag}] =
               parser.parse!(source, file, 40)
               |> Template.compile_parsed(file, {:liveview, []})
    end
  end

  test "template listing and non-text HTML title content are rejected" do
    file = "raw_text_container_template.heex"

    cases = [
      {~S(<template><span>{@value}</span></template>), 40, "use a supported HTML element",
       "render this markup in LiveView"},
      {"<div>\n  <listing><span>{@value}</span></listing>\n</div>", 41,
       "use a supported HTML element", "render this markup in LiveView"},
      {"<div>\n  <title>{@value}</title>\n</div>", 41, "use plain text",
       "render this markup in LiveView"},
      {"<div>\n  <title><b>Page title</b></title>\n</div>", 41, "use plain text",
       "render this markup in LiveView"},
      {"<svg>\n<g>\n<div>\n<title><b>Example</b></title>\n</div>\n</g>\n</svg>", 42,
       "move this HTML outside the SVG element", "<div> ends SVG parsing in HTML"},
      {~S(<svg><font CoLoR='red'>Example</font></svg>), 40,
       "move this HTML outside the SVG element", "<font> ends SVG parsing in HTML"},
      {~S(<svg><desc><title>{@value}</title></desc></svg>), 40, "use plain text",
       "render this markup in LiveView"},
      {~S(<textarea><!-- note --></textarea>), 40, "does not support < inside static text",
       "render this markup in LiveView"},
      {"<div>\n  <tExTaRea><!-- note --></tExTaRea>\n</div>", 41,
       "does not support < inside static text", "render this markup in LiveView"},
      {~S(<table><col /></table>), 40, "wrap <col> in <colgroup>",
       "render this markup in LiveView"},
      {"<table>\n  <cOl />\n</table>", 41, "wrap <col> in <colgroup>",
       "render this markup in LiveView"}
    ]

    for {source, line, guidance, alternative} <- cases do
      diagnostics =
        for parser <- [Parser, FallbackParser] do
          nodes = parser.parse!(source, file, 40)

          error =
            assert_raise ArgumentError, fn ->
              Template.compile_parsed(nodes, file, {:liveview, []})
            end

          message = Exception.message(error)
          assert message =~ "#{file}:#{line}:"
          assert message =~ "(E064)"
          assert message =~ guidance
          assert message =~ alternative

          [_, diagnostic_line, code] =
            Regex.run(~r/^#{Regex.escape(file)}:(\d+)(?::\d+)?:.*\((E\d+)\)/, message)

          {diagnostic_line, code}
        end

      assert diagnostics == [{Integer.to_string(line), "E064"}, {Integer.to_string(line), "E064"}]
    end

    accepted = [
      {~S(<title>Plain page title</title>), "title"},
      {~S(<textarea>{@value}</textarea>), "textarea"},
      {~S(<textarea>plain &lt; text</textarea>), "textarea"},
      {~S(<table><colgroup><col /></colgroup></table>), "table"},
      {~S(<table><colgroup><col /><col /></colgroup><tbody><tr><td>Cell</td></tr></tbody></table>),
       "table"},
      {~S(<svg><title>{@value}</title></svg>), "svg"},
      {~S(<svg><title><span>x</span></title></svg>), "svg"},
      {~S(<svg><font id='ok'></font></svg>), "svg"},
      {~S(<svg><desc><div>HTML description</div></desc></svg>), "svg"}
    ]

    for {source, tag} <- accepted, parser <- [Parser, FallbackParser] do
      assert [%{tag: ^tag}] =
               parser.parse!(source, file, 40)
               |> Template.compile_parsed(file, {:liveview, []})
    end

    legacy_component = ~S(<svg><g><Other.Widget /></g></svg>)

    for parser <- [Parser, FallbackParser] do
      nodes = parser.parse!(legacy_component, file, 40)

      error =
        assert_raise ArgumentError, fn ->
          Template.compile_parsed(nodes, file, :legacy)
        end

      message = Exception.message(error)
      assert message =~ "#{file}:40:"
      assert message =~ "(E064)"
      assert message =~ "cannot verify the SVG content of legacy component Other.Widget"
      assert message =~ "move this component outside the SVG element"

      assert [%{type: "component", module: "Other.Widget"}] =
               parser.parse!(~S(<Other.Widget />), file, 40)
               |> Template.compile_parsed(file, :legacy)

      for container <- ["title", "desc"] do
        source = "<svg><#{container}><Other.Widget /></#{container}></svg>"

        assert [%{children: [%{children: [%{type: "component", module: "Other.Widget"}]}]}] =
                 parser.parse!(source, file, 40)
                 |> Template.compile_parsed(file, :legacy)
      end
    end
  end

  test "unsupported HEEx forms retain source diagnostics under generated nesting" do
    rejected = [
      {~S(<p><b></p>), "E065"},
      {~S(<li :for={item <- @items}>{item.label}</li>), "E060"},
      {~S(<div data-custom={@title}>Text</div>), "E061"},
      {~S(<%= @label %>), "E061"},
      {~S(<%= if @visible do %><span>{@label}</span><% end %>), "E061"},
      {~S(<Other.badge label={@title} />), "E062"},
      {~S(<.card><:heading>Heading</:heading></.card>), "E062"},
      {~S(<.badge label={@label} :if={@visible} />), "E062"},
      {~S(<.badge label="A &amp; B" />), "E062"},
      {~S(<button phx-click="open" phx-target={@other}>Open</button>), "E063"},
      {~S(<form phx-submit="save"><input name="note" /><input name="note" /></form>), "E063"},
      {~S(<form phx-submit="save"><input name="note" /><input name="note[body]" /></form>),
       "E063"},
      {~S(<form phx-submit="save"><input name="notes[]" /></form>), "E063"},
      {~S(<form phx-submit="save"><input name="note[constructor]" /></form>), "E064"},
      {~S(<input type="radio" name="kind" phx-change="open" />), "E063"},
      {~S(<input TYPE="RADIO" NAME="kind" phx-change="open" />), "E063"},
      {~S(<input type="f&#105;le" name="attachment" phx-change="open" />), "E063"},
      {~S(<input NAME="draft[body]" phx-change="open" />), "E063"},
      {~S(<textarea name="draft[body]" phx-change="open"></textarea>), "E063"},
      {~S(<select multiple name="kind" phx-change="open"><option>A</option></select>), "E063"},
      {~S(<select MULTIPLE name="kind" phx-change="open"><option>A</option></select>), "E063"},
      {~S(<form phx-submit="save"><input type="check&#x62;ox" name="flag" /></form>), "E063"},
      {~S(<form phx-submit="save"><input TYPE="ChEcKbOx" name="flag" /></form>), "E063"},
      {~S(<form phx-submit="save"><select MULTIPLE name="kind"><option>A</option></select></form>),
       "E063"},
      {~S(<form phx-submit="save"><input name="note" /><input NAME="note" /></form>), "E063"},
      {~S(<input name="first" NAME="second" phx-change="open" />), "E061"},
      {~S(<p title="initial" TITLE="updated">Text</p>), "E061"},
      {~S(<div CLASS="static" class={@title}>Text</div>), "E061"},
      {~S(<button aria-label="first" ARIA-LABEL="second">Open</button>), "E061"},
      {~S(<button phx-click="open" DATA-LIVE-LIFT-ACTION="other">Open</button>), "E061"},
      {~S(<button data-live-lift-action="open">Open</button>), "E061"},
      {~S(<div data-live-lift-state="{}">State</div>), "E061"},
      {~S(<div data-live-lift-key="1">Key</div>), "E061"},
      {~S(<input name="note" DATA-LIVE-LIFT-DRAFT="draft" />), "E061"},
      {~S(<div phx-hook="CustomHook">Hook</div>), "E063"},
      {~S(<div PHX-HOOK="CustomHook">Hook</div>), "E063"},
      {~S(<div phx-update="ignore">Ignore</div>), "E063"},
      {~S(<div Phx-Update="stream">Stream</div>), "E063"},
      {~S(<button phx-throttle="100">Fast</button>), "E063"},
      {~S(<div phx-click-away="close">Modal</div>), "E063"},
      {~S(<div phx-window-keydown="nav">Nav</div>), "E063"},
      {~S(<div phx-window-focus="focus">Focus</div>), "E063"},
      {~S(<input phx-keydown="down" />), "E063"},
      {~S(<input phx-keyup="up" />), "E063"},
      {~S(<input phx-blur="blur" />), "E063"},
      {~S(<input phx-focus="focus" />), "E063"},
      {~S(<div phx-mounted="ready">Mounted</div>), "E063"},
      {~S(<div phx-remove="bye">Remove</div>), "E063"},
      {~S(<button phx-disable-with="Saving...">Save</button>), "E063"},
      {~S(<div phx-viewport-top="prev">Prev</div>), "E063"},
      {~S(<div phx-viewport-bottom="next">Next</div>), "E063"},
      {~S(<math><mi>x</mi></math>), "E064"},
      {~S(<mAtH><mi>x</mi></mAtH>), "E064"},
      {~S(<html><body>Hi</body></html>), "E064"},
      {~S(<hTmL><p>Hi</p></hTmL>), "E064"},
      {~S(<head><title>Hi</title></head>), "E064"},
      {~S(<hEaD></hEaD>), "E064"},
      {~S(<body><p>Hi</p></body>), "E064"},
      {~S(<bOdY><p>Hi</p></bOdY>), "E064"},
      {~S(<frameset></frameset>), "E064"},
      {~S(<fRaMeSeT></fRaMeSeT>), "E064"},
      {~S(<image href="/logo.png" />), "E064"},
      {~S(<iMaGe href="/logo.png" />), "E064"},
      {~S(<svg><desc><image href="/logo.png" /></desc></svg>), "E064"},
      {~S(<fOrm phx-submit="save"><iNput type="checkbox" name="flag" /></fOrm>), "E063"},
      {~S(<fOrm phx-submit="save"><sElEcT MULTIPLE name="kind"><oPtIoN>A</oPtIoN></sElEcT></fOrm>),
       "E063"},
      {~S(<iNput TYPE="RADIO" NAME="kind" phx-change="open" />), "E063"},
      {~S(<tExTaRea><span>not text</span></tExTaRea>), "E061"},
      {~S(<textarea><!-- note --></textarea>), "E064"},
      {~S(<table><col /></table>), "E064"},
      {~S(<tAbLe><cOl /></tAbLe>), "E064"},
      {~S(<bR>child</bR>), "E064"},
      {~S(<iNput name="a">child</iNput>), "E064"},
      {~S(<input name="note" data-live-lift-draft="draft" />), "E054"},
      {~S'<button phx-click={Phoenix.LiveView.JS.push("open")}>Open</button>', "E053"}
    ]

    wrappers =
      StreamData.list_of(StreamData.member_of(~w(div section article)), max_length: 5)
      |> StreamData.seeded(20_261_125)
      |> Enum.take(16)

    file = "ineligible_template.ex"
    mode = {:liveview, ["open", "save"]}

    for {fragment, code} <- rejected,
        {tags, index} <- Enum.with_index(wrappers, 40),
        parser <- [Parser, FallbackParser] do
      source = Enum.reduce(tags, fragment, &"<#{&1}>\n#{&2}\n</#{&1}>")

      error =
        assert_raise ArgumentError, fn ->
          parser.parse!(source, file, index) |> Template.compile_parsed(file, mode)
        end

      assert Exception.message(error) =~
               ~r/^#{Regex.escape(file)}:#{index + length(tags)}(?::\d+)?:.*\(#{code}\)/,
             "#{inspect(parser)} returned #{Exception.message(error)} for #{source}"
    end
  end

  test "HTML casing preserves supported marked controls and unmarked browser bindings" do
    source = ~S'''
    <input TYPE="TeXt" NAME="note" phx-change="edit" />
    <form phx-submit="server">
      <input type="check&#98;ox" NAME="flag" />
      <select MULTIPLE NAME="kind"><option>A</option></select>
    </form>
    '''

    for parser <- [Parser, FallbackParser] do
      [input, form | _] =
        parser.parse!(source, "form.heex")
        |> Template.compile_parsed("form.heex", {:liveview, ["edit"]})
        |> Enum.filter(&(&1.type == "element"))

      assert %{"type" => "TeXt", "name" => "note", "data-live-lift-change" => "edit"} =
               Map.new(input.attrs, &{&1.name, &1.value})

      html = render_html([form], %{})
      assert html =~ ~S(phx-submit="server")
      assert html =~ ~S(type="check&#98;ox" name="flag")
      assert html =~ ~S(multiple="" name="kind")
      refute html =~ "data-live-lift-submit"
    end
  end

  test "mixed-case HTML tags normalize outside SVG while SVG preserves tag casing and allows image" do
    source = ~S'''
    <tAbLe><tR><td><bR /></td></tR></tAbLe>
    <sElEcT name="kind"><oPtIoN selected={@active}>A</oPtIoN></sElEcT>
    <tExTaRea>
    {@label}</tExTaRea>
    <sVg><linearGradient id="g"></linearGradient><image href="/logo.png" /></sVg>
    '''

    [native, fallback] =
      for parser <- [Parser, FallbackParser] do
        parser.parse!(source, "mixed.heex")
        |> Template.compile_parsed("mixed.heex", {:liveview, []})
      end

    assert native == fallback
    elements = Enum.filter(native, &(&1.type == "element"))
    assert [table, select, textarea, svg] = elements
    assert table.tag == "table"

    assert [%{tag: "tr", children: [%{tag: "td", children: [%{tag: "br", void: true}]}]}] =
             table.children

    assert select.tag == "select"
    assert [%{tag: "option"}] = select.children
    assert textarea.tag == "textarea"

    assert [%{type: "text", value: "", html_line_break: "\n"}, %{type: "binding"}] =
             textarea.children

    assert svg.tag == "svg"
    assert [%{tag: "linearGradient"}, %{tag: "image"}] = svg.children

    html = render_html(elements, %{active: true, label: "Hi"})
    assert html =~ "<table><tr><td><br></td></tr></table>"
    assert html =~ ~s(<textarea>\nHi</textarea>)

    assert html =~
             ~s(<svg><linearGradient id="g"></linearGradient><image href="/logo.png"></image></svg>)
  end

  test "marked form constraints apply across local components and default slots" do
    components = %{
      "field" => %{file: "fields.ex", line: 1, source: ~S(<input name="profile[note]" />)},
      "change" => %{
        file: "fields.ex",
        line: 5,
        source: ~S(<textarea name="note" phx-change="edit"></textarea>)
      },
      "editor" => %{
        file: "fields.ex",
        line: 16,
        template_line: 17,
        source: ~S'<form phx-submit="save">{render_slot(@inner_block)}</form>'
      }
    }

    rejected = [
      {~S(<form phx-submit="save"><.field /><.field /></form>), "page.heex", 40,
       "duplicate input names"},
      {~S(<form phx-submit="save"><input name="profile" /><.field /></form>), "page.heex", 40,
       "conflicting map input names"},
      {~S(<form><.change /></form>), "page.heex", 40, "phx-change inside a form"},
      {~S(<.editor><input type="radio" name="type" /></.editor>), "fields.ex", 17,
       "checkbox, radio, file or multiple-select control"}
    ]

    for parser <- [Parser, FallbackParser] do
      mode = {:liveview, ["save", "edit"], components}

      for {source, file, line, detail} <- rejected do
        error =
          assert_raise ArgumentError, fn ->
            parser.parse!(source, "page.heex", 40) |> Template.compile_parsed("page.heex", mode)
          end

        assert Exception.message(error) =~ "#{file}:#{line}:"
        assert Exception.message(error) =~ detail
        assert Exception.message(error) =~ "(E063)"
      end

      for source <- [
            ~S(<.editor><.field /><input name="profile[summary]" /></.editor>),
            ~S(<form phx-submit="save_on_server"><.field /><.field /></form>)
          ] do
        assert [%{tag: "form"} = form] =
                 parser.parse!(source, "page.heex", 40)
                 |> Template.compile_parsed("page.heex", mode)

        refute Map.has_key?(form, :form_file)
      end
    end
  end

  test "combined native templates match a fresh render after generated state changes" do
    templates = [
      ~S"""
      <section :if={@visible}>
        <article :for={group <- @groups} id={group.id} title={group.label}>
          <.card title={group.label}>
            <div :for={item <- group.items} :if={item.visible} id={item.id}>
              <.badge label={item.label} />
            </div>
          </.card>
        </article>
      </section>
      """,
      ~S"""
      <main>
        <div :for={group <- @groups} id={group.id}>
          <.card title={group.label}>
            <form :for={item <- group.items} id={item.id} phx-submit="save"
                  phx-target={@myself} phx-value-id={item.id}>
              <input name="profile[note]" value={item.label} data-live-lift-draft={item.id} />
              <textarea name="summary">{@label}</textarea>
              <button type="submit">Save</button>
            </form>
          </.card>
        </div>
      </main>
      """,
      ~S"""
      <div>
        <article :for={item <- @left} id={item.id} :key={item.key}
                 class={["left", item.visible && "active"]}><.badge label={item.label} /></article>
        <article :for={item <- @right} id={item.id} :key={item.key}>
          <p :if={item.visible} title={@label}>{item.label}</p>
        </article>
      </div>
      """,
      ~S"""
      <aside>
        <section :for={group <- @groups} id={group.id}>
          <header><.card title={group.label}>{@label}</.card></header>
          <ul>
            <li :for={item <- group.items} id={item.id}>
              <button phx-click="open" phx-value-id={item.id}>{item.label}</button>
              <button :if={item.visible} phx-click={Phoenix.LiveView.JS.focus()}>Focus</button>
            </li>
          </ul>
        </section>
      </aside>
      """
    ]

    components = %{
      "badge" => %{file: "combined.ex", line: 1, source: ~S(<strong>{@label}</strong>)},
      "card" => %{
        file: "combined.ex",
        line: 1,
        source: ~S'<article title={@title}>{render_slot(@inner_block)}</article>'
      }
    }

    samples =
      StreamData.fixed_map(%{
        count: StreamData.integer(2..5),
        label: StreamData.member_of(["", "é", "< & >", ~s("quoted")]),
        alternate: StreamData.member_of(["Changed", "A & B", "🚀"])
      })
      |> StreamData.seeded(20_261_126)
      |> Enum.take(64)

    cases =
      for source <- templates,
          %{count: count, label: label, alternate: alternate} <- samples do
        file = "combined.ex"
        mode = {:liveview, ["open", "save"], components}
        tree = Parser.parse!(source, file) |> Template.compile_parsed(file, mode)
        assert tree == FallbackParser.parse!(source, file) |> Template.compile_parsed(file, mode)

        items = fn prefix ->
          Enum.map(1..count, fn index ->
            %{id: "#{prefix}-#{index}", key: index, label: label, visible: rem(index, 2) == 0}
          end)
        end

        groups = Enum.map(1..2, &%{id: "group-#{&1}", label: label, items: items.("group-#{&1}")})

        initial = %{
          groups: groups,
          left: items.("left"),
          right: items.("right"),
          label: label,
          visible: true
        }

        reordered = %{
          initial
          | groups: Enum.reverse(groups),
            left: Enum.reverse(initial.left),
            right: tl(initial.right)
        }

        edited = %{
          reordered
          | groups:
              Enum.map(reordered.groups, fn group ->
                items = Enum.reverse(group.items)
                changed = %{hd(items) | label: alternate, visible: !hd(items).visible}
                %{group | items: [changed | tl(items)]}
              end),
            left: [%{hd(reordered.left) | label: alternate} | tl(reordered.left)],
            label: alternate
        }

        hidden = %{edited | visible: false, groups: tl(edited.groups), left: []}
        restored = %{edited | right: initial.right}

        %{
          tree: tree,
          state: initial,
          html: render_html(tree, initial),
          updates:
            Enum.map([reordered, edited, hidden, restored], fn state ->
              %{state: state, html: render_html(tree, state)}
            end)
        }
      end

    assert_dom_parity(cases, updates: 1_024)
  end

  test "native bindings match independent Phoenix HEEx renders" do
    templates = [
      ~S(<main><p :if={@visible} class={["base", @active && "active"]} title={@title}><!-- note <!doctype html> {@ignored} -->&#123;label&#125; {@label}</p><input required value={@label} /></main>),
      ~S(<ul><li :for={item <- @items} :key={item.id} id={item.id}><.badge label={item.label} /></li></ul>),
      ~S(<.card title={@title}><label for="note">Note</label><textarea id="note">{@label}</textarea></.card>),
      ~S(<form id="prefs" phx-submit="save" phx-change="validate" phx-auto-recover="ignore"><input name="profile[note]" value={@label} data-live-lift-draft={@scope} phx-debounce="blur" /><button type="submit">Save</button></form>),
      ~S(<section><p :if={@visible}>left<%!-- { @unused } --%>right<!-- one <%!-- hidden --> --%> two -->{@label}</p></section>),
      ~S(<section id={@scope} class={@title} aria-label={@attribute}><.badge label={@attribute} /></section>),
      ~S(<section><select multiple name="types[]" phx-change="server"><option value={@attribute} selected={@active}>{@label}</option></select><select name="type" phx-change="validate"><option>A</option></select><textarea name="note" phx-change="validate">{@label}</textarea></section>),
      ~S(<.card title={"A & B"}><.badge label={@label} /><span title={@attribute}>{@label}</span></.card>),
      ~S'<div><button phx-click={Phoenix.LiveView.JS.focus(to: {:inner, "#entry"})}>Focus</button><button phx-click="open" phx-value-id={@scope}>Open</button><input id="entry" type="checkbox" checked={@active} /></div>'
    ]

    badge = ~S(<strong>{@label}</strong>)
    card = ~S'<article title={@title}>{render_slot(@inner_block)}</article>'
    file = "native_oracle.ex"

    components = %{
      "badge" => %{file: file, line: 1, source: badge},
      "card" => %{file: file, line: 1, source: card}
    }

    samples =
      StreamData.fixed_map(%{
        label: StreamData.member_of(["", ~s(<hello "there">), "R&D", "É", "🚀"]),
        title: StreamData.member_of([nil, false, "A & B"]),
        attribute: StreamData.member_of([nil, false, true, 0, -17, "", ~s(A & "B")]),
        visible: StreamData.member_of([nil, false, true, 0]),
        active: StreamData.member_of([nil, false, true]),
        scope: StreamData.member_of(["record-a", "record-b"]),
        items: StreamData.list_of(StreamData.member_of(["Tea", "É", "R&D"]), max_length: 4)
      })
      |> StreamData.seeded(20_261_127)
      |> Enum.take(64)

    cases =
      Enum.flat_map(Enum.with_index(templates), fn {source, index} ->
        module = Module.concat(__MODULE__, "NativeOracle#{index}")

        Module.create(
          module,
          quote do
            use Phoenix.Component

            def render(var!(assigns)), do: sigil_H(unquote({:<<>>, [], [source]}), [])
            defp badge(var!(assigns)), do: sigil_H(unquote({:<<>>, [], [badge]}), [])
            defp card(var!(assigns)), do: sigil_H(unquote({:<<>>, [], [card]}), [])
          end,
          Macro.Env.location(__ENV__)
        )

        tree = Template.compile_liveview(source, file, ["open", "save", "validate"], components)

        Enum.map(samples, fn state ->
          state =
            Map.update!(state, :items, fn items ->
              Enum.map(Enum.with_index(items, 1), fn {label, index} ->
                %{id: "item-#{index}", label: label}
              end)
            end)

          updated = %{
            state
            | label: "#{state.label}!",
              active: state.active != true,
              attribute: if(is_nil(state.attribute), do: true, else: nil),
              visible: state.visible in [nil, false],
              items: Enum.reverse(state.items)
          }

          first_render = independent_render(tree, state, module)

          Map.merge(first_render, %{
            tree: tree,
            updates: [independent_render(tree, updated, module)]
          })
        end)
      end)

    assert_dom_parity(cases, updates: 576, phoenix_renders: 1_152)
  end

  test "native class bindings preserve an empty attribute like Phoenix HEEx" do
    source = ~S(<p class={@classes} title={@title}>Status</p>)
    module = Module.concat(__MODULE__, "ClassOracle")

    Module.create(
      module,
      quote do
        use Phoenix.Component

        def render(var!(assigns)), do: sigil_H(unquote({:<<>>, [], [source]}), [])
      end,
      Macro.Env.location(__ENV__)
    )

    tree = Template.compile_liveview(source, "class_oracle.ex", [])
    initial = independent_render(tree, %{classes: "ready", title: "Now"}, module)

    updates =
      Enum.map([nil, false, true, "", [], ["next", false], "ready"], fn classes ->
        independent_render(tree, %{classes: classes, title: nil}, module)
      end)

    for render <- [initial | updates], do: assert(render.html == render.phoenixHTML)

    assert_dom_parity([Map.merge(initial, %{tree: tree, updates: updates})],
      updates: 7,
      phoenix_renders: 8
    )
  end

  defp independent_render(tree, state, module) do
    phoenix_html =
      state |> module.render() |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()

    %{state: state, html: render_html(tree, state), phoenixHTML: phoenix_html}
  end

  defp render_html(tree, state),
    do: tree |> Template.render_server(state) |> Phoenix.HTML.safe_to_string()

  defp assert_dom_parity(cases, expected \\ []) do
    file =
      Path.join(
        System.tmp_dir!(),
        "live_lift_template_parity_#{System.unique_integer([:positive])}.json"
      )

    try do
      File.write!(file, Jason.encode!(cases))
      script = Path.expand("../../bench/template_parity.mjs", __DIR__)
      {output, status} = System.cmd("node", [script, file], stderr_to_stdout: true)
      assert status == 0, output
      assert output =~ "#{length(cases)} template cases matched"
      if updates = expected[:updates], do: assert(output =~ "#{updates} template updates matched")

      if phoenix_renders = expected[:phoenix_renders],
        do: assert(output =~ "#{phoenix_renders} Phoenix HEEx renders matched")
    after
      File.rm(file)
    end
  end
end

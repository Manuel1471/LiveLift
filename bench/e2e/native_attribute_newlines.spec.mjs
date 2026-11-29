import {execFileSync} from "node:child_process";
import {readFileSync} from "node:fs";
import {fileURLToPath} from "node:url";
import {expect, test} from "@playwright/test";

const repo = fileURLToPath(new URL("../../", import.meta.url));
const hookSource = readFileSync(new URL("../../assets/js/live_lift/client_hook.js", import.meta.url), "utf8");

test("native HEEx attributes and text preserve newline values after client renders", async ({page}) => {
  const probe = `
    alias LiveLift.Template
    cases = [
      %{name: "CRLF", note: Jason.decode!(~S("a\\r\\nb"))},
      %{name: "CR", note: Jason.decode!(~S("a\\rb"))},
      %{name: "LF", note: Jason.decode!(~S("a\\nb"))}
    ]
    source = ~S(<button phx-click="inc" phx-value-note={@note} title={@note}>{@note}<span>{@count}</span></button>)
    tree = Template.compile_liveview(source, "native_attribute_newlines.ex", ["inc"])
    fixtures = Enum.map(cases, fn %{name: name, note: note} ->
      html = tree |> Template.render_server(%{note: note, count: 0}) |> Phoenix.HTML.safe_to_string()
      %{name: name, note: note, html: html}
    end)
    IO.puts(Jason.encode!(%{tree: tree, fixtures: fixtures}))
  `;
  const fixture = JSON.parse(execFileSync("mix", ["run", "--no-start", "--no-compile", "-e", probe], {
    cwd: repo,
    encoding: "utf8",
  }).trim());

  const results = await page.evaluate(async ({source, tree, fixtures}) => {
    const url = URL.createObjectURL(new Blob([source], {type: "text/javascript"}));
    try {
      const {createClientHook} = await import(url);
      return fixtures.map((entry) => {
        const root = document.createElement("div");
        root.dataset.liveLiftModule = "Newlines";
        root.dataset.liveLiftMode = "component";
        root.dataset.liveLiftState = JSON.stringify({note: entry.note, count: 0});
        root.innerHTML = entry.html;
        document.body.append(root);

        const sent = [];
        const hook = {
          ...createClientHook({Newlines: {
            template: tree,
            actions: {inc: (state) => ({...state, count: state.count + 1})},
          }}),
          el: root,
          pushEventTo: (_target, _event, params) => sent.push(params),
        };
        hook.mounted();
        const button = root.querySelector("button");
        const sample = () => ({
          paramAttribute: button.getAttribute("phx-value-note"),
          title: button.getAttribute("title"),
          textContent: button.textContent,
          countText: button.querySelector("span").textContent,
        });
        const before = sample();
        button.click();
        const afterFirstClick = sample();
        button.click();
        const afterSecondClick = sample();
        hook.destroyed();
        root.remove();
        return {name: entry.name, before, afterFirstClick, afterSecondClick, sent};
      });
    } finally {
      URL.revokeObjectURL(url);
    }
  }, {source: hookSource, tree: fixture.tree, fixtures: fixture.fixtures});

  for (const result of results) {
    const browserValue = fixture.fixtures.find(({name}) => name === result.name).note.replace(/\r\n?/g, "\n");
    const expectedDom = {
      paramAttribute: browserValue,
      title: browserValue,
    };
    expect(result.before, `${result.name} SSR DOM`).toEqual({
      ...expectedDom,
      textContent: `${browserValue}0`,
      countText: "0",
    });
    expect(result.afterFirstClick, `${result.name} after first click`).toEqual({
      ...expectedDom,
      textContent: `${browserValue}1`,
      countText: "1",
    });
    expect(result.afterSecondClick, `${result.name} after second click`).toEqual({
      ...expectedDom,
      textContent: `${browserValue}2`,
      countText: "2",
    });
    expect(result.sent.map(({note}) => note), `${result.name} event params`).toEqual([browserValue, browserValue]);
  }
});

test("client renders match Phoenix.Component for line breaks split across bindings", async ({page}) => {
  const probe = `
    alias LiveLift.Template
    defmodule NativeAttributeNewlineSSR do
      use Phoenix.Component
      def render(assigns), do: ~H"<div>{@left}{@right}<span>{@count}</span></div>"
    end
    state = %{
      left: Jason.decode!(~S("a\\r")),
      right: Jason.decode!(~S("\\nb")),
      count: 0
    }
    source = ~S(<div>{@left}{@right}<span>{@count}</span></div>)
    tree = Template.compile_liveview(source, "native_attribute_newlines.ex", [])
    html = state |> NativeAttributeNewlineSSR.render() |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
    IO.puts(Jason.encode!(%{tree: tree, state: state, html: html}))
  `;
  const fixture = JSON.parse(execFileSync("mix", ["run", "--no-start", "--no-compile", "-e", probe], {
    cwd: repo,
    encoding: "utf8",
  }).trim());

  const actual = await page.evaluate(async ({source, tree, state, html}) => {
    const url = URL.createObjectURL(new Blob([source], {type: "text/javascript"}));
    try {
      const {createClientHook} = await import(url);
      const root = document.createElement("main");
      root.dataset.liveLiftModule = "SplitNewlines";
      root.dataset.liveLiftMode = "component";
      root.dataset.liveLiftState = JSON.stringify(state);
      root.innerHTML = html;
      document.body.append(root);

      const hook = {...createClientHook({SplitNewlines: {template: tree, actions: {}}}), el: root};
      hook.mounted();
      const content = root.querySelector("div");
      const initial = {textContent: content.textContent, countText: content.querySelector("span").textContent};
      hook.render({...state, count: 1});
      const updated = {textContent: content.textContent, countText: content.querySelector("span").textContent};
      hook.destroyed();
      root.remove();
      return {initial, updated};
    } finally {
      URL.revokeObjectURL(url);
    }
  }, {source: hookSource, tree: fixture.tree, state: fixture.state, html: fixture.html});

  expect(actual).toEqual({
    initial: {textContent: "a\nb0", countText: "0"},
    updated: {textContent: "a\nb1", countText: "1"},
  });
});

test("a nested client component keeps newline parity across its own bindings", async ({page}) => {
  const probe = `
    alias LiveLift.Template
    defmodule NestedNewlineSSR do
      use Phoenix.Component
      def render(assigns), do: ~H"<div>{@left}{@right}<span>{@count}</span></div>"
    end
    state = %{left: Jason.decode!(~S("a\\r")), right: Jason.decode!(~S("\\nb")), count: 0}
    tree = Template.compile_liveview(~S(<div>{@left}{@right}<span>{@count}</span></div>), "nested_newlines.ex", [])
    html = state |> NestedNewlineSSR.render() |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
    IO.puts(Jason.encode!(%{tree: tree, state: state, html: html}))
  `;
  const fixture = JSON.parse(execFileSync("mix", ["run", "--no-start", "--no-compile", "-e", probe], {
    cwd: repo,
    encoding: "utf8",
  }).trim());

  const actual = await page.evaluate(async ({source, tree, state, html}) => {
    const url = URL.createObjectURL(new Blob([source], {type: "text/javascript"}));
    try {
      const {createClientHook} = await import(url);
      const root = document.createElement("main");
      root.dataset.liveLiftModule = "Root";
      root.dataset.liveLiftMode = "component";
      root.dataset.liveLiftState = JSON.stringify(state);
      root.innerHTML = html;
      document.body.append(root);
      const props = ["left", "right", "count"].map((name) => ({
        name,
        expr: {type: "path", root: "state", fields: [name]},
      }));
      const views = {
        Root: {template: [{type: "component", module: "Part", props}], actions: {}},
        Part: {component: true, template: tree},
      };
      const hook = {...createClientHook(views), el: root};
      hook.mounted();
      hook.render({...state, count: 1});
      const content = root.querySelector("div");
      const result = {textContent: content.textContent, countText: content.querySelector("span").textContent};
      hook.destroyed();
      root.remove();
      return result;
    } finally {
      URL.revokeObjectURL(url);
    }
  }, {source: hookSource, ...fixture});

  expect(actual).toEqual({textContent: "a\nb1", countText: "1"});
});

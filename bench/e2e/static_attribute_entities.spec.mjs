import {execFileSync} from "node:child_process";
import {readFileSync} from "node:fs";
import {fileURLToPath} from "node:url";
import {expect, test} from "@playwright/test";

const repo = fileURLToPath(new URL("../../", import.meta.url));
const hookSource = readFileSync(new URL("../../assets/js/live_lift/client_hook.js", import.meta.url), "utf8");

test("static attribute entities retain their Phoenix values after client rendering", async ({page}) => {
  const probe = `
    alias LiveLift.Template
    source = ~S(<div><a href="/docs?page=1&copy=plain">Literal</a><a href="/docs?page=1&amp;copy=plain">Escaped</a></div>)
    tree = Template.compile_liveview(source, "attribute_entities.ex", [])
    html = tree |> Template.render_server(%{}) |> Phoenix.HTML.safe_to_string()
    IO.puts(Jason.encode!(%{tree: tree, html: html}))
  `;
  const fixture = JSON.parse(execFileSync("mix", ["run", "--no-start", "--no-compile", "-e", probe], {
    cwd: repo, encoding: "utf8",
  }).trim());

  await page.setContent(`<div id="root">${fixture.html}</div>`);
  const actual = await page.evaluate(async ({source, tree}) => {
    const url = URL.createObjectURL(new Blob([source], {type: "text/javascript"}));
    try {
      const {createClientHook} = await import(url);
      const root = document.querySelector("#root");
      const before = [...root.querySelectorAll("a")].map((link) => link.getAttribute("href"));
      root.dataset.liveLiftModule = "Parity";
      root.dataset.liveLiftState = "{}";
      const hook = {...createClientHook({Parity: {template: tree, actions: {}}}), el: root};
      hook.mounted();
      hook.render();
      const after = [...root.querySelectorAll("a")].map((link) => link.getAttribute("href"));
      hook.destroyed();
      return {before, after};
    } finally {
      URL.revokeObjectURL(url);
    }
  }, {source: hookSource, tree: fixture.tree});

  expect(actual.before).toEqual(["/docs?page=1&copy=plain", "/docs?page=1&copy=plain"]);
  expect(actual.after).toEqual(actual.before);
});

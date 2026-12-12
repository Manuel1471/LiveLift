import {execFileSync} from "node:child_process";
import {readFileSync} from "node:fs";
import {fileURLToPath} from "node:url";
import {test, expect} from "@playwright/test";
import {gotoLiveLift} from "./support.mjs";

const repo = fileURLToPath(new URL("../../", import.meta.url));
const hookSource = readFileSync(new URL("../../assets/js/live_lift/client_hook.js", import.meta.url), "utf8");

const viewChunk = /\/assets\/js\/chunks\/LiveLiftDemo[^/]+\.js$/;
const counterChunk = /\/assets\/js\/chunks\/LiveLiftDemoWeb\.NativeCounterComponent-[^/]+\.js$/;

test("native navigation fetches only the mounted island's view", async ({page}) => {
  const views = [];
  page.on("request", (request) => {
    const path = new URL(request.url()).pathname;
    if (viewChunk.test(path)) views.push(path);
  });
  await gotoLiveLift(page, "/native-counter-server");
  expect(views).toEqual([]);
  if (process.env.LIVE_LIFT_TEST_DEPLOY === "1") {
    await expect(page.locator('script[src*="/assets/js/app-"]')).toHaveCount(1);
  }

  await page.getByRole("link", {name: "Optimistic counter"}).click();
  const root = page.locator("#native-counter");
  await expect(root).toHaveAttribute("data-live-lift-load", "ready");
  expect(views).toHaveLength(1);
  expect(views[0]).toMatch(counterChunk);
  await root.getByRole("button", {name: "Add one"}).click();
  await expect(root.locator("output")).toHaveText("1");
  await expect(root).toHaveAttribute("data-live-lift-server-revision", "1");
});

test("a click during loading reaches LiveView and initializes the latest snapshot", async ({page}) => {
  let release;
  const held = new Promise((resolve) => { release = resolve; });
  await page.route(counterChunk, async (route) => {
    await held;
    await route.continue();
  });
  try {
    await page.goto("/native-counter", {waitUntil: "domcontentloaded"});
    const root = page.locator("#native-counter");
    await expect(root).toHaveAttribute("data-live-lift-load", "loading");
    const button = root.getByRole("button", {name: "Add one"});
    await button.evaluate((control) => control.click());
    await expect(root).toHaveAttribute("data-live-lift-server-revision", "1");
    await expect(root).toHaveAttribute("data-live-lift-ack-seq", "0");
    release();
    await expect(root).toHaveAttribute("data-live-lift-load", "ready");
    await expect(root.locator("output")).toHaveText("1");
    await button.click();
    await expect(root.locator("output")).toHaveText("2");
    await expect(root).toHaveAttribute("data-live-lift-ack-seq", "1");
  } finally {
    release();
  }
});

test("lazy hydration reorders the latest state without replacing SSR rows or focus", async ({page}) => {
  const probe = `
    alias LiveLift.Template
    defmodule LazyReorderSSR do
      use Phoenix.Component
      def render(assigns) do
        ~H"""
        <ul>
          <li :for={item <- @items} :key={item.id} id={item.id}><button>{item.label}</button></li>
        </ul>
        """
      end
    end
    source = ~S(<ul><li :for={item <- @items} :key={item.id} id={item.id}><button>{item.label}</button></li></ul>)
    tree = Template.compile_liveview(source, "lazy_reorder.ex", [])
    state = %{items: [%{id: "a", label: "A"}, %{id: "b", label: "B"}]}
    html = state |> LazyReorderSSR.render() |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()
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
      root.dataset.liveLiftModule = "LazyReorder";
      root.dataset.liveLiftMode = "component";
      root.dataset.liveLiftState = JSON.stringify(state);
      root.setAttribute("phx-update", "ignore");
      root.innerHTML = html;
      document.body.append(root);

      const rowA = root.querySelector("#a");
      const rowB = root.querySelector("#b");
      const buttonB = rowB.querySelector("button");
      buttonB.focus();
      const initial = [...root.querySelectorAll("li")].map((row) => row.id);
      const focusBefore = document.activeElement === buttonB;

      let release;
      const delayedImport = new Promise((resolve) => { release = resolve; });
      const hook = {
        ...createClientHook({LazyReorder: () => delayedImport}),
        el: root,
      };
      const mounting = hook.mounted();
      await Promise.resolve();

      const nextState = {items: [...state.items].reverse()};
      root.dataset.liveLiftState = JSON.stringify(nextState);
      hook.updated();
      const loading = [...root.querySelectorAll("li")].map((row) => row.id);
      const loadingPreservedDom = root.querySelector("#a") === rowA && root.querySelector("#b") === rowB;
      const focusDuringLoad = document.activeElement === buttonB;

      release({views: {LazyReorder: {template: tree, actions: {}}}});
      await mounting;

      const rows = [...root.querySelectorAll("li")];
      const result = {
        initial,
        loading,
        loadingPreservedDom,
        focusBefore,
        focusDuringLoad,
        finalOrder: rows.map((row) => row.id),
        identityPreserved: root.querySelector("#a") === rowA && root.querySelector("#b") === rowB,
        focusAfterLoad: document.activeElement === buttonB,
        stateOrder: hook.state.items.map(({id}) => id),
        labels: rows.map((row) => row.textContent),
      };
      hook.destroyed();
      root.remove();
      return result;
    } finally {
      URL.revokeObjectURL(url);
    }
  }, {source: hookSource, tree: fixture.tree, state: fixture.state, html: fixture.html});

  expect(actual).toEqual({
    initial: ["a", "b"],
    loading: ["a", "b"],
    loadingPreservedDom: true,
    focusBefore: true,
    focusDuringLoad: true,
    finalOrder: ["b", "a"],
    identityPreserved: true,
    focusAfterLoad: true,
    stateOrder: ["b", "a"],
    labels: ["B", "A"],
  });
});

test("an unavailable view signals the error and leaves native events connected", async ({page}) => {
  const errors = [];
  page.on("pageerror", (error) => errors.push(error.message));
  await page.route(counterChunk, (route) => route.abort());
  await page.goto("/native-counter");
  const root = page.locator("#native-counter");
  await expect(root).toHaveAttribute("data-live-lift-load", "error");
  await expect(root.getByRole("status").filter({hasText: "Local updates could not load"})).toBeVisible();
  await expect.poll(() => errors).toEqual(["LiveLift view failed to load"]);
  await root.getByRole("button", {name: "Add one"}).click();
  await expect(root).toHaveAttribute("data-live-lift-server-revision", "1");
  await expect(root).toHaveAttribute("data-live-lift-ack-seq", "0");
});

test("view load reports omit the underlying exception", async ({page}) => {
  await page.addInitScript(() => {
    window.liveLiftErrors = [];
    window.addEventListener("error", ({message, error}) => {
      window.liveLiftErrors.push({message, cause: error?.cause?.message ?? null});
    });
  });
  await page.route(counterChunk, (route) => route.fulfill({
    contentType: "text/javascript",
    body: 'throw new Error("private loader detail");',
  }));
  await page.goto("/native-counter");
  await expect(page.locator("#native-counter")).toHaveAttribute("data-live-lift-load", "error");
  await expect.poll(() => page.evaluate(() => window.liveLiftErrors)).toEqual([
    {message: expect.stringMatching(/^(?:Uncaught Error: |Error: )?LiveLift view failed to load$/), cause: null},
  ]);
});

test("view load reports fall back to the console without reportError", async ({page}) => {
  await page.addInitScript(() => {
    window.reportError = undefined;
    window.liveLiftErrors = [];
    const logError = console.error.bind(console);
    console.error = (...args) => {
      window.liveLiftErrors.push(args.map((arg) => arg?.message ?? String(arg)));
      logError(...args);
    };
  });
  await page.route(counterChunk, (route) => route.abort());
  await page.goto("/native-counter");
  await expect(page.locator("#native-counter")).toHaveAttribute("data-live-lift-load", "error");
  await expect.poll(() => page.evaluate(() => window.liveLiftErrors)).toEqual([
    ["LiveLift view failed to load"],
  ]);
});

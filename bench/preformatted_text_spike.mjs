import {execFileSync} from "node:child_process";
import {readFileSync} from "node:fs";
import {isDeepStrictEqual} from "node:util";
import {chromium, firefox, webkit} from "@playwright/test";

const root = new URL("../", import.meta.url);
const output = execFileSync("mix", ["run", "--no-compile", "bench/preformatted_text_spike.exs"], {
  cwd: root, encoding: "utf8",
});
const fixtures = JSON.parse(output);
const runtime = readFileSync(new URL("assets/js/live_lift/client_hook.js", root), "utf8");
const verifyEdits = process.argv.includes("--verify-edits");

for (const engine of [chromium, firefox, webkit]) {
  const browser = await engine.launch();
  try {
    const page = await browser.newPage();
    await page.setContent("<!doctype html><main></main>");
    await page.addScriptTag({type: "module", content: `${runtime}\nwindow.createClientHook = createClientHook;`});
    const results = await page.evaluate((fixtures) => {
      const root = document.querySelector("main");
      const parser = new DOMParser();
      const parse = (html) => parser.parseFromString(html, "text/html").body.firstElementChild;
      return fixtures.map(({name, tag, tree, state, html, updates}) => {
        root.replaceChildren(document.importNode(parse(html), true));
        const text = (element) => {
          return tag === "textarea"
            ? {defaultValue: element.defaultValue, value: element.value}
            : element.textContent;
        };
        const initial = text(root.firstElementChild);
        root.dataset.liveLiftModule = "Spike";
        root.dataset.liveLiftMode = "component";
        root.dataset.liveLiftState = JSON.stringify(state);
        const hook = window.createClientHook({Spike: {template: tree, actions: {}}});
        hook.el = root;
        hook.mounted();
        try {
          hook.render();
          const rendered = text(root.firstElementChild);
          const changes = [];
          let previous = state;
          for (const update of updates) {
            hook.render(update.state, previous);
            changes.push({initial: text(parse(update.html)), rendered: text(root.firstElementChild)});
            previous = update.state;
          }
          let edit;
          let authoritative;
          if (tag === "textarea") {
            const control = root.firstElementChild;
            control.focus();
            control.value = "edited\ntext";
            control.setSelectionRange(2, 5);
            hook.render(previous, previous);
            edit = {
              value: control.value,
              focused: document.activeElement === control,
              selection: [control.selectionStart, control.selectionEnd],
            };
            if (updates.length > 0) {
              const update = updates[0];
              hook.render(update.state, previous);
              authoritative = {initial: text(parse(update.html)), rendered: text(root.firstElementChild)};
            }
          }
          return {name, initial, rendered, changes, edit, authoritative};
        } finally {
          hook.destroyed();
        }
      });
    }, fixtures);
    const mismatches = results.filter(({initial, rendered}) => !isDeepStrictEqual(initial, rendered));
    const changes = results.flatMap(({name, changes}) => changes.map((change, index) => ({name, step: index + 1, ...change})));
    const changedMismatches = changes.filter(({initial, rendered}) => !isDeepStrictEqual(initial, rendered));
    const edits = results.filter(({edit}) => edit);
    const editMismatches = edits.filter(({edit}) => !isDeepStrictEqual(edit, {
      value: "edited\ntext", focused: true, selection: [2, 5],
    }));
    const authoritativeMismatches = results.filter(({authoritative}) => authoritative &&
      !isDeepStrictEqual(authoritative.initial, authoritative.rendered));
    console.log(`${engine.name()} ${browser.version()}: ${mismatches.length}/${results.length} initial, ${changedMismatches.length}/${changes.length} updated, ${editMismatches.length}/${edits.length} edited differ`);
    if (!verifyEdits) {
      for (const {name, initial, rendered} of mismatches) console.log(JSON.stringify({name, initial, rendered}));
      for (const mismatch of changedMismatches) console.log(JSON.stringify(mismatch));
    }
    for (const {name, edit} of editMismatches) console.log(JSON.stringify({name, edit}));
    for (const {name, authoritative} of authoritativeMismatches) console.log(JSON.stringify({name, authoritative}));
    if (verifyEdits && (editMismatches.length || authoritativeMismatches.length)) {
      process.exitCode = 1;
    }
  } finally {
    await browser.close();
  }
}

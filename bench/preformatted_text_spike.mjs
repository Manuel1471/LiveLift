import {execFileSync} from "node:child_process";
import {readFileSync} from "node:fs";
import {isDeepStrictEqual} from "node:util";
import {chromium, firefox, webkit} from "@playwright/test";

const root = new URL("../", import.meta.url);
const output = execFileSync("mix", ["run", "--no-compile", "bench/preformatted_text_spike.exs"], {
  cwd: root, encoding: "utf8",
});
const {fixtures, registry} = JSON.parse(output);
const runtime = readFileSync(new URL("assets/js/live_lift/client_hook.js", root), "utf8");
const verify = process.argv.includes("--verify");

for (const engine of [chromium, firefox, webkit]) {
  const browser = await engine.launch();
  try {
    const page = await browser.newPage();
    await page.setContent("<!doctype html><main></main>");
    await page.addScriptTag({type: "module", content: `${runtime}\n${registry}\nwindow.createSpikeHook = () => createClientHook(views);`});
    const results = await page.evaluate((fixtures) => {
      const root = document.querySelector("main");
      const parser = new DOMParser();
      const parse = (html) => parser.parseFromString(html, "text/html").body.firstElementChild;
      const tableShape = (element) => [
        element.localName,
        element.id,
        element.getAttribute("value"),
        element.childElementCount ? [...element.children].map(tableShape) : element.textContent,
      ];
      return fixtures.map(({name, tag, check_row_edit, module, state, html, updates}) => {
        root.replaceChildren(document.importNode(parse(html), true));
        const text = (element) => {
          if (tag === "table") return tableShape(element);
          return tag === "textarea"
            ? {defaultValue: element.defaultValue, value: element.value}
            : element.textContent;
        };
        const initial = text(root.firstElementChild);
        root.dataset.liveLiftModule = module;
        root.dataset.liveLiftMode = "component";
        root.dataset.liveLiftState = JSON.stringify(state);
        const hook = window.createSpikeHook();
        hook.el = root;
        hook.mounted();
        try {
          hook.render();
          const rendered = text(root.firstElementChild);
          const changes = [];
          let previous = state;
          let rowEdit;
          const editedInput = check_row_edit ? root.querySelector("#one input") : null;
          if (editedInput) {
            editedInput.focus();
            editedInput.value = "Edited locally";
            editedInput.setSelectionRange(2, 5);
          }
          for (const update of updates) {
            hook.render(update.state, previous);
            changes.push({initial: text(parse(update.html)), rendered: text(root.firstElementChild)});
            if (editedInput && changes.length === 1) {
              rowEdit = {
                value: root.querySelector("#one input")?.value,
                focused: document.activeElement === editedInput,
                selection: [editedInput.selectionStart, editedInput.selectionEnd],
              };
            }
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
          return {name, initial, rendered, changes, edit, authoritative, rowEdit};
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
    const rowEditMismatches = results.filter(({rowEdit}) => rowEdit && !isDeepStrictEqual(rowEdit, {
      value: "Edited locally", focused: true, selection: [2, 5],
    }));
    console.log(`${engine.name()} ${browser.version()}: ${mismatches.length}/${results.length} initial, ${changedMismatches.length}/${changes.length} updated, ${editMismatches.length}/${edits.length} edited differ`);
    for (const {name, initial, rendered} of mismatches) console.log(JSON.stringify({name, initial, rendered}));
    for (const mismatch of changedMismatches) console.log(JSON.stringify(mismatch));
    for (const {name, edit} of editMismatches) console.log(JSON.stringify({name, edit}));
    for (const {name, authoritative} of authoritativeMismatches) console.log(JSON.stringify({name, authoritative}));
    for (const {name, rowEdit} of rowEditMismatches) console.log(JSON.stringify({name, rowEdit}));
    if (verify && (mismatches.length || changedMismatches.length || editMismatches.length || authoritativeMismatches.length || rowEditMismatches.length)) {
      process.exitCode = 1;
    }
  } finally {
    await browser.close();
  }
}

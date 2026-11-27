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
      const structure = (element) => [
        element.namespaceURI,
        element.localName,
        [...element.attributes]
          .filter(({name}) => !name.startsWith("data-live-lift-"))
          .map(({namespaceURI, name, value}) => [namespaceURI, name, value])
          .sort((left, right) => left[1].localeCompare(right[1])),
        element.childElementCount ? [...element.children].map(structure) : element.textContent,
      ];
      return fixtures.map(({name, tag, check_row_edit, check_keyed_identity, check_svg_attribute, module, state, html, updates}) => {
        root.replaceChildren(document.importNode(parse(html), true));
        const text = (element) => {
          if (tag === "table" || tag === "svg") return structure(element);
          if (tag === "select") {
            return {
              value: element.value, index: element.selectedIndex,
              selected: [...element.selectedOptions].map((option) => option.index),
              options: structure(element),
            };
          }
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
          if (check_svg_attribute) root.querySelector("use").removeAttribute("xlink:href");
          hook.render();
          const rendered = text(root.firstElementChild);
          const changes = [];
          let previous = state;
          let rowEdit;
          let keptKeyedNode;
          const keyedNode = check_keyed_identity ? root.querySelector("#one") : null;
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
            if (check_keyed_identity && changes.length === 1) {
              keptKeyedNode = keyedNode !== null && root.querySelector("#one") === keyedNode &&
                (tag !== "svg" || keyedNode instanceof SVGElement);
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
          return {name, initial, rendered, changes, edit, authoritative, rowEdit, keptKeyedNode};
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
    const replacedKeyedNodes = results.filter(({keptKeyedNode}) => keptKeyedNode === false);
    console.log(`${engine.name()} ${browser.version()}: ${mismatches.length}/${results.length} initial, ${changedMismatches.length}/${changes.length} updated, ${editMismatches.length}/${edits.length} edited differ`);
    for (const {name, initial, rendered} of mismatches) console.log(JSON.stringify({name, initial, rendered}));
    for (const mismatch of changedMismatches) console.log(JSON.stringify(mismatch));
    for (const {name, edit} of editMismatches) console.log(JSON.stringify({name, edit}));
    for (const {name, authoritative} of authoritativeMismatches) console.log(JSON.stringify({name, authoritative}));
    for (const {name, rowEdit} of rowEditMismatches) console.log(JSON.stringify({name, rowEdit}));
    for (const {name} of replacedKeyedNodes) console.log(`${name}: a keyed node was replaced`);
    if (verify && (mismatches.length || changedMismatches.length || editMismatches.length || authoritativeMismatches.length || rowEditMismatches.length || replacedKeyedNodes.length)) {
      process.exitCode = 1;
    }
  } finally {
    await browser.close();
  }
}

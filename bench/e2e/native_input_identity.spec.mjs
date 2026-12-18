import {test, expect} from "@playwright/test";
import {readFileSync} from "node:fs";

const runtime = readFileSync(new URL("../../assets/js/live_lift/client_hook.js", import.meta.url));
const moduleURL = "data:text/javascript;base64," + runtime.toString("base64");

test("form events deduplicate by control lifetime without scanning neighboring fields", async ({page}) => {
  const result = await page.evaluate(async url => {
    const {createClientHook} = await import(url);
    const root = document.createElement("section");
    Object.assign(root.dataset, {liveLiftModule: "Form", liveLiftMode: "component", liveLiftState: "{}"});
    document.body.append(root);
    const events = [];
    const hook = {
      ...createClientHook({Form: {template: [], actions: {edit: state => state}}}),
      el: root,
      pushEventTo: (_el, _event, params) => events.push(params.value),
    };
    hook.mounted();
    const field = document.createElement("input");
    field.setAttribute("phx-change", "edit");
    for (let i = 0; i < 1000; i++) root.append(field.cloneNode());
    root.append(field);
    let scans = 0;
    const original = root.querySelectorAll.bind(root);
    root.querySelectorAll = selector => {
      if (selector === "[phx-change]") scans++;
      return original(selector);
    };
    const fire = (target, name) => target.dispatchEvent(new Event(name, {bubbles: true}));
    field.value = "first";
    fire(field, "input");
    fire(field, "change"); // paired browser commit does not send twice
    const next = field.cloneNode();
    field.replaceWith(next);
    next.value = "first";
    fire(next, "change"); // a new element at the same position is a new edit
    next.value = "second";
    fire(next, "input");
    fire(next, "change");
    next.value = "third";
    fire(next, "input");
    next.name = "replacement";
    fire(next, "change"); // reused element, but now commits to a different field
    hook.destroyed();
    root.remove();
    return {events, scans};
  }, moduleURL);

  expect(result).toEqual({events: ["first", "first", "second", "third", "third"], scans: 0});
});

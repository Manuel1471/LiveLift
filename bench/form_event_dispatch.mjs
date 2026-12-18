// Run with: node bench/form_event_dispatch.mjs [runtime-source]
// Set LIVE_LIFT_CHROME_CHANNEL=chrome to use the machine's installed Chrome.
import {chromium} from "playwright";
import {readFileSync} from "node:fs";
const src = process.argv[2] ?? new URL("../assets/js/live_lift/client_hook.js", import.meta.url);
const moduleURL = "data:text/javascript;base64," + readFileSync(src).toString("base64");
const browser = await chromium.launch({channel: process.env.LIVE_LIFT_CHROME_CHANNEL});
try {
  const page = await browser.newPage();
  console.log("Chromium", browser.version(), "1x CPU, 1,000 unkeyed neighbors; ms per 100 input/change pairs");
  const samples = await page.evaluate(async url => {
    const {createClientHook} = await import(url);
    const root = document.createElement("section");
    Object.assign(root.dataset, {liveLiftModule: "Form", liveLiftMode: "component", liveLiftState: "{}"});
    document.body.append(root);
    let sent = 0;
    const hook = {
      ...createClientHook({Form: {template: [], actions: {edit: state => state}}}), el: root,
      pushEventTo: (_el, _event, {_live_lift_seq: seq}, reply) => {
        sent++;
        reply({revision: seq, ack_seq: seq, state: {}});
      },
    };
    hook.mounted();
    const field = document.createElement("input");
    field.setAttribute("phx-change", "edit");
    for (let i = 0; i < 1000; i++) root.append(field.cloneNode());
    root.append(field);
    const samples = [];
    for (let n = 0; n < 45; n++) {
      const start = performance.now();
      for (let i = 0; i < 100; i++) {
        field.value = String(n * 100 + i);
        field.dispatchEvent(new Event("input", {bubbles: true}));
        field.dispatchEvent(new Event("change", {bubbles: true}));
      }
      if (n >= 5) samples.push(performance.now() - start);
    }
    if (sent !== 4500) throw new Error(`Expected 4500 committed events, got ${sent}`);
    hook.destroyed();
    return samples.sort((a, b) => a - b);
  }, moduleURL);
  console.log(JSON.stringify({n: samples.length, warmup: 5, min: samples[0],
    median: (samples[19] + samples[20]) / 2, p95: samples[37], max: samples.at(-1)}));
} finally { await browser.close(); }

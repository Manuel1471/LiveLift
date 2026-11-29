import {readFileSync} from "node:fs";
import {expect, test} from "@playwright/test";

const source = readFileSync(new URL("../../assets/js/live_lift/client_hook.js", import.meta.url), "utf8");
const runtimeUrl = `data:text/javascript,${encodeURIComponent(source)}`;

test.beforeEach(async ({page}) => {
  await page.goto("about:blank");
  await page.evaluate(async (url) => {
    const {createClientHook} = await import(url);
    window.unicodeFixture = (note) => {
      const el = document.createElement("div");
      el.dataset.liveLiftModule = "UnicodeBoundary";
      el.dataset.liveLiftMode = "component";
      el.dataset.liveLiftState = JSON.stringify({note, count: 0});
      document.body.append(el);

      const sent = [];
      let actionCalls = 0;
      const hook = {
        ...createClientHook({
          UnicodeBoundary: {
            template: [{type: "binding", expr: {type: "path", root: "state", fields: ["note"]}}],
            actions: {
              advance(state) {
                actionCalls += 1;
                return {...state, count: state.count + 1};
              },
            },
          },
        }),
        el,
        pushEventTo: (_target, event, payload) => sent.push({event, payload}),
      };
      return {hook, snapshot: () => ({
        state: {...hook.state},
        actionCalls,
        nextSequence: hook.nextSequence,
        pendingSequences: hook.pending.map(({sequence}) => sequence),
        sent: [...sent],
      })};
    };
  }, runtimeUrl);
});

test("mounts ASCII and emoji state and rejects isolated UTF-16 surrogates", async ({page}) => {
  const mounts = await page.evaluate(() => ["plain ASCII", "😀", "\uD800", "\uDC00"].map((note) => {
    const {hook} = window.unicodeFixture(note);
    try {
      hook.mounted();
      return {state: hook.state.note, text: hook.el.textContent};
    } catch (error) {
      return {error: error.message, text: hook.el.textContent};
    }
  }));

  expect(mounts).toEqual([
    {state: "plain ASCII", text: "plain ASCII"},
    {state: "😀", text: "😀"},
    {error: "Invalid LiveLift Unicode", text: ""},
    {error: "Invalid LiveLift Unicode", text: ""},
  ]);
});

test("rejects malformed params before predicting, sequencing, or sending an event", async ({page}) => {
  const {before, rejected, accepted} = await page.evaluate(() => {
    const {hook, snapshot} = window.unicodeFixture("plain ASCII");
    hook.mounted();
    const button = document.createElement("button");
    hook.el.append(button);
    const before = snapshot();

    const rejected = ["\uD800", "\uDC00"].map((note) => {
      let error = null;
      try {
        // Pass the raw string to the hook before a browser form API can normalize it.
        hook.sendOptimistic(button, "advance", {profile: {note}});
      } catch (failure) {
        error = failure.message;
      }
      return {error, after: snapshot()};
    });
    hook.sendOptimistic(button, "advance", {profile: {note: "😀"}});
    return {before, rejected, accepted: snapshot()};
  });

  expect(before).toEqual({
    state: {note: "plain ASCII", count: 0},
    actionCalls: 0,
    nextSequence: 1,
    pendingSequences: [],
    sent: [],
  });
  expect(rejected).toEqual([
    {error: "Invalid LiveLift Unicode", after: before},
    {error: "Invalid LiveLift Unicode", after: before},
  ]);
  expect(accepted).toEqual({
    state: {note: "plain ASCII", count: 1},
    actionCalls: 1,
    nextSequence: 2,
    pendingSequences: [1],
    sent: [{event: "advance", payload: {profile: {note: "😀"}, _live_lift_seq: 1}}],
  });
});

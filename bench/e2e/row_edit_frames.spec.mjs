import {expect, test} from "@playwright/test";
import {gotoLiveLift} from "./support.mjs";

const netlog = process.env.LIVE_LIFT_CHROMIUM_NETLOG;
if (netlog) {
  test.use({launchOptions: {args: [`--log-net-log=${netlog}`]}});
}

const jsonBytes = (value) => Buffer.byteLength(JSON.stringify(value));

function summarize(bytes) {
  const sorted = bytes.toSorted((left, right) => left - right);
  return {min: sorted[0], median: sorted[Math.floor(sorted.length / 2)], max: sorted.at(-1)};
}

function containsSnapshot(value, escaped) {
  if (typeof value === "string") {
    return value === escaped || value.includes(`data-live-lift-state="${escaped}"`);
  }
  return value !== null && typeof value === "object" &&
    Object.values(value).some((child) => containsSnapshot(child, escaped));
}

test("measure native row edit WebSocket payloads", async ({page, browserName}) => {
  test.skip(process.env.LIVE_LIFT_BENCH !== "1" || browserName !== "chromium",
    "Run with LIVE_LIFT_BENCH=1 in Chromium");
  test.setTimeout(120_000);
  const serverOnly = process.env.LIVE_LIFT_DEMO_SERVER_ONLY === "1";

  for (const rows of [100, 1_000]) {
    let textFrames = 0;
    const opened = page.waitForEvent("websocket", {
      predicate: (socket) => {
        if (new URL(socket.url()).pathname !== "/live/websocket") return false;
        if (netlog) socket.on("framereceived", ({payload}) => {
          if (typeof payload === "string") textFrames++;
        });
        return true;
      },
    });
    await gotoLiveLift(page, `/native-list?rows=${rows}`);
    const socket = await opened;
    const island = page.locator("#native-list[phx-hook='LiveLift']");
    await expect(island).toHaveCount(serverOnly ? 0 : 1);
    const root = page.locator('section[aria-label="Native LiveComponent list"]');
    const input = root.locator(`#row-${rows / 2} input[name="label"]`);
    await expect(root.locator("li")).toHaveCount(rows);
    const samples = [];
    const responseFrames = [];
    const warmups = 5;

    for (let index = 0; index < warmups + 25; index++) {
      let reference;
      let frameNumber;
      const sent = socket.waitForEvent("framesent", {
        predicate: ({payload}) => {
          if (typeof payload !== "string") return false;
          const [, ref, topic, event, body] = JSON.parse(payload);
          if (!topic.startsWith("lv:") || event !== "event" || body.event !== "edit") return false;
          reference = ref;
          return true;
        },
      });
      const received = socket.waitForEvent("framereceived", {
        predicate: ({payload}) => {
          if (typeof payload !== "string") return false;
          const [, ref, topic, event] = JSON.parse(payload);
          if (reference === undefined || ref !== reference || !topic.startsWith("lv:") || event !== "phx_reply") {
            return false;
          }
          frameNumber = textFrames;
          return true;
        },
      });
      const label = `Edited ${String(index).padStart(3, "0")}`;
      const [request, response] = await Promise.all([sent, received, input.fill(label)]);
      const {status, response: {diff}} = JSON.parse(response.payload)[4];
      expect(status).toBe("ok");
      const {r: reply, ...patch} = diff;
      if (!serverOnly) {
        await expect(island).toHaveAttribute("data-live-lift-ack-seq", String(index + 1));
        expect(reply.ack_seq).toBe(index + 1);
      }
      await expect(input).toHaveValue(label);

      // This fixture contains ASCII text. Phoenix escapes its JSON quotes in the HTML attribute.
      const snapshot = serverOnly ? "" : await island.getAttribute("data-live-lift-state");
      const replyState = JSON.stringify(reply?.state);
      const escaped = snapshot.replaceAll('"', "&quot;");
      if (replyState !== undefined && replyState !== snapshot) {
        throw new Error("The reply state and the rendered state differed");
      }
      if (index >= warmups) samples.push({
        request: Buffer.byteLength(request.payload),
        response: Buffer.byteLength(response.payload),
        reply: reply === undefined ? 0 : jsonBytes(reply),
        diffWithoutReply: jsonBytes(patch),
        domSnapshot: Buffer.byteLength(snapshot),
        replySnapshot: replyState === undefined ? 0 : Buffer.byteLength(replyState),
        escapedSnapshot: snapshot && containsSnapshot(patch, escaped) ? Buffer.byteLength(escaped) : 0,
      });
      if (netlog && index >= warmups) responseFrames.push([frameNumber, Buffer.byteLength(response.payload)]);
    }

    const bytes = Object.fromEntries(Object.keys(samples[0]).map((name) => [
      name, summarize(samples.map((sample) => sample[name])),
    ]));
    console.log(JSON.stringify({
      rows, serverOnly, warmups, samples: samples.length, bytes,
      ...(netlog ? {responseFrames} : {}),
    }));
  }
});

import {expect, test} from "@playwright/test";
import {gotoLiveLift} from "./support.mjs";

test("server-only reply preserves the Phoenix reply and refreshes the projected state", async ({page}) => {
  let resolveReply;
  const savedReply = new Promise(resolve => { resolveReply = resolve; });
  page.on("websocket", socket => {
    socket.on("framereceived", ({payload}) => {
      if (typeof payload !== "string") return;
      const frame = JSON.parse(payload);
      const reply = frame[4]?.response?.diff?.r;
      if (frame[3] === "phx_reply" && reply?.saved !== undefined) resolveReply(reply);
    });
  });

  await gotoLiveLift(page, "/native-counter");
  const island = page.locator("#native-counter");
  await island.getByRole("button", {name: "Add one"}).click();
  await expect(island).toHaveAttribute("data-live-lift-ack-seq", "1");
  await island.getByRole("button", {name: "Save on server"}).click();
  await expect(island.getByRole("status", {name: "Counter message"})).toHaveText("Saved 1");
  await expect(island).toHaveAttribute("data-live-lift-server-revision", "2");
  expect(await savedReply).toMatchObject({saved: 1});
  // The unmarked save is authoritative but consumes no client sequence. The
  // next optimistic action starts from the new snapshot, with the label intact.
  await expect(island).toHaveAttribute("data-live-lift-ack-seq", "1");
  await island.getByRole("button", {name: "Add one"}).click();
  await expect(island).toHaveAttribute("data-live-lift-ack-seq", "2");
  await expect(island.locator("output")).toHaveText("2");
  await expect(island.getByRole("status", {name: "Counter message"})).toHaveText("Saved 1");
});

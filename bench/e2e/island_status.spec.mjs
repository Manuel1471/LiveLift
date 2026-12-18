import {test, expect} from "@playwright/test";
import {gotoLiveLift} from "./support.mjs";

async function observe(page) {
  await page.addInitScript(() => {
    window.islandNotices = [];
    for (const type of ["live-lift:status", "live-lift:interrupted"]) {
      document.addEventListener(type, ({target, detail}) => {
        window.islandNotices.push([target.id, type, detail]);
      });
    }
  });
}

test("a debounced field keeps its edit and focus across pending and confirmed status", async ({page}) => {
  await observe(page);
  await gotoLiveLift(page, "/native-form");
  const field = page.getByLabel("Debounced draft");
  const root = page.locator('[phx-hook="LiveLift"]');
  await expect(root).toHaveAttribute("data-live-lift-status", "online");
  await page.evaluate(() => window.liveSocket.enableLatencySim(250));
  await field.fill("customer draft");
  await expect(root).toHaveAttribute("data-live-lift-status", "pending");
  await expect(field).toBeFocused();
  await expect(field).toHaveValue("customer draft");
  await expect(root).toHaveAttribute("data-live-lift-status", "online");
  await expect(root).toHaveAttribute("data-live-lift-ack-seq", "1");
  await expect(field).toBeFocused();
  await expect(field).toHaveValue("customer draft");
  const notices = await page.evaluate(() => window.islandNotices);
  expect(notices.map(n => n[2])).toEqual(["loading", "online", "pending", "online"]);
});

test("a new server instance emits an interruption, not an automatic retry", async ({page}) => {
  await observe(page);
  let sends = 0;
  await page.routeWebSocket(/\/live\/websocket/, browser => {
    const server = browser.connectToServer();
    browser.onMessage(message => {
      const frame = typeof message === "string" ? JSON.parse(message) : null;
      if (frame?.[4]?.event === "inc" && frame[4].value?._live_lift_seq === 1 && ++sends === 1) return;
      server.send(message);
    });
  });
  await gotoLiveLift(page, "/native-counter");
  const root = page.locator("#native-counter");
  await root.getByRole("button", {name: "Add one"}).click();
  await expect(root).toHaveAttribute("data-live-lift-status", "pending");
  await expect.poll(() => sends).toBe(1);
  await page.evaluate(() => window.liveSocket.disconnect());
  await expect(root).toHaveAttribute("data-live-lift-status", "offline");
  await page.evaluate(() => window.liveSocket.connect());
  await expect(root).toHaveAttribute("data-live-lift-status", "online");
  await expect(root.locator("output")).toHaveText("0");
  await expect.poll(() => page.evaluate(() => window.islandNotices.filter(n => n[1] === "live-lift:interrupted")))
    .toEqual([["native-counter", "live-lift:interrupted", "instance-changed"]]);
  expect(sends).toBe(1);
});

test("a failed chunk permits native server clicks without claiming optimistic confirmation", async ({page}) => {
  await observe(page);
  await page.route(/\/assets\/js\/chunks\/LiveLiftDemoWeb\.NativeCounterComponent-[^/]+\.js$/, route => route.abort());
  await page.goto("/native-counter");
  const root = page.locator("#native-counter");
  await expect(root).toHaveAttribute("data-live-lift-status", "server-only");
  await root.getByRole("button", {name: "Add one"}).click();
  await expect(root).toHaveAttribute("data-live-lift-server-revision", "1");
  await expect(root).toHaveAttribute("data-live-lift-status", "server-only");
  expect(await page.evaluate(() => window.islandNotices.map(n => n[2]))).toEqual(["loading", "server-only"]);
});

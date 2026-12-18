import {test, expect} from "@playwright/test";
import {gotoLiveLift} from "./support.mjs";

test("a delayed disabled reply does not reload a different LiveView after navigation", async ({page}) => {
  await gotoLiveLift(page, "/native-counter");
  await page.evaluate(() => {
    const island = document.getElementById("native-counter");
    // Only the test uses LiveView internals to hold the real callback deterministically.
    // The route change and hook destruction below are both driven by LiveView.
    const hook = window.liveSocket.owner(island).getHook(island);
    window.deliverDelayedDisabled = undefined;
    hook.pushEventTo = (_target, _event, _payload, reply) => {
      window.deliverDelayedDisabled = () => {
        if (island.isConnected) throw new Error("The original island is still mounted");
        reply({disabled: true});
      };
    };
  });

  await page.getByRole("button", {name: "Add one"}).click();
  await expect(page.locator("#native-counter output")).toHaveText("1");
  await page.getByRole("link", {name: "Server counter"}).click();
  await expect(page).toHaveURL(/\/native-counter-server$/);
  await expect(page.locator('[phx-hook="LiveLift"]')).toHaveCount(0);
  const server = page.locator('section[aria-label="Native LiveComponent counter"]');
  await expect(server.locator("output")).toHaveText("0");

  const documentRequests = [];
  page.on("request", request => {
    if (request.resourceType() === "document") documentRequests.push(request.url());
  });
  await page.evaluate(() => window.deliverDelayedDisabled());
  await server.getByRole("button", {name: "Add one"}).click();
  await expect(server.locator("output")).toHaveText("1");
  expect(documentRequests, "user navigation must not be followed by a full reload").toEqual([]);
});

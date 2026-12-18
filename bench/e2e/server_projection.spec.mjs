import {expect, test} from "@playwright/test";
import {gotoLiveLift} from "./support.mjs";

test("a real async completion updates the mounted island before the next marked click", async ({page}) => {
  await gotoLiveLift(page, "/native-counter");
  const panel = page.locator("#native-counter");
  const status = panel.getByRole("status", {name: "Counter message"});
  await panel.getByRole("button", {name: "Refresh label asynchronously"}).click();
  await expect(status).toHaveText("Refresh complete");
  await expect(panel).toHaveAttribute("data-live-lift-server-revision", "1");
  await expect(panel).toHaveAttribute("data-live-lift-ack-seq", "0");

  await panel.getByRole("button", {name: "Add one"}).click();
  await expect(panel.getByLabel("Count", {exact: true})).toHaveText("1");
  await expect(panel).toHaveAttribute("data-live-lift-ack-seq", "1");
});

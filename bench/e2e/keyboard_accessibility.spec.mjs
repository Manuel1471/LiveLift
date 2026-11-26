import {expect, test} from "@playwright/test";
import {gotoLiveLift} from "./support.mjs";

function tabKey(browserName) {
  // WebKit on macOS uses Option-Tab for full page traversal by default.
  return browserName === "webkit" && process.platform === "darwin" ? "Alt+Tab" : "Tab";
}

async function tabTo(page, target, key) {
  for (let step = 0; step < 60; step += 1) {
    if (await target.evaluate((element) => element === document.activeElement)) return;
    await page.keyboard.press(key);
  }
  await expect(target).toBeFocused();
}

for (const path of ["/native-counter", "/native-counter-server"]) {
  test(`keyboard activates the counter and its server save on ${path}`, async ({page, browserName}) => {
    const tab = tabKey(browserName);
    await gotoLiveLift(page, path);
    const root = page.getByRole("region", {name: "Native LiveComponent counter"});
    const add = root.getByRole("button", {name: "Add one", exact: true});
    const reset = root.getByRole("button", {name: "Reset on server", exact: true});
    const save = root.getByRole("button", {name: "Save on server", exact: true});
    const count = root.getByRole("status", {name: "Count", exact: true});
    const message = root.getByRole("status", {name: "Counter message", exact: true});

    await expect(count).toHaveAttribute("aria-live", "polite");
    await expect(count).toHaveText("0");
    await tabTo(page, add, tab);
    await page.keyboard.press("Space");
    await expect(count).toHaveText("1");
    if (path === "/native-counter") {
      await expect(page.locator("#native-counter")).toHaveAttribute("data-live-lift-ack-seq", "1");
    }
    await expect(add).toBeFocused();

    await page.keyboard.press(tab);
    await expect(reset).toBeFocused();
    await page.keyboard.press(tab);
    await expect(save).toBeFocused();
    await page.keyboard.press("Enter");
    await expect(message).toHaveAttribute("aria-live", "polite");
    await expect(message).toHaveText("Saved 1");
    await expect(save).toBeFocused();
  });
}

test("keyboard traversal follows a moved keyed row", async ({page, browserName}) => {
  const tab = tabKey(browserName);
  await gotoLiveLift(page, "/native-list?rows=3");
  const root = page.locator("#native-list");
  const row = root.locator("#row-3");
  const input = row.getByRole("textbox", {name: "Label", exact: true});
  const save = row.getByRole("button", {name: "Save row", exact: true});
  const remove = row.getByRole("button", {name: "Remove", exact: true});
  const move = row.getByRole("button", {name: "Move to top", exact: true});

  await tabTo(page, input, tab);
  await page.keyboard.press("ControlOrMeta+A");
  await page.keyboard.type("K");
  await expect(input).toHaveValue("K");
  await expect(root).toHaveAttribute("data-live-lift-ack-seq", "1");
  await expect(input).toBeFocused();

  await page.keyboard.press(tab);
  await expect(save).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(root).toHaveAttribute("data-live-lift-ack-seq", "2");
  await page.keyboard.press(tab);
  await expect(remove).toBeFocused();
  await page.keyboard.press(tab);
  await expect(move).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(root.locator("li").first()).toHaveAttribute("id", "row-3");
  await expect(root).toHaveAttribute("data-live-lift-ack-seq", "3");
  await expect(move).toBeFocused();
  await expect(input).toHaveValue("K");

  await page.keyboard.press(tab);
  await expect(root.locator("#row-1").getByRole("textbox", {name: "Label", exact: true})).toBeFocused();
});

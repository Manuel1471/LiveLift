import {expect, test} from "@playwright/test";
import {gotoLiveLift} from "./support.mjs";

test("the catalog bounds rows and page-local previews across navigation and reload", async ({page}) => {
  await gotoLiveLift(page, "/paged-catalog");
  const rows = page.locator('li[id^="product-"]');
  await expect(rows).toHaveCount(25);
  await page.locator("#product-25 button").click();
  await expect(page.getByLabel("Pinned product")).toHaveText("Product 25");
  await page.getByRole("link", {name: "Next page"}).click();
  await expect(page.locator("#product-26")).toBeVisible();
  await expect(page.locator("#product-25")).toHaveCount(0);
  await expect(page.getByLabel("Pinned product")).toHaveText("None");
  await expect(rows).toHaveCount(25);
  await page.reload();
  await expect(page.locator("#product-50")).toBeVisible();
  await expect(rows).toHaveCount(25);
  await gotoLiveLift(page, "/paged-catalog?after=99975");
  await expect(page.locator("#product-100000")).toBeVisible();
  await expect(page.getByRole("link", {name: "Next page"})).toHaveCount(0);
  await page.getByRole("link", {name: "First page"}).click();
  await expect(page.locator("#product-1")).toBeVisible();
});

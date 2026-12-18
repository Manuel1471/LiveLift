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

test("one connected tab keeps a single bounded island across repeated page transitions", async ({page}) => {
  test.skip(process.env.LIVE_LIFT_CATALOG_SOAK !== "1", "opt-in connected capacity check");
  test.setTimeout(120_000);
  const errors = [];
  page.on("pageerror", e => errors.push(e.message));
  await gotoLiveLift(page, "/paged-catalog");
  const profile = await page.evaluate(async () => {
    const timings = [];
    const ready = async (predicate) => {
      const deadline = performance.now() + 5_000;
      while (!predicate()) {
        if (performance.now() > deadline) throw new Error("Catalog did not reach expected state");
        await new Promise(resolve => requestAnimationFrame(resolve));
      }
    };
    const roots = '[phx-hook="LiveLift"]';
    const output = 'output[aria-label="Pinned product"]';
    for (let i = 0; i < 80; i++) {
      // Model a person scanning each page; unpaced automated navigation isn't supported.
      // LiveView's URL updates count against browser History API rate limits. This
      // pause is only between test actions and is not included in click-to-ready.
      if (i > 0) await new Promise(resolve => setTimeout(resolve, 400));
      const id = i * 25 + 1;
      document.querySelector(`#product-${id} button`).click();
      await ready(() => document.querySelector(output)?.textContent === `Product ${id}`);
      const cursor = String(id + 24);
      const start = performance.now();
      document.querySelector("#catalog-next").click();
      await ready(() => {
        const hooks = document.querySelectorAll(roots);
        return hooks.length === 1 && hooks[0].dataset.liveLiftLoad === "ready"
          && document.querySelector(`#product-${id + 25}`)
          && document.querySelector(output)?.textContent === "None"
          && location.pathname === "/paged-catalog"
          && new URLSearchParams(location.search).get("after") === cursor;
      });
      timings.push(performance.now() - start);
      const rows = [...document.querySelectorAll('li[id^="product-"]')];
      if (rows.length !== 25 || rows.some((row, offset) => row.id !== `product-${id + 25 + offset}`))
        throw new Error(`Visible rows did not match URL cursor ${cursor}`);
    }
    timings.sort((a, b) => a - b);
    return {transitions: timings.length, visibleRows: 25, p50_ms: timings[39], p95_ms: timings[75]};
  });
  expect(profile.transitions).toBe(80);
  expect(errors).toEqual([]);
  console.log("Local connected catalog transitions (click to DOM/ready on an animation frame):", profile);
});

import {expect, test} from "@playwright/test";
import {gotoLiveLift, measureCounterClick} from "./support.mjs";

// Exercise independent browser storage and LiveView processes, not only tabs in
// one cookie jar. The optional profile is small by design; it is not a load SLA.
test("concurrent browser sessions keep distinct authoritative snapshots and saves", async ({browser, baseURL}, testInfo) => {
  const profile = process.env.LIVE_LIFT_SESSION_PROFILE === "1";
  const count = profile ? 8 : 3;
  const contexts = [];
  // Add each context to the cleanup set before attempting to open its page.
  try {
    for (let i = 0; i < count; i++) contexts.push(await browser.newContext({baseURL}));
    const pages = await Promise.all(contexts.map(context => context.newPage()));
    await Promise.all(pages.map(page => gotoLiveLift(page, "/native-counter")));
    const islands = pages.map(page => page.locator("#native-counter"));
    const readings = await Promise.all(pages.map(async (page, i) => {
      const observations = [];
      for (let n = 0; n <= i; n++) observations.push(await measureCounterClick(page, true));
      await islands[i].getByRole("button", {name: "Save on server"}).click();
      await expect(islands[i].getByRole("status", {name: "Counter message"})).toHaveText(`Saved ${i + 1}`);
      return observations;
    }));

    // Reset a single client. Other LiveViews must keep their distinct server
    // states even though all sessions used the same component ID and endpoint.
    await islands[0].getByRole("button", {name: "Reset on server"}).click();
    await expect(islands[0].locator("output")).toHaveText("0");
    await Promise.all(islands.slice(1).map(async (island, index) => {
      const expected = index + 2;
      await expect(island).toHaveAttribute("data-live-lift-ack-seq", String(expected));
      await expect(island.locator("output")).toHaveText(String(expected));
      const canonical = JSON.parse(await island.getAttribute("data-live-lift-state"));
      expect(canonical).toMatchObject({count: expected, label: `Saved ${expected}`});
    }));

    if (profile) {
      const times = readings.flat();
      const stats = name => {
        const sorted = times.map(sample => sample[name]).sort((a, b) => a - b);
        const percentile = p => Number(sorted[Math.ceil(p * sorted.length) - 1].toFixed(2));
        return {p50: percentile(.5), p95: percentile(.95)};
      };
      console.log(JSON.stringify({profile: "session-isolation", browser: testInfo.project.name,
        engine: browser.version(), independentSessions: count, samples: times.length,
        visibleMs: stats("visibleMs"), confirmedMs: stats("confirmedMs")}));
    }
  } finally {
    await Promise.all(contexts.map(context => context.close()));
  }
});

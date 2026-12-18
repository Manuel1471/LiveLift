import {defineConfig} from "@playwright/test";
import {fileURLToPath} from "node:url";

const deployed = process.env.LIVE_LIFT_TEST_DEPLOY === "1";
// Keep concurrent local checkouts isolated; CI continues to use the bundled browsers.
const port = process.env.LIVE_LIFT_E2E_PORT ?? "4031";
if (!/^\d+$/.test(port) || Number(port) < 1 || Number(port) > 65535) {
  throw new Error("LIVE_LIFT_E2E_PORT must be an integer between 1 and 65535");
}
const baseURL = `http://127.0.0.1:${port}`;
const chromeChannel = process.env.LIVE_LIFT_E2E_SYSTEM_CHROME === "1" ? {channel: "chrome"} : {};
const demo = fileURLToPath(new URL("../examples/demo/", import.meta.url));

export default defineConfig({
  testDir: "./e2e",
  workers: 1,
  retries: 0,
  reporter: "list",
  use: {baseURL},
  projects: [
    {name: "chromium", use: {browserName: "chromium", ...chromeChannel}},
    {name: "firefox", use: {browserName: "firefox"}},
    {name: "webkit", use: {browserName: "webkit"}},
  ],
  webServer: {
    command: `mix assets.${deployed ? "deploy" : "build"} && mix phx.server`,
    cwd: demo,
    env: {PORT: port},
    url: baseURL,
    reuseExistingServer: false,
    timeout: 120_000,
  },
});

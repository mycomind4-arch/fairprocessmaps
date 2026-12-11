import { defineConfig } from "@playwright/test";

export default defineConfig({
  testDir: "./tests/e2e-worker",
  fullyParallel: false,
  workers: 1,
  timeout: 60_000,
  expect: { timeout: 15_000 },
  reporter: "list",
  use: {
    baseURL: "http://127.0.0.1:8790",
    trace: "retain-on-failure",
  },
  webServer: {
    command: "npx wrangler dev --port 8790 --persist-to .wrangler/state --var BOOTSTRAP_TOKEN:local-e2e-bootstrap-token",
    url: "http://127.0.0.1:8790/api/v1/health",
    reuseExistingServer: !process.env.CI,
    timeout: 120_000,
  },
});

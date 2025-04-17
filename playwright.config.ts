import { defineConfig } from "@playwright/test";

export default defineConfig({
  globalSetup: require.resolve("./tests/setup/global-setup"),
  globalTeardown: require.resolve("./tests/setup/global-teardown"),
  testDir: "./tests/e2e",
  timeout: 30000,
  use: {
    baseURL: "http://localhost:3000",
    headless: true,
    viewport: { width: 1280, height: 720 },
    trace: "on-first-retry",
  },
  webServer: {
    command: "pnpm run dev",
    port: 3000,
    timeout: 120 * 1000,
  },
  reporter: [["html", { outputFolder: "test-results" }]],
});

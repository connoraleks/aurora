import { defineConfig, devices } from "@playwright/test";

// The click-through tests (docs/click-through-tests.md): the built website in a real browser
// against a local Supabase, doing what readers do. `npm run test:e2e` runs everything.
export default defineConfig({
  testDir: "e2e",
  outputDir: "test-results",
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  // No second tries: a test that only passes sometimes is something to look into.
  retries: 0,
  workers: process.env.CI ? 2 : undefined,
  timeout: 45_000,
  expect: { timeout: 10_000 },
  reporter: process.env.CI ? [["list"], ["github"]] : "list",
  use: {
    baseURL: "http://localhost:3000",
    actionTimeout: 10_000,
    screenshot: "only-on-failure",
    timezoneId: "America/New_York",
  },
  // The two widths the website is designed at: a phone, and a laptop with a mouse.
  projects: [
    { name: "phone", use: { viewport: { width: 466, height: 678 }, hasTouch: true, isMobile: true } },
    { name: "laptop", use: { ...devices["Desktop Chrome"], viewport: { width: 1280, height: 800 } } },
  ],
  webServer: {
    command: "npx next start -p 3000",
    url: "http://localhost:3000/sign-in",
    env: { NODE_OPTIONS: `--import ${new URL("./e2e/outside-world.mjs", import.meta.url).pathname}`, METRON_API_TOKEN: "answered-by-outside-world" },
    // A server left running still serves the build it started with.
    reuseExistingServer: false,
  },
});

import { test, expect } from "@playwright/test";

test.describe("Navigation and UI Tests", () => {
  test("Home page loads correctly", async ({ page }) => {
    await page.goto("http://localhost:3000");

    await expect(page.locator("h1")).toHaveText("Welcome to Root Capital!");

    await expect(page.locator("text=Go to Test Page")).toBeVisible();
  });

  test("Verify form input (if any)", async ({ page }) => {
    await page.goto("http://localhost:3000");

    const input = page.locator("textarea");
    await input.fill("Testing input");

    await expect(input).toHaveValue("Testing input");
  });
});

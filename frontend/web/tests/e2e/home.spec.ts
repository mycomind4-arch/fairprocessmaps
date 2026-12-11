import { test, expect } from "@playwright/test";

test("landing page loads its current brand, hero, and live map worker", async ({ page }) => {
  const mapWorkerErrors: string[] = [];
  page.on("console", (message) => {
    if (message.type() === "error" && message.text().includes("Worker failed to load")) {
      mapWorkerErrors.push(message.text());
    }
  });
  page.on("pageerror", (error) => {
    if (error.message.includes("Worker failed to load")) mapWorkerErrors.push(error.message);
  });

  await page.goto("/");

  await expect(page.locator("header").getByText("FairProcess", { exact: true })).toBeVisible();
  await expect(page.getByRole("heading", { level: 1 })).toContainText("Knowledge");
  await expect(page.locator(".maplibregl-canvas")).toBeVisible();

  const worker = await page.request.get("/vendor/maplibre-gl/maplibre-gl-worker.mjs");
  expect(worker.ok()).toBeTruthy();
  expect(mapWorkerErrors).toEqual([]);
});

test("sign in button opens the login modal", async ({ page }) => {
  await page.goto("/");

  await page.getByRole("button", { name: "Sign in" }).click();

  const dialog = page.getByRole("dialog", { name: "Sign in" });
  await expect(dialog).toBeVisible();
  await expect(dialog.getByRole("heading", { name: "Welcome Back" })).toBeVisible();
});

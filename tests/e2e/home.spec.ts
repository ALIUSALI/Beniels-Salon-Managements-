import { expect, test } from "@playwright/test";

test("shows the SalonFlow workspace landing page", async ({ page }) => {
  await page.goto("/");
  await expect(page.getByRole("heading", { name: "SalonFlow" })).toBeVisible();
  await expect(page.getByRole("heading", { name: "Your salon, in one place." })).toBeVisible();
  await expect(page.getByText("Employees", { exact: true })).toBeVisible();
});

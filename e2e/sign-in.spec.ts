import { randomUUID } from "node:crypto";
import { closeWalkthrough, emailedCode, expect, signInWithPassword, test } from "./readers";

test("a new reader signs up with an emailed code, then comes back with a password", async ({ visitor: page }) => {
  const email = `new-${randomUUID()}@example.com`;
  const password = randomUUID();
  await page.goto("/");
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByRole("button", { name: "Continue", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Check your email" })).toBeVisible();
  await page.getByLabel("Code").fill(await emailedCode(email));
  await page.getByLabel("Code").press("Enter");

  await page.getByLabel("New password").fill(password);
  await page.getByRole("button", { name: "Save password" }).click();

  await page.waitForURL("**/welcome**");
  await page.getByLabel("Your name").fill("Robin Tester");
  await page.getByRole("button", { name: "Continue" }).click();
  // The walkthrough comes once, right after signing up.
  await expect(page.getByRole("heading", { level: 1, name: "What do you like to read?" })).toBeVisible();
  await closeWalkthrough(page);
  await expect(page.getByRole("heading", { level: 1, name: /Robin/ })).toBeVisible();
  await expect(page.getByRole("heading", { name: "Getting started" })).toBeVisible();

  await page.goto("/settings");
  await page.getByRole("button", { name: "Sign out" }).click();
  await expect(page).not.toHaveURL(/settings/);
  await page.goto("/home");
  await expect(page).toHaveURL(/sign-in/);

  // As on another device: the account remembers the walkthrough, not only this browser.
  await page.context().clearCookies();
  await signInWithPassword({ page, email, password });
  await expect(page.getByRole("heading", { level: 1, name: /Robin/ })).toBeVisible();
});

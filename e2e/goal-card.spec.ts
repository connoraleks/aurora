import { isGoalSeason } from "@/domain/stats";
import { addToLibrary, expect, saved, test } from "./readers";

// Home asks for a goal in December and January only, by the real clock (goalPromptYear's own
// tests cover the rest of the year).
const now = new Date();
const today = now.toISOString().slice(0, 10);
const year = now.getUTCMonth() === 11 ? now.getUTCFullYear() + 1 : now.getUTCFullYear();
test.skip(!isGoalSeason(today), "Home asks for a goal in December and January");

const title = `Set your ${year} reading goal`;

test("the goal card on Home sets the new year's goal and goes away", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await page.goto("/home");
  // Nothing in the library yet: Getting started comes first.
  await expect(page.getByRole("heading", { name: "Getting started" })).toBeVisible();
  await expect(page.getByRole("heading", { name: title })).toHaveCount(0);

  await addToLibrary(page, "The Lantern Keeper");
  await page.goto("/home");
  await expect(page.getByRole("heading", { name: title })).toBeVisible();
  // One card asks, once: not Getting started, nor This week's own form.
  await expect(page.getByRole("heading", { name: "Getting started" })).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Set goal" })).toHaveCount(1);

  await page.getByLabel(`Goal for ${year}`).fill("24");
  await page.getByRole("button", { name: "Set goal" }).click();
  await expect(page.getByRole("heading", { name: title })).toHaveCount(0);
  await expect(page.getByText(new RegExp(`24 books in ${year}`))).toBeVisible();
  await page.reload();
  await expect(page.getByRole("heading", { name: "Getting started" })).toBeVisible();
  await expect(page.getByRole("heading", { name: title })).toHaveCount(0);
});

test("the goal card on Home stays closed", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await page.goto("/home");
  await expect(page.getByRole("heading", { name: title })).toBeVisible();
  await saved(page, () => page.getByRole("button", { name: "Hide reading goal card" }).click());
  await expect(page.getByRole("heading", { name: title })).toHaveCount(0);
  // This week offers a goal again, so there is still a way to set one from Home.
  await expect(page.getByRole("button", { name: "Set goal" })).toHaveCount(1);
  await page.reload();
  await expect(page.getByRole("heading", { name: "Getting started" })).toBeVisible();
  await expect(page.getByRole("heading", { name: title })).toHaveCount(0);
});

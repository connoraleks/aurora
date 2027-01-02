import { isGoalSeason } from "@/domain/stats";
import { addToLibrary, expect, saved, test } from "./readers";

// Home asks for a goal in December and January only, by the real clock (goalPromptYear's own
// tests cover the rest of the year).
const now = new Date();
const today = now.toISOString().slice(0, 10);
const year = now.getUTCMonth() === 11 ? now.getUTCFullYear() + 1 : now.getUTCFullYear();
test.skip(!isGoalSeason(today), "Home asks for a goal in December and January");

const title = `Fill your ${year} shelf`;

test("the goal card on Home fills a shelf, sets the new year's goal and shows what's left to fill", async ({ reader }) => {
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
  await expect(page.getByRole("button", { name: "Set goal" })).toHaveCount(0);

  // Nothing finished last year: it starts at twelve and compares with nothing.
  await expect(page.getByRole("img", { name: "A shelf with 12 books" })).toBeVisible();
  await page.getByRole("button", { name: "24 2 a month" }).click();
  await page.getByRole("button", { name: "One book more" }).click();
  await page.getByRole("button", { name: "One book more" }).click();
  await page.getByRole("button", { name: "One book fewer" }).click();
  await expect(page.getByRole("img", { name: "A shelf with 25 books" })).toBeVisible();
  await page.getByRole("button", { name: "Set my goal" }).click();

  // The card stays to show the goal, and can change it.
  await expect(page.getByRole("heading", { name: `25 books in ${year}` })).toBeVisible();
  await expect(page.getByRole("img", { name: "A shelf with 25 spots to fill" })).toBeVisible();
  await page.getByRole("button", { name: "Change", exact: true }).click();
  await page.getByRole("button", { name: "One book fewer" }).click();
  await page.getByRole("button", { name: "Set my goal" }).click();
  await expect(page.getByRole("heading", { name: `24 books in ${year}` })).toBeVisible();

  await page.reload();
  await expect(page.getByRole("heading", { name: "Getting started" })).toBeVisible();
  await expect(page.getByText(new RegExp(`24 books in ${year}`))).toBeVisible();
  await expect(page.getByRole("heading", { name: new RegExp(`in ${year}|${title}`) })).toHaveCount(0);
});

test("the goal card on Home sets a goal in pages", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await page.goto("/home");
  await page.getByRole("button", { name: "Pages or hours" }).click();
  await expect(page.getByLabel(`Goal for ${year}`)).toHaveValue("5000");
  await page.getByLabel(`Goal for ${year}`).fill("6000");
  await page.getByRole("button", { name: "Set goal" }).click();
  await expect(page.getByRole("heading", { name: title })).toHaveCount(0);
  await expect(page.getByText(new RegExp(`6,000 pages in ${year}`))).toBeVisible();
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

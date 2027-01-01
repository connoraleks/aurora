import { randomUUID } from "node:crypto";
import type { Page } from "@playwright/test";
import { addToLibrary, expect, test } from "./readers";

const tiles = (page: Page) => page.locator("[data-shelf-tiles] [data-tile]");

async function selectBooks(page: Page) {
  // An achievement's card can come up while the menu is open, and closing that closes the menu too.
  await expect(async () => {
    const select = page.getByRole("menuitem", { name: /^Select books/ });
    if (!(await select.isVisible())) await page.getByRole("button", { name: /^Filter and view/ }).click({ timeout: 3000 });
    await select.click({ timeout: 3000 });
    await expect(page.getByText("Pick books")).toBeVisible({ timeout: 3000 });
  }).toPass();
}

test("pick books and a whole stack, and make the first shelf from there", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await addToLibrary(page, "The Salt Road");
  await page.goto("/shelf");
  await expect(tiles(page)).toHaveCount(2);

  await selectBooks(page);
  await tiles(page).nth(0).getByRole("link").first().click();
  await tiles(page).nth(1).getByRole("link").first().click();
  await expect(page.getByText("2 books selected")).toBeVisible();
  await page.getByRole("button", { name: "Stack", exact: true }).click();
  await expect(tiles(page)).toHaveCount(1);

  // One tap on the stack picks both of its books, and it stays on the page.
  await selectBooks(page);
  await tiles(page).nth(0).getByRole("link").first().click();
  await expect(page.getByText("2 books selected")).toBeVisible();
  await expect(tiles(page).nth(0).getByText("Picked")).toBeVisible();
  await page.getByRole("button", { name: "Stack", exact: true }).click();
  await expect(page.getByText("Those are one stack already.")).toBeVisible();

  // No shelves yet: the bar makes one, and the books go on it.
  await page.getByLabel("Add to shelf").selectOption("New shelf…");
  const naming = page.getByRole("dialog", { name: "New shelf" });
  await naming.getByLabel("Shelf name").fill("Lanterns");
  await naming.getByRole("button", { name: "Make shelf" }).click();
  await expect(page.getByText("Added 2 books to Lanterns")).toBeVisible();
  await page.getByRole("button", { name: /choose a shelf$/ }).click();
  await expect(page.getByRole("menuitemradio", { name: "Lanterns 2" })).toBeVisible();
});

test("say how several books were read, and Undo", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  const book = new URL(page.url()).pathname;
  await addToLibrary(page, "The Salt Road");
  await page.goto("/shelf");
  await selectBooks(page);
  await tiles(page).nth(0).getByRole("link").first().click();
  await tiles(page).nth(1).getByRole("link").first().click();
  await page.getByLabel("Format").selectOption("Ebook");
  await expect(page.getByText("Set 2 books to Ebook")).toBeVisible();
  const other = await page.context().newPage();
  await other.goto(`${book}/details`);
  await expect(other.getByLabel("Format")).toHaveValue("ebook");
  await page.getByRole("button", { name: "Undo" }).click();
  await expect(async () => {
    await other.reload();
    await expect(other.getByLabel("Format")).toHaveValue("", { timeout: 1000 });
  }).toPass({ timeout: 20_000 });
});

test("move several books at once, and Undo puts each back", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await addToLibrary(page, "The Salt Road");
  await page.goto("/shelf");
  const section = (name: string) => page.locator("section").filter({ has: page.getByRole("heading", { name }) }).locator("[data-tile]");
  await expect(section("Reading now")).toHaveCount(2);
  await selectBooks(page);
  await tiles(page).nth(0).getByRole("link").first().click();
  await tiles(page).nth(1).getByRole("link").first().click();
  await page.getByLabel("Move to").selectOption("Want to read");
  await expect(page.getByText("Moved 2 books to Want to read")).toBeVisible();
  await expect(section("Want to read")).toHaveCount(2);
  await page.getByRole("button", { name: "Undo" }).click();
  await expect(section("Reading now")).toHaveCount(2);
  await page.reload();
  await expect(section("Reading now")).toHaveCount(2);
});

test("make a shelf from a book's menu, with the book on it", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await page.goto("/shelf");
  const menu = page.getByRole("menu", { name: "The Lantern Keeper" });
  await expect(async () => {
    await tiles(page).first().click({ button: "right", timeout: 1000 });
    await menu.getByRole("menuitem", { name: "New shelf…" }).click({ timeout: 1000 });
  }).toPass({ timeout: 20_000 });
  const naming = page.getByRole("dialog", { name: "New shelf" });
  await naming.getByLabel("Shelf name").fill("Lanterns");
  await naming.getByRole("button", { name: "Make shelf" }).click();
  await expect(page.getByText("Made “Lanterns”.")).toBeVisible();
  await expect(naming).toHaveCount(0);
  await page.getByRole("button", { name: /choose a shelf$/ }).click();
  await expect(page.getByRole("menuitemradio", { name: "Lanterns 1" })).toBeVisible();
});

test("add the next book of a series from its empty place", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  // A series of its own, so nothing else that runs has it.
  const series = `Harbor ${randomUUID().slice(0, 8)}`;
  const seriesId = String(Math.floor(Math.random() * 1e9));
  const [first, second] = ["One", "Two"].map((n) => `${series} ${n}`);
  const headers = { apikey: process.env.SUPABASE_SECRET_KEY!, "Content-Type": "application/json", Prefer: "return=representation" };
  const made = await fetch(`${process.env.NEXT_PUBLIC_SUPABASE_URL}/rest/v1/books`, {
    method: "POST",
    headers,
    body: JSON.stringify([first, second].map((title, i) => ({ title, authors: ["Ada Whitcombe"], page_count: 200, series_name: series, series_position: i + 1, hardcover_series_id: seriesId, created_by: null }))),
  });
  expect(made.status, await made.clone().text()).toBe(201);
  const books = (await made.json()) as { id: string; title: string }[];

  await page.goto(`/books/${books.find((b) => b.title === first)!.id}`);
  await page.getByRole("button", { name: "Reading now" }).first().click();
  await page.getByRole("button", { name: "I finished it" }).click();
  await expect(page.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();
  await page.goto("/shelf?sort=series");
  await page.getByRole("button", { name: `+ Add ${second}` }).click();
  await expect(page.getByText("Added to Want to read")).toBeVisible();
  await expect(page.getByRole("button", { name: `+ Add ${second}` })).toHaveCount(0);
  await expect(page.getByRole("link", { name: new RegExp(second) }).first()).toBeVisible();
  await expect(page).toHaveURL(/\/shelf/);
});

test("a review says when it has all the moods it takes", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await page.getByRole("button", { name: "I finished it" }).click();
  await page.getByRole("button", { name: "Write a review" }).click();
  for (const mood of ["adventurous", "dark", "funny", "hopeful", "sad"]) await page.getByRole("button", { name: mood, exact: true }).click();
  await expect(page.getByText("That's 5. Take one off to pick another.")).toBeVisible();
  await expect(page.getByRole("button", { name: "tense", exact: true })).toBeDisabled();
  await page.getByRole("button", { name: "sad", exact: true }).click();
  await expect(page.getByText("That's 5.")).toHaveCount(0);
  await expect(page.getByRole("button", { name: "tense", exact: true })).toBeEnabled();
});

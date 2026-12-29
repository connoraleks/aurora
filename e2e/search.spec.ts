import { expect, test } from "./readers";
import type { Page } from "@playwright/test";

const box = (page: Page) => page.getByRole("searchbox", { name: /^Search books/ }).last();

test("one search finds every kind, and a book is added where it stands", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await page.goto("/search");
  await expect(page.getByRole("link", { name: "Import from Goodreads and more" })).toBeVisible();
  await box(page).fill("lantern keeper");
  const results = page.locator("[data-search-results]");
  const row = results.getByRole("listitem").filter({ hasText: "The Lantern Keeper" });
  await expect(row).toContainText("Book · Ada Whitcombe · 2021");
  // Its author comes along, though nobody typed the name.
  await expect(results.getByRole("link", { name: /Ada Whitcombe\s*Author/ })).toBeVisible();

  // Fewer words, and the comics that go by them are in the same list.
  // The full book search answers late: after the book was added, so it says the book is yours.
  let answer = () => {};
  const added = new Promise<void>((done) => (answer = done));
  await page.route(/\/books\/search\?q=lantern$/, async (route) => {
    await added;
    await route.continue();
  });
  await box(page).fill("lantern");
  await expect(results.getByRole("link", { name: /Lantern Watch.*Comic · Test Comics/ })).toBeVisible();

  await results.getByRole("button", { name: "Want to read The Lantern Keeper" }).click();
  await expect(row).toContainText("Added to Want to read");
  const late = page.waitForResponse(/\/books\/search\?q=lantern$/);
  answer();
  await late;
  // The row stays where it is, with what it offers.
  await results.getByRole("button", { name: /Reading it now\?/ }).click();
  await expect(row).toContainText("Reading now");
  // Once: the page that came back knows it as yours too.
  await expect(row).toHaveCount(1);

  // A page of the app is a result like any other.
  await box(page).fill("goals");
  await results.getByRole("link", { name: /^Goals/ }).click();
  await page.waitForURL("**/goals");
});

test("holding a result has the rest: read already, or onto a shelf", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await page.goto("/search?q=salt+road");
  const row = page.locator("[data-search-results]").getByRole("listitem").filter({ hasText: "The Salt Road" });
  await expect(row).toBeVisible();
  await row.getByRole("button", { name: /The Salt Road/ }).first().click({ button: "right" });
  const menu = page.getByRole("menu", { name: "The Salt Road" });
  await expect(menu.getByRole("menuitem", { name: "See the book" })).toBeVisible();
  await menu.getByRole("menuitem", { name: "Read", exact: true }).click();
  await expect(row).toContainText("Added to Read");
  await page.goto("/shelf");
  await expect(page.getByRole("main").getByRole("link", { name: /The Salt Road/ }).first()).toBeVisible();
});

test("a series has a page, and the rest of it is added at once", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await page.goto("/search?q=harbor+books");
  await page.locator("[data-search-results]").getByRole("link", { name: /The Harbor Books\s*Series · Ada Whitcombe · 3 books/ }).click();
  await page.waitForURL("**/series/**");
  await expect(page.getByRole("heading", { level: 1, name: "The Harbor Books" })).toBeVisible();
  const books = page.getByRole("list", { name: "Books in The Harbor Books" }).getByRole("listitem");
  await expect(books).toHaveCount(3);
  await expect(books.nth(1)).toContainText("2. The Low Bridge");
  await books.nth(0).getByRole("button", { name: "Want to read Tidewater" }).click();
  await expect(books.nth(0)).toContainText("Added to Want to read");
  await page.getByRole("button", { name: "Add the other 2 books" }).click();
  await expect(books.nth(2)).toContainText("2012 · Want to read");
  await expect(page.getByText("3 books · 3 in your library")).toBeVisible();
  await expect(page.getByRole("button", { name: /Add the other/ })).toHaveCount(0);
});

import type { Page } from "@playwright/test";
import { addToLibrary, expect, test } from "./readers";

/** The books of the open page, in order: "Salt" and "Lantern". */
const names = (page: Page) =>
  tilesOf(page).evaluateAll((all) => all.map((tile) => (tile.textContent!.includes("Salt Road") ? "Salt" : tile.textContent!.includes("Lantern") ? "Lantern" : "?")));
const tilesOf = (page: Page) => page.locator("[data-shelf-tiles] [data-tile]");

/** Picks up a tile and lets it go over another, `across` of the way from its left side. */
async function drag(page: Page, tile: number, onto: number, across: number) {
  const to = (await tilesOf(page).nth(onto).locator("a").first().boundingBox())!;
  await pickUp(page, tile);
  // The middle of the cover's height, where the center stacks.
  const x = to.x + to.width * across, y = to.y + to.width * 0.75;
  await page.mouse.move(x, y, { steps: 10 });
  await page.mouse.move(x + 1, y);
  await page.mouse.up();
}

async function pickUp(page: Page, tile: number) {
  const from = (await tilesOf(page).nth(tile).boundingBox())!;
  await page.mouse.move(from.x + from.width / 2, from.y + from.height / 3);
  await page.mouse.down();
  await page.mouse.move(from.x + from.width / 3, from.y + from.height / 3, { steps: 5 });
}

/** Drops a tile on the heading of another section, whichever books are in it. */
async function dropOnSection(page: Page, tile: number, name: string) {
  await pickUp(page, tile);
  const to = (await page.getByRole("heading", { name }).boundingBox())!;
  await page.mouse.move(to.x + to.width / 2, to.y + to.height / 2, { steps: 10 });
  await page.mouse.move(to.x + to.width / 2 + 1, to.y + to.height / 2);
  await page.mouse.up();
}

async function twoBooks(page: Page) {
  await addToLibrary(page, "The Lantern Keeper");
  await addToLibrary(page, "The Salt Road");
  await page.goto("/shelf");
  await booksStand(page);
}

/** Both books are where a mouse can find them. They're counted sooner, while they come in unseen behind the page that says it's loading. */
async function booksStand(page: Page) {
  await expect(tilesOf(page)).toHaveCount(2);
  await expect(tilesOf(page).nth(0)).toBeVisible();
  await expect(tilesOf(page).nth(1)).toBeVisible();
}

test("drag a book in front of another in the Library, and it stays there", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await twoBooks(page);
  const [first, second] = await names(page);
  await drag(page, 1, 0, 0.15);
  await expect.poll(() => names(page)).toEqual([second, first]);
  await page.waitForLoadState("networkidle");
  await page.reload();
  await expect.poll(() => names(page)).toEqual([second, first]);
});

test("drag a book onto another section, and Undo puts it back in its place", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await page.goto("/books/add");
  await page.getByLabel(/Search by title/).fill("The Salt Road");
  const found = page.getByRole("listitem").filter({ hasText: "The Salt Road" });
  await found.getByLabel("Shelf").selectOption("want_to_read");
  await found.getByRole("button", { name: "Add" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "The Salt Road" })).toBeVisible();
  await page.goto("/shelf");
  const wanted = page.locator("section").filter({ has: page.getByRole("heading", { name: "Want to read" }) }).locator("[data-tile]");
  await expect(wanted).toHaveCount(1);
  await booksStand(page);
  await expect.poll(() => names(page)).toEqual(["Lantern", "Salt"]);

  await dropOnSection(page, 0, "Want to read");
  await expect(page.getByText("Moved to Want to read")).toBeVisible();
  await expect(wanted).toHaveCount(2);
  await page.getByRole("button", { name: "Undo" }).click();
  await expect(wanted).toHaveCount(1);
  await page.reload();
  await expect.poll(() => names(page)).toEqual(["Lantern", "Salt"]);
  await expect(wanted).toHaveCount(1);
});

test("a book dropped under another sort goes back and says why, and one tap puts it there in My order", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await twoBooks(page);
  await expect(page.getByRole("button", { name: "Use My order" })).toHaveCount(0);
  await page.getByRole("button", { name: /^Filter and view/ }).click();
  await page.getByRole("menuitemradio", { name: "Title" }).click();
  await page.keyboard.press("Escape");
  await expect.poll(() => names(page)).toEqual(["Lantern", "Salt"]);
  // The Library itself says how it's sorted, before anything is dragged.
  await expect(page.getByText("Sorted by title", { exact: false })).toBeVisible();

  await drag(page, 1, 0, 0.15);
  const why = page.getByRole("status").filter({ hasText: "Sorted by title, so it went back." });
  await expect(why).toBeVisible();
  expect(await names(page)).toEqual(["Lantern", "Salt"]);
  await why.locator("..").getByRole("button", { name: "Use My order" }).click();
  await expect.poll(() => names(page)).toEqual(["Salt", "Lantern"]);
  await expect(page.getByText("Sorted by title", { exact: false })).toHaveCount(0);
  await page.waitForLoadState("networkidle");
  await page.reload();
  await expect.poll(() => names(page)).toEqual(["Salt", "Lantern"]);
});

test("undo a stack made by accident, and drag a book out of one", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await twoBooks(page);
  await drag(page, 1, 0, 0.5);
  await expect(page.getByText("Stacked", { exact: true })).toBeVisible();
  await expect(tilesOf(page)).toHaveCount(1);
  await page.getByRole("button", { name: "Undo" }).click();
  await expect(tilesOf(page)).toHaveCount(2);

  await drag(page, 1, 0, 0.5);
  await expect(tilesOf(page)).toHaveCount(1);
  await tilesOf(page).first().getByRole("link").first().click();
  await page.waitForURL(/stack=/);
  await booksStand(page);
  const inStack = await names(page);
  await pickUp(page, 0);
  const out = page.locator('[data-shelf-drop="out"]');
  await expect(out).toHaveText("Take out of the stack");
  const to = (await out.boundingBox())!;
  await page.mouse.move(to.x + to.width / 2, to.y + to.height / 2, { steps: 10 });
  await page.mouse.move(to.x + to.width / 2 + 1, to.y + to.height / 2);
  await page.mouse.up();
  await expect(page.getByText("Taken out of the stack")).toBeVisible();

  // A stack of two comes apart; Undo makes it again.
  await page.getByRole("button", { name: "Undo" }).click();
  await page.waitForLoadState("networkidle");
  await page.goto("/shelf");
  await expect(tilesOf(page)).toHaveCount(1);
  await tilesOf(page).first().getByRole("link").first().click();
  await page.waitForURL(/stack=/);
  await expect.poll(() => names(page)).toEqual(inStack);
});

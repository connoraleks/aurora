import type { Page } from "@playwright/test";
import { addToLibrary, expect, test } from "./readers";

/** A new stamp's card would come up over an open menu or the search, and closing it closes them. */
const noStamps = { before: (page: Page) => page.route("**/rest/v1/rpc/sync_achievements*", (route) => route.abort()) };

test("with a shelf open, add your own books and new ones to it from there", async ({ reader }) => {
  const { page } = await reader("Robin Tester", noStamps);
  await addToLibrary(page, "The Lantern Keeper");
  await page.goto("/shelf");
  await page.getByRole("button", { name: /choose a shelf$/ }).click();
  await page.getByRole("menuitem", { name: "New shelf" }).click();
  await page.getByLabel("Shelf name").fill("Winter Reading");
  await page.getByRole("button", { name: "Make shelf" }).click();
  await page.getByRole("button", { name: /choose a shelf$/ }).click();
  await page.getByRole("menuitemradio", { name: /^Winter Reading/ }).click();
  await page.waitForURL(/shelf=/);

  // An empty shelf says how to fill it, in the space where its books go.
  const main = page.getByRole("main");
  await expect(main.getByText("No books on this shelf yet. Tap Add books to fill it.")).toBeVisible();
  await main.getByRole("button", { name: "Add books" }).click();
  const box = page.getByRole("dialog", { name: "Add to Winter Reading" });
  const search = box.getByLabel("Search for books to add to Winter Reading");
  await expect(search).toBeFocused();

  // One of your own, loaded as it opens, before typing anything. A second tap takes it off again.
  await box.getByRole("button", { name: "Add The Lantern Keeper" }).click();
  const added = box.getByRole("button", { name: "Added. Take The Lantern Keeper off this shelf" });
  await expect(added).toBeVisible();
  await added.click();
  await box.getByRole("button", { name: "Add The Lantern Keeper" }).click();
  await expect(added).toBeVisible();

  // One that's new: onto the shelf, and into the library.
  await search.fill("salt road");
  await box.getByRole("button", { name: "Add The Salt Road" }).click();
  await expect(box.getByText("On Want to read too")).toBeVisible();

  // Closing it is back on the shelf, with both.
  await box.getByRole("button", { name: "Close" }).click();
  await expect(box).toBeHidden();
  await expect(page).toHaveURL(/shelf=/);
  await expect(main.getByRole("link", { name: /The Lantern Keeper/ }).first()).toBeVisible();
  await expect(main.getByRole("link", { name: /The Salt Road/ }).first()).toBeVisible();
  await page.reload();
  await expect(main.getByRole("link", { name: /The Lantern Keeper/ }).first()).toBeVisible();
  await expect(main.getByRole("link", { name: /The Salt Road/ }).first()).toBeVisible();
});

test("add a book from the Library, change your mind, and one step back is the Library", async ({ reader }) => {
  const { page } = await reader("Robin Tester", noStamps);
  await addToLibrary(page, "The Lantern Keeper");
  await page.goto("/shelf");
  await page.getByRole("link", { name: "Add a book" }).click();
  // The header has a search box too on a wide screen, until Search itself is there.
  await page.waitForURL("**/search*");
  await page.getByRole("searchbox", { name: /^Search books/ }).last().fill("salt road");
  await expect(page.getByRole("button", { name: "Want to read The Salt Road" })).toBeVisible();
  await page.goBack();
  await page.waitForURL("**/shelf");
  await expect(page.getByRole("main").getByRole("link", { name: /The Lantern Keeper/ }).first()).toBeVisible();
});

test("a book's ⋯ goes under the top bar when the page scrolls", async ({ reader }) => {
  const { page } = await reader("Robin Tester", noStamps);
  await addToLibrary(page, "The Lantern Keeper");
  await page.goto("/shelf");
  const more = page.getByRole("main").getByRole("button", { name: "More for The Lantern Keeper" }).first();
  await more.waitFor({ state: "attached" });
  // Few books here, so the page gets room to scroll; then the ⋯ goes to the middle of the bar.
  const over = await more.evaluate(async (button) => {
    document.body.style.paddingBottom = "3000px";
    const bar = document.querySelector("header")!;
    const middle = (el: Element) => el.getBoundingClientRect().top + el.getBoundingClientRect().height / 2;
    window.scrollBy({ top: middle(button) - middle(bar), behavior: "instant" });
    await new Promise(requestAnimationFrame);
    const box = button.getBoundingClientRect();
    return { apart: Math.abs(middle(button) - middle(bar)), onTop: bar.contains(document.elementFromPoint(box.left + box.width / 2, middle(button))) };
  });
  expect(over.apart).toBeLessThan(2);
  expect(over.onTop, "the bar isn't above the book's button").toBe(true);
});

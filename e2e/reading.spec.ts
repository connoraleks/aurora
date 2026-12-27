import { addToLibrary, expect, logPage, placeInBook, test } from "./readers";

test("add a book, log progress and finish it", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await expect(placeInBook(page, 0)).toBeVisible();
  await logPage(page, 96, 30);

  // The same place everywhere it shows.
  await page.goto("/home");
  const main = page.getByRole("main");
  await expect(main.getByText("The Lantern Keeper").first()).toBeVisible();
  await expect(main.getByText("30%").first()).toBeVisible();
  await page.goto("/shelf");
  await main.getByRole("link", { name: /The Lantern Keeper/ }).first().click();
  await expect(placeInBook(page, 30)).toBeVisible();

  await page.getByRole("button", { name: "I finished it" }).click();
  await expect(page.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();
  await page.reload();
  await expect(page.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();
});

test("a book's menu opens where you right-click, over the card it is in", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await logPage(page, 96, 30);
  await page.goto("/stats/history");

  const book = page.getByRole("main").getByRole("link", { name: "Cover of The Lantern Keeper" });
  const menu = page.getByRole("menu", { name: "The Lantern Keeper" });
  let x = 0;
  let y = 0;
  // Again if nothing opened: the first click can come before the page's scripts, or in the same
  // moment as the end of the scroll to the book, and scrolling closes a menu.
  await expect(async () => {
    await book.scrollIntoViewIfNeeded();
    const spot = (await book.boundingBox())!;
    x = spot.x + 20;
    y = spot.y + spot.height / 2;
    await page.mouse.click(x, y, { button: "right" });
    await expect(menu).toBeVisible({ timeout: 1000 });
  }).toPass({ timeout: 10_000 });
  await expect(menu.getByRole("menuitem", { name: "Log progress" })).toBeVisible();
  // It used to open lower down, under the next card: a frosted card held it to its own corner.
  await expect(async () => {
    const box = (await menu.boundingBox())!;
    expect(Math.abs(box.x - Math.min(x, page.viewportSize()!.width - box.width - 8))).toBeLessThan(2);
    expect(box.y).toBeLessThanOrEqual(y + 2);
    expect(box.y + box.height).toBeLessThanOrEqual(page.viewportSize()!.height);
  }).toPass({ timeout: 5000 });
  // Nothing is painted over it: a click on the row reaches it.
  await menu.getByRole("menuitem", { name: "Log progress" }).click();
  await expect(page).toHaveURL(/\/books\/.*#log$/);
});

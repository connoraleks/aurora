import { addToLibrary, expect, test } from "./readers";

test("drag a book in front of another in the Library, and it stays there", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await addToLibrary(page, "The Salt Road");
  await page.goto("/shelf");
  const tiles = page.locator("[data-shelf-tiles] [data-tile]");
  const names = () => tiles.evaluateAll((all) => all.map((tile) => (tile.textContent!.includes("Salt Road") ? "Salt" : "Lantern")));
  await expect(tiles).toHaveCount(2);
  const [first, second] = await names();

  // The second book, onto the left side of the first.
  const from = (await tiles.nth(1).boundingBox())!, to = (await tiles.nth(0).boundingBox())!;
  await page.mouse.move(from.x + from.width / 2, from.y + from.height / 3);
  await page.mouse.down();
  await page.mouse.move(from.x + from.width / 3, from.y + from.height / 3, { steps: 5 });
  await page.mouse.move(to.x + to.width * 0.15, to.y + to.height / 3, { steps: 10 });
  await page.mouse.move(to.x + to.width * 0.15 + 1, to.y + to.height / 3);
  await page.mouse.up();
  await expect.poll(names).toEqual([second, first]);
  await page.waitForLoadState("networkidle");
  await page.reload();
  await expect.poll(names).toEqual([second, first]);
});

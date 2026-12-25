import { addToLibrary, chooseBook, expect, startClub, test } from "./readers";

test("an achievement card lands on top of a menu that is open", async ({ reader }) => {
  // The card is held back until the menu is open. The two come together when a tap follows a save.
  let menuIsOpen = () => {};
  const held = new Promise<void>((resolve) => (menuIsOpen = resolve));
  const { page } = await reader("Robin Tester", {
    before: (page) =>
      page.route("**/rest/v1/rpc/sync_achievements*", async (route) => {
        await held;
        await route.continue().catch(() => {}); // Asked by a page that is gone.
      }),
  });
  // A first book earns "Beginnings".
  await addToLibrary(page, "The Lantern Keeper");
  const club = await startClub(page, "Early Birds");
  await chooseBook(page, club, "The Lantern Keeper");
  await page.goto(club);
  await page.getByRole("link", { name: "Discussion" }).click();
  await page.getByLabel("Comment").fill("The lamp was empty all along.");
  await page.getByRole("button", { name: "Post" }).click();
  await expect(page.getByRole("article")).toBeVisible();
  await page.reload();

  const menu = page.getByRole("menu");
  await expect(async () => {
    if (!(await menu.isVisible())) await page.getByRole("button", { name: "More for your comment" }).click();
    await expect(menu).toBeVisible({ timeout: 1_000 });
  }).toPass();
  const { x, y, width, height } = (await menu.boundingBox())!;
  menuIsOpen();

  // Asked of the page itself: Playwright's own waiting would press the card's button first (readers.ts).
  const onTop = () =>
    page.evaluate(([left, top]) => {
      const card = document.querySelector('[aria-labelledby="unlock-title"]');
      return card ? card.contains(document.elementFromPoint(left, top)) : "no card yet";
    }, [x + width / 2, y + height / 2]);
  await expect.poll(onTop).not.toBe("no card yet");
  expect(await onTop(), "the card covers the menu").toBe(true);
});

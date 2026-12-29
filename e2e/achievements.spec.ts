import { addToLibrary, befriend, chooseBook, expect, logPage, startClub, test, yourPage, type Reader } from "./readers";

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

/** Takes the Achievements card off a reader's page, as Customize does. */
async function hideAchievements({ email }: Reader) {
  const api = process.env.NEXT_PUBLIC_SUPABASE_URL!;
  const headers = { apikey: process.env.SUPABASE_SECRET_KEY!, "Content-Type": "application/json", Prefer: "resolution=merge-duplicates" };
  const [{ id }] = (await (await fetch(`${api}/rest/v1/profiles?username=eq.${email.split("@")[0]}&select=id`, { headers })).json()) as { id: string }[];
  const saved = await fetch(`${api}/rest/v1/profile_pages`, { method: "POST", headers, body: JSON.stringify({ user_id: id, panels_hidden: ["achievements"] }) });
  expect(saved.ok, await saved.clone().text()).toBe(true);
}

test("a friend's trophy in Activity says what it took, and the numbers on their page open", async ({ reader }) => {
  const [{ page: robin }, sageReader] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  const sage = sageReader.page;
  await befriend(robin, sage);
  // A first book earns "Beginnings"; its card is pressed away (readers.ts) once it's in.
  await addToLibrary(sage, "The Lantern Keeper");
  await logPage(sage, 96, 30);
  await hideAchievements(sageReader);

  const trophy = robin.getByRole("link", { name: "Beginnings", exact: true });
  await expect(async () => {
    await robin.goto("/friends");
    await expect(trophy).toBeVisible({ timeout: 2_000 });
  }).toPass();
  await trophy.click();
  await robin.waitForURL(/\/trophies\?trophy=beginnings$/);
  await expect(robin.getByRole("heading", { level: 1, name: "Sage's trophies" })).toBeVisible();
  const details = robin.getByRole("region", { name: "Beginnings" });
  await expect(details).toContainText("Start your first book");
  await details.getByRole("button", { name: "Close" }).click();
  await expect(details).toHaveCount(0);
  await robin.getByRole("button", { name: /^Beginnings/ }).click();
  await expect(details).toBeVisible();

  // The card is off Sage's page, and the number still leads there.
  const sagePage = await yourPage(sage);
  await robin.goto(sagePage);
  await expect(robin.getByRole("heading", { name: "Achievements" })).toHaveCount(0);
  await robin.getByRole("link", { name: /^\d+ troph(y|ies)$/ }).click();
  await robin.waitForURL(`**${sagePage}/trophies`);
  await robin.goto(sagePage);
  await robin.getByRole("link", { name: "1 reading now" }).click();
  await robin.waitForURL(`**${sagePage}/reading`);
  await expect(robin.getByRole("main").getByRole("link", { name: /The Lantern Keeper/ })).toBeVisible();
  await robin.getByRole("link", { name: "Back to Sage Tester" }).click();
  await robin.waitForURL(`**${sagePage}`);

  // Somebody who can't see Sage's library has no such pages.
  const stranger = (await reader("Quinn Tester")).page;
  for (const part of ["trophies", "reading"]) {
    await stranger.goto(`${sagePage}/${part}`);
    await expect(stranger.getByRole("heading", { name: "We can't find that page" })).toBeVisible();
  }
});

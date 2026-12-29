import { addToLibrary, chooseBook, expect, logPage, startClub, test, yourPage } from "./readers";
import type { Page } from "@playwright/test";

/** Opens each page and checks that it is the page, not one of the app's "couldn't load" ones. */
async function openEach(page: Page, paths: string[]) {
  for (const path of paths) {
    await test.step(path, async () => {
      const response = await page.goto(path);
      expect.soft(response?.status(), path).toBe(200);
      expect.soft(new URL(page.url()).pathname, "stayed on the page asked for").toBe(new URL(path, page.url()).pathname);
      await expect.soft(page.getByRole("heading", { level: 1 }).first(), path).toBeVisible();
      await expect.soft(page.getByRole("button", { name: "Try again" }), path).toHaveCount(0);
      // Nothing may be wider than the screen: the page would slide sideways under a thumb.
      expect.soft(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth), `${path} slides sideways`).toBeLessThanOrEqual(0);
    });
  }
}

test("every main page opens", async ({ reader }) => {
  test.setTimeout(120_000);
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Salt Road");
  const book = new URL(page.url()).pathname;
  const club = await startClub(page, "Early Birds");
  await chooseBook(page, club, "The Lantern Keeper");
  await page.getByRole("link", { name: "Discussion" }).click();
  await page.waitForURL("**/books/**");
  const discussion = new URL(page.url()).pathname;
  const you = await yourPage(page);
  await openEach(page, [
    "/home", "/shelf", "/shelf/discover", "/shelf/import", "/friends", "/friends/people", "/clubs", you, `${you}/trophies`, `${you}/reading`, "/stats", "/goals", "/notifications",
    "/settings", "/search?q=salt", "/whats-new", "/profile/customize", "/make-it-yours", book, `${book}/cover`, club, discussion,
    ...["books", "meetings", "meetings/new", "people", "polls", "settings", "vote", "wishlists", "library", "library/add", "goal"].map((part) => `${club}/${part}`),
  ]);
});

test("the pages one step further in open", async ({ reader }) => {
  test.setTimeout(120_000);
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Salt Road");
  const book = new URL(page.url()).pathname;
  await logPage(page, 41, 10);
  await openEach(page, [
    "/friends/lending", "/friends/league", "/messages", "/messages/new", "/stats/history", "/home/arrange", "/clubs/new", "/books/add",
    "/shelf/discover/ask", "/shelf/discover/tune", "/shelf/discover/awards", "/shelf/discover/awards/pulitzer", "/shelf/discover/awards/pulitzer?category=history&view=winners", "/profile/customize/bookcase", "/profile/customize/theme",
    "/authors/Idris%20Okonjo", "/search?q=okonjo&type=authors", "/search?q=salt&type=series", "/series/The%20Harbor%20Books?author=Ada%20Whitcombe", `${book}/details`, `${book}/share`,
  ]);
});

test("every page for people who aren't signed in opens", async ({ visitor }) => {
  await openEach(visitor, ["/", "/sign-in", "/privacy", "/terms", "/support", "/acknowledgements"]);
});

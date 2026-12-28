import type { Page } from "@playwright/test";
import { addToLibrary, chooseBook, expect, joinByLink, logPage, startClub, test } from "./readers";

async function finish(page: Page, title: string) {
  await addToLibrary(page, title);
  await page.getByRole("button", { name: "I finished it" }).click();
  await expect(page.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();
}

test("a club's page is its room: this week's book, what it has in common, and a shelf an admin decorates", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  const club = await startClub(robin, "Early Birds");

  // A new club has a place waiting for its first book.
  const room = robin.getByRole("region", { name: "Early Birds' room" });
  await expect(room.getByText("No book picked yet")).toBeVisible();
  await expect(robin.getByText("Once someone joins, the books you've both finished show up here.")).toBeVisible();
  await joinByLink(robin, club, sage);
  await chooseBook(robin, club, "The Lantern Keeper");

  await Promise.all([finish(robin, "The Salt Road"), finish(sage, "The Salt Road")]);
  await addToLibrary(sage, "The Lantern Keeper");
  await logPage(sage, 96, 30);

  await robin.goto(club);
  await expect(room.getByRole("link", { name: "The Lantern Keeper", exact: true })).toBeVisible();
  await expect(room.getByText("Sage Tester leads at 30%")).toBeVisible();
  await expect(robin.getByText("Both of you have read")).toBeVisible();
  await expect(robin.getByRole("listitem").filter({ hasText: "Robin Tester" }).getByText("Founder")).toBeVisible();

  // Robin decorates. The candle and the plant are in every room; the plant goes away.
  await room.getByRole("link", { name: "Decorate" }).click();
  await robin.getByRole("button", { name: "Oak", exact: true }).click();
  await robin.getByRole("button", { name: "Plant", exact: true }).click();
  await robin.getByRole("button", { name: "Save room" }).click();
  await expect(robin.getByText("Saved.")).toBeVisible();

  // Everyone sees it; only the owner and admins can change it.
  await sage.goto(club);
  const seen = sage.getByRole("region", { name: "Early Birds' room" });
  await expect(seen.getByRole("img", { name: "Candle" })).toBeVisible();
  await expect(seen.getByRole("img", { name: "Plant" })).toHaveCount(0);
  await expect(seen.getByRole("link", { name: "Decorate" })).toHaveCount(0);

  // The club card is a picture of all this, for any member to share.
  await seen.getByRole("button", { name: "Club card" }).click();
  await expect(sage.getByRole("img", { name: "Early Birds' club card, on a picture to share" })).toBeVisible();
  await expect(sage.getByRole("link", { name: "Invite people" })).toHaveCount(0);
});

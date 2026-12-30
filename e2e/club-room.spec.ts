import type { Page } from "@playwright/test";
import { addToLibrary, chooseBook, expect, joinByLink, logPage, startClub, test } from "./readers";

async function finish(page: Page, title: string) {
  await addToLibrary(page, title);
  await page.getByRole("button", { name: "I finished it" }).click();
  await expect(page.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();
}

test("a club's page opens on this week's book, then what it has in common, and a room and color an admin picks", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  const club = await startClub(robin, "Early Birds");

  // A new club has nothing to read yet, and a place waiting on its shelf.
  const now = robin.getByRole("region", { name: "This week's book" });
  const room = robin.getByRole("region", { name: "Early Birds' room" });
  await expect(now.getByText("No book picked yet")).toBeVisible();
  await expect(room.getByText("The first book the club finishes goes here.")).toBeVisible();
  await expect(robin.getByText("Once someone joins, the books you've both finished show up here.")).toBeVisible();
  await joinByLink(robin, club, sage);
  await chooseBook(robin, club, "The Lantern Keeper");

  await Promise.all([finish(robin, "The Salt Road"), finish(sage, "The Salt Road")]);
  await addToLibrary(sage, "The Lantern Keeper");
  await logPage(sage, 96, 30);

  await robin.goto(club);
  await expect(now.getByRole("link", { name: "The Lantern Keeper", exact: true })).toBeVisible();
  await expect(now.getByText("Sage Tester leads at 30%")).toBeVisible();
  // The shelf holds what they have in common, not the book on top of the page.
  await expect(room.getByRole("link", { name: "The Salt Road" })).toBeVisible();
  await expect(room.getByRole("link", { name: "The Lantern Keeper" })).toHaveCount(0);
  await expect(robin.getByText("Both of you have read")).toBeVisible();
  await expect(robin.getByRole("listitem").filter({ hasText: "Robin Tester" }).getByText("Founder")).toBeVisible();

  // Robin decorates. The candle and the plant are in every room; the plant goes away.
  await room.getByRole("link", { name: "Decorate" }).click();
  await robin.getByRole("button", { name: "Oak", exact: true }).click();
  await robin.getByRole("button", { name: "Plant", exact: true }).click();
  await robin.getByRole("button", { name: "Save room" }).click();
  await expect(robin.getByText("Saved.")).toBeVisible();

  // And picks a color for the page, with no emblem to take one from.
  await robin.getByRole("group", { name: "Club color" }).getByRole("button", { name: "Navy", exact: true }).click();
  await robin.getByRole("button", { name: "Save look" }).click();
  await expect(robin.getByText("Saved.")).toHaveCount(2);

  // Everyone sees it; only the owner and admins can change it.
  await sage.goto(club);
  const seen = sage.getByRole("region", { name: "Early Birds' room" });
  await expect(seen.getByRole("img", { name: "Candle" })).toBeVisible();
  await expect(seen.getByRole("img", { name: "Plant" })).toHaveCount(0);
  await expect(seen.getByRole("link", { name: "Decorate" })).toHaveCount(0);
  await expect(sage.locator("[data-theme-root].page-themed")).toHaveAttribute("style", /#1f3a68/);

  // The club card is a picture of all this, for any member to share.
  await seen.getByRole("button", { name: "Club card" }).click();
  await expect(sage.getByRole("img", { name: "Early Birds' club card, on a picture to share" })).toBeVisible();
  await expect(sage.getByRole("link", { name: "Invite people" })).toHaveCount(0);
});

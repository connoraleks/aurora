import type { Page } from "@playwright/test";
import { addToLibrary, chooseBook, expect, joinByLink, logPage, startClub, test } from "./readers";

async function finish(page: Page, title: string) {
  await addToLibrary(page, title);
  await page.getByRole("button", { name: "I finished it" }).click();
  await expect(page.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();
}

/** Opens one of the club page's tabs. */
const tab = (page: Page, name: "Reading" | "Shelf" | "Members") => page.getByRole("tab", { name: new RegExp(`^${name}`) }).click();

test("a club's page opens on this week's book, a shelf of what the club read together, and a room and color an admin picks", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  const club = await startClub(robin, "Early Birds");

  // A new club has nothing to read yet, and a place waiting on its shelf.
  const now = robin.getByRole("region", { name: "This week's book" });
  const room = robin.getByRole("region", { name: "Early Birds' room" });
  await expect(now.getByText("No book picked yet")).toBeVisible();
  await expect(room).toHaveCount(0);
  await tab(robin, "Shelf");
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
  await tab(robin, "Members");
  await expect(robin.getByRole("listitem").filter({ hasText: "Robin Tester" }).getByText("Founder")).toBeVisible();
  // Arrow keys move between the tabs too. An achievement's window can come up in between and take the focus: then once more.
  await expect(async () => {
    await tab(robin, "Members");
    await robin.getByRole("tab", { name: "Members" }).press("ArrowLeft");
    await expect(robin.getByRole("tab", { name: "Shelf" })).toBeFocused({ timeout: 2_000 });
  }).toPass({ timeout: 20_000 });
  // The shelf is for what the club read together: not what two members happen to have read, nor the book on top of the page.
  await expect(room.getByRole("link", { name: "The Salt Road" })).toHaveCount(0);
  await expect(room.getByRole("link", { name: "The Lantern Keeper" })).toHaveCount(0);
  await expect(robin.getByText("Both of you have read")).toBeVisible();

  // They read it as a club before Book Worms, in March of some year: Robin puts it on the shelf.
  await room.getByRole("link", { name: "Add past books" }).click();
  const idea = robin.getByRole("listitem").filter({ hasText: "Two of you have read it" });
  await expect(idea).toContainText("The Salt Road");
  await idea.getByRole("button", { name: /^Pick/ }).click();
  // Leaving now would lose it, so it's asked about; staying keeps it.
  const asked = robin.waitForEvent("dialog").then(async (dialog) => {
    const question = dialog.message();
    await dialog.dismiss();
    return question;
  });
  await robin.getByRole("navigation", { name: "Main" }).getByRole("link", { name: "Home" }).filter({ visible: true }).click();
  expect(await asked).toBe("Leave without adding this book?");
  await robin.getByRole("combobox", { name: "Year, The Salt Road" }).selectOption("2024");
  await robin.getByRole("combobox", { name: "Month, The Salt Road" }).selectOption("March");
  await robin.getByRole("button", { name: "Add 1 book" }).click();
  await robin.waitForURL(`**${club}/books#finished`);
  await expect(robin.getByText("Mar 2024")).toBeVisible();
  // And it's the one they love most.
  await robin.getByRole("button", { name: "Change The Salt Road" }).click();
  await robin.getByRole("checkbox", { name: /^Club favorite/ }).check();
  await robin.getByRole("button", { name: "Save", exact: true }).click();
  await expect(robin.getByText("Club favorite · Mar 2024")).toBeVisible();
  await robin.goto(club);
  await tab(robin, "Shelf");
  await expect(room.getByRole("link", { name: "The Salt Road" }).first()).toBeVisible();
  await expect(room.getByText("Mar 2024")).toBeVisible();
  await expect(robin.getByText("since March")).toBeVisible();
  // Back from a page opened here, it's still the same tab.
  await room.getByRole("link", { name: "1 book" }).click();
  await robin.waitForURL(`**${club}/books#finished`);
  await robin.goBack();
  await expect(room).toBeVisible();

  // Robin decorates. The candle and the plant are in every room; the plant goes away.
  await room.getByRole("link", { name: "Decorate" }).click();
  await robin.getByRole("button", { name: "Oak", exact: true }).click();
  await robin.getByRole("button", { name: "Plant", exact: true }).click();
  await robin.getByRole("button", { name: "Save room" }).click();
  await expect(robin.getByText("Saved.")).toBeVisible();

  // And picks a color for the page, with no emblem to take one from.
  const color = robin.getByRole("group", { name: "Club color" });
  // Half a code isn't a color: it says so, and nothing looks picked.
  const code = color.getByRole("textbox", { name: "Any color, as a hex code" });
  await expect(code).toHaveValue("");
  await code.fill("#7a1");
  await code.press("Tab");
  await expect(color.getByRole("alert")).toContainText("isn't a whole color code");
  await expect(code).toHaveValue("");
  await color.getByRole("button", { name: "Navy", exact: true }).click();
  await expect(color.getByRole("alert")).toHaveCount(0);
  await expect(code).toHaveValue("#1f3a68");
  await robin.getByRole("button", { name: "Save look" }).click();
  await expect(robin.getByText("Saved.")).toHaveCount(2);

  // Everyone sees it; only the owner and admins can change it.
  await sage.goto(`${club}?tab=shelf`);
  const seen = sage.getByRole("region", { name: "Early Birds' room" });
  await expect(seen.getByRole("img", { name: "Candle" })).toBeVisible();
  await expect(seen.getByRole("img", { name: "Plant" })).toHaveCount(0);
  await expect(seen.getByRole("link", { name: "Decorate" })).toHaveCount(0);
  await expect(seen.getByRole("link", { name: "The Salt Road" }).first()).toBeVisible();
  await expect(seen.getByTitle("Club favorite")).toBeVisible();
  await expect(seen.getByRole("link", { name: "Add past books" })).toHaveCount(0);
  await expect(sage.locator("[data-theme-root].page-themed")).toHaveAttribute("style", /#1f3a68/);

  // The club card is a picture of all this, for any member to share.
  await seen.getByRole("button", { name: "Club card" }).click();
  await expect(sage.getByRole("img", { name: "Early Birds' club card, on a picture to share" })).toBeVisible();
  await expect(sage.getByRole("link", { name: "Invite people" })).toHaveCount(0);
});

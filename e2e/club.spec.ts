import type { Page } from "@playwright/test";
import { addToLibrary, befriend, chooseBook, expect, joinByLink, logPage, pickBook, startClub, test } from "./readers";

/** The club page's Vote tile asks, with a badge, only the ones who haven't answered. */
async function voteTile(page: Page, club: string, status: string, yourTurn: boolean) {
  await page.goto(club);
  const tile = page.getByRole("navigation", { name: "More in this club" }).getByRole("link", { name: /^Vote/ });
  await expect(tile).toContainText(status);
  await expect(tile.getByText("Your turn")).toHaveCount(yourTurn ? 1 : 0);
}

/** With two books nominated: opening voting asks first. */
async function openVoting(admin: Page) {
  await admin.getByRole("button", { name: "Open voting" }).click();
  await admin.getByRole("alertdialog", { name: "Open voting on these 2 books?" }).getByRole("button", { name: "Open voting" }).click();
  await expect(admin.getByRole("button", { name: "Cast my vote" })).toBeVisible();
}

test("a club comment stays hidden until you reach its place", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  const club = await startClub(robin, "Early Birds");
  await chooseBook(robin, club, "The Lantern Keeper");
  await joinByLink(robin, club, sage);

  await robin.goto(club);
  await robin.getByRole("link", { name: "Discussion" }).click();
  const comment = "The lamp was empty all along.";
  await robin.getByLabel("Comment").fill(comment);
  await robin.getByRole("combobox", { name: "About" }).selectOption({ label: "A page or pages" });
  await robin.getByLabel("First page").fill("192");
  // Tabbed into and typed over, as people do.
  await robin.getByLabel("First page").press("Tab");
  await robin.keyboard.type("192");
  await expect(robin.getByLabel("Last page")).toHaveValue("192");
  await robin.getByRole("button", { name: "Post" }).click();
  await expect(robin.getByRole("article").getByText(comment)).toBeVisible();

  // Sage hasn't started: told there is one, never shown it, not even in the page's source.
  const discussion = robin.url();
  const answer = await sage.goto(discussion);
  await expect(sage.getByText(/1 comment further ahead, the next at 60%/)).toBeVisible();
  await expect(sage.getByText(comment)).toHaveCount(0);
  expect(await answer!.text()).not.toContain(comment);

  await addToLibrary(sage, "The Lantern Keeper");
  const mine = sage.url();
  // Showing the spoilers has its way back in the same place.
  await sage.goto(discussion);
  await sage.getByRole("button", { name: "Show everything" }).click();
  await expect(sage.getByRole("article").getByText(comment)).toBeVisible();
  await sage.getByRole("button", { name: "Hide spoilers again" }).click();
  await expect(sage.getByText(/1 comment further ahead/)).toBeVisible();
  await expect(sage.getByText(comment)).toHaveCount(0);

  await sage.goto(mine);
  await logPage(sage, 192, 60);
  await sage.goto(discussion);
  await expect(sage.getByRole("article").getByText(comment)).toBeVisible();

  // The comment sits under the page it is about, and Sage leaves an emoji there.
  await expect(sage.getByRole("heading", { name: "Page 192" })).toBeVisible();
  const funny = sage.getByRole("button", { name: "Funny", exact: true });
  // An achievement card can come up over the panel, and closing the card closes the panel: tapped again.
  await expect(async () => {
    if (!(await funny.isVisible())) await sage.getByRole("button", { name: "Add a reaction" }).click({ timeout: 2_000 });
    await funny.click({ timeout: 2_000 });
  }).toPass({ timeout: 20_000 });
  await expect(sage.getByRole("button", { name: "Funny 1" })).toHaveAttribute("aria-pressed", "true");
  // Robin wrote about a page further on than they've read, so the emoji there waits for them too.
  await robin.goto(discussion);
  await expect(robin.getByRole("article").getByText(comment)).toBeVisible();
  await expect(robin.getByRole("button", { name: "Funny 1" })).toHaveCount(0);
  await addToLibrary(robin, "The Lantern Keeper");
  await logPage(robin, 192, 60);
  await robin.goto(discussion);
  await expect(robin.getByRole("button", { name: "Funny 1" })).toHaveAttribute("aria-pressed", "false");
});

test("a club nominates, votes and gets its next book", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  const club = await startClub(robin, "Early Birds");
  await joinByLink(robin, club, sage);

  // Sage brings a wishlist with a book on it.
  await sage.goto("/books/add");
  await sage.getByLabel(/Search by title/).fill("The Salt Road");
  const found = sage.getByRole("listitem").filter({ hasText: "The Salt Road" });
  await found.getByLabel("Shelf").selectOption("want_to_read");
  await found.getByRole("button", { name: "Add" }).click();
  await expect(sage.getByRole("heading", { level: 1, name: "The Salt Road" })).toBeVisible();
  await sage.goto(`${club}/wishlists`);
  await sage.getByRole("button", { name: "Bring my wishlist" }).click();
  await expect(sage.getByRole("button", { name: "Switch list" })).toBeVisible();

  await robin.goto(`${club}/vote`);
  await robin.getByLabel("Round name").fill("Spring pick");
  await robin.getByRole("button", { name: "Open nominations" }).click();
  // Leaving before the page answers can cancel the save.
  await expect(robin.getByRole("link", { name: "Nominate a book" })).toBeVisible();
  await robin.getByRole("link", { name: "Nominate a book" }).click();
  await pickBook(robin, "The Lantern Keeper", "Nominate");
  await robin.waitForURL(`**${club}/vote**`);
  await expect(robin.getByRole("link", { name: "The Lantern Keeper", exact: true })).toBeVisible();
  await voteTile(robin, club, "Nominations open", false);
  await voteTile(sage, club, "Nominations open", true);
  // The search has the club's wishlists to choose from until you type.
  await sage.goto(`${club}/vote`);
  await sage.getByRole("link", { name: "Nominate a book" }).click();
  await expect(sage.getByRole("heading", { level: 1, name: "Nominate a book" })).toBeVisible();
  const wished = sage.getByRole("button", { name: "Nominate The Salt Road" });
  await expect(wished).toBeVisible();
  await sage.getByLabel(/Search by title/).fill("The Lantern Keeper");
  await expect(wished).toHaveCount(0);
  await sage.getByLabel(/Search by title/).fill("");
  await wished.click();
  await sage.waitForURL(`**${club}/vote**`);
  await expect(sage.getByRole("listitem").filter({ hasText: "The Salt Road" })).toContainText("Nominated by Sage Tester");
  // Taking out someone else's book asks first, and says whose it is.
  await robin.goto(`${club}/vote`);
  await robin.getByRole("button", { name: "Remove The Salt Road" }).click();
  await expect(robin.getByRole("alertdialog", { name: "Remove The Salt Road?" })).toContainText("Sage Tester nominated it.");
  await robin.getByRole("button", { name: "Cancel", exact: true }).click();
  await expect(robin.getByText("Everyone has nominated.")).toBeVisible();

  // Opening voting asks first, and can be undone: the books stay.
  await openVoting(robin);
  await sage.goto(`${club}/vote`);
  await expect(sage.getByRole("button", { name: "Cast my vote" })).toBeVisible();
  await robin.getByRole("button", { name: "Back to nominations" }).click();
  await robin.getByRole("button", { name: "Go back" }).click();
  await expect(robin.getByRole("button", { name: "Open voting" })).toBeVisible();
  await expect(robin.getByRole("link", { name: "The Salt Road", exact: true })).toBeVisible();
  // Taken out and put back in while Sage has the ballot open: it's a new entry on the list.
  await robin.getByRole("button", { name: "Withdraw" }).click();
  await expect(robin.getByRole("link", { name: "The Lantern Keeper", exact: true })).toHaveCount(0);
  await robin.getByRole("link", { name: "Nominate a book" }).click();
  await pickBook(robin, "The Lantern Keeper", "Nominate");
  await robin.waitForURL(`**${club}/vote**`);
  await openVoting(robin);
  await sage.getByRole("button", { name: "Cast my vote" }).click();
  await expect(sage.getByText("The books changed. Check the list, then vote again.")).toBeVisible();
  await expect(sage.getByRole("button", { name: "+ The Lantern Keeper" })).toBeVisible();

  // Two books and no votes: nothing to pick a winner from.
  const closeVoting = async () => {
    await robin.getByRole("button", { name: "Close voting" }).click();
    await robin.getByRole("alertdialog", { name: "Close voting and pick the winner?" }).getByRole("button", { name: "Close voting" }).click();
  };
  await closeVoting();
  await expect(robin.getByText("Nobody has voted yet, so there's no winner to pick.")).toBeVisible();

  // An order that isn't sent yet is still there after leaving the page, and says so.
  await robin.goto(`${club}/vote`);
  const places = () => robin.getByRole("list", { name: "Your ranking" }).getByRole("listitem");
  const last = (await places().last().getByRole("link").innerText()).split("\n")[0];
  await robin.getByRole("button", { name: `Move ${last} up` }).click();
  await expect(places().first()).toContainText(last);
  await expect(robin.getByText("Not sent yet.")).toBeVisible();
  await robin.goto(club);
  await robin.goto(`${club}/vote`);
  await expect(places().first()).toContainText(last);
  await expect(robin.getByText("Not sent yet.")).toBeVisible();

  // Both put The Salt Road first, by leaving the other one out.
  for (const [page, count] of [[robin, "1 of 2 has voted."], [sage, "Everyone has voted."]] as const) {
    await voteTile(page, club, "Voting is open", true);
    await page.goto(`${club}/vote`);
    await page.getByRole("button", { name: "Don't rank The Lantern Keeper" }).click();
    await page.getByRole("button", { name: "Cast my vote" }).click();
    await expect(page.getByText("Vote saved.")).toBeVisible();
    await expect(page.getByText(count)).toBeVisible();
  }
  await voteTile(sage, club, "Voting is open", false);
  await robin.goto(`${club}/vote`);
  await closeVoting();
  await expect(robin.getByRole("heading", { name: "The Salt Road won" })).toBeVisible();
  await expect(robin.getByText("2 people voted. The club is reading it now.")).toBeVisible();
  await expect(robin.getByRole("listitem").filter({ hasText: "The Salt Road" }).getByText("Winner")).toBeVisible();
  // The winner is what the club reads next.
  await robin.goto(`${club}/books`);
  await expect(robin.getByRole("main").getByRole("link", { name: /The Salt Road/ }).first()).toBeVisible();

  // Starting the one after it ends this one for the club, so it asks and names it.
  await robin.goto(`/books/add?club=${club.split("/").pop()}&as=upcoming`);
  await pickBook(robin, "The Lantern Keeper", "Choose for club");
  await robin.waitForURL(`**${club}`);
  await robin.goto(`${club}/books`);
  await robin.getByRole("button", { name: "Start The Lantern Keeper" }).click();
  const asks = robin.getByRole("alertdialog", { name: "Start The Lantern Keeper now?" });
  await expect(asks).toContainText("The Salt Road ends for everyone");
  await asks.getByRole("button", { name: "Start", exact: true }).click();
  await expect(robin.getByRole("button", { name: "Mark finished" })).toBeVisible();
  await expect(robin.getByRole("heading", { name: "Finished", exact: true })).toBeVisible();
});

test("a club shares its vote, and somebody new sees the books, joins and lands on the ballot", async ({ reader, visitor }) => {
  const [{ page: robin }, { page: sage }, { page: lee }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester"), reader("Lee Tester")]);
  const club = await startClub(robin, "Early Birds");
  await joinByLink(robin, club, sage);
  await robin.goto(`${club}/vote`);
  await robin.getByLabel("Round name").fill("Spring pick");
  await robin.getByRole("button", { name: "Open nominations" }).click();
  await expect(robin.getByRole("link", { name: "Nominate a book" })).toBeVisible();
  // Nothing to show yet, so nothing to share.
  await expect(robin.getByRole("button", { name: "Share", exact: true })).toHaveCount(0);
  for (const [page, title] of [[robin, "The Lantern Keeper"], [sage, "The Salt Road"]] as const) {
    await page.goto(`${club}/vote`);
    await page.getByRole("link", { name: "Nominate a book" }).click();
    await pickBook(page, title, "Nominate");
    await page.waitForURL(`**${club}/vote**`);
    await expect(page.getByRole("link", { name: title, exact: true })).toBeVisible();
  }

  // Only the owner and admins, until Club settings says every member may.
  await sage.goto(`${club}/vote`);
  await expect(sage.getByRole("heading", { name: "Spring pick" })).toBeVisible();
  await expect(sage.getByRole("button", { name: "Share", exact: true })).toHaveCount(0);
  await robin.goto(`${club}/settings`);
  await robin.getByRole("switch", { name: "Let every member share" }).click();
  await expect(robin.getByText("Every member can share now.")).toBeVisible();

  const share = async (page: Page) => {
    await page.goto(`${club}/vote`);
    await page.getByRole("button", { name: "Share", exact: true }).first().click();
    await expect(page.getByRole("img", { name: "The books Early Birds is choosing from, on a picture to share" })).toBeVisible();
  };
  await share(sage);
  await share(robin);
  // Both links are with the club's others.
  await robin.goto(`${club}/people`);
  await expect(robin.locator("code")).toHaveCount(3);
  const code = await robin.locator("code").first().innerText();

  await visitor.goto(`/join/${code}`);
  await expect(visitor.getByRole("heading", { level: 1, name: "Help choose our next book" })).toBeVisible();
  await expect(visitor.getByRole("list", { name: "Books" }).getByRole("listitem")).toHaveCount(2);
  await expect(visitor.getByRole("listitem").filter({ hasText: "The Salt Road" })).toBeVisible();
  await expect(visitor.getByText(/Tester/)).toHaveCount(0);
  // The preview's address is the real site's; ask this one for it.
  const preview = new URL((await visitor.locator('meta[property="og:image"]').getAttribute("content"))!);
  const picture = await visitor.request.get(preview.pathname + preview.search);
  expect(picture.headers()["content-type"]).toBe("image/png");
  // Joining while signed out goes by way of signing in.
  await visitor.getByRole("button", { name: "Join and suggest a book" }).click();
  await visitor.waitForURL("**/sign-in?next=**");

  await robin.goto(`${club}/vote`);
  await openVoting(robin);
  await lee.goto(`/join/${code}`);
  await expect(lee.getByRole("heading", { level: 1, name: "Vote on our next book" })).toBeVisible();
  await lee.getByRole("button", { name: "Join and vote" }).click();
  await lee.waitForURL(`**${club}/vote`);
  await expect(lee.getByRole("button", { name: "Cast my vote" })).toBeVisible();
  // Already in: the same link opens the vote.
  await lee.goto(`/join/${code}`);
  await expect(lee.getByRole("link", { name: "Go to the vote" })).toBeVisible();
});

test("a club that never meets sets a day to finish the book by", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  const club = await startClub(robin, "Early Birds");
  await chooseBook(robin, club, "The Lantern Keeper");
  await joinByLink(robin, club, sage);

  // Nothing to set, and nothing about a date, for someone who doesn't run the club.
  await sage.goto(club);
  await expect(sage.getByRole("link", { name: "Discussion" })).toBeVisible();
  await expect(sage.getByText(/Finish by|Set a date/)).toHaveCount(0);

  await robin.goto(club);
  await robin.getByRole("button", { name: "Set a date to finish The Lantern Keeper by" }).click();
  const soon = new Date(Date.now() + 10 * 86_400_000);
  await robin.getByLabel("Finish by").fill(soon.toISOString().slice(0, 10));
  await robin.getByRole("button", { name: "Save" }).click();
  const day = soon.toLocaleDateString("en-US", { month: "long", day: "numeric", timeZone: "UTC" });
  const short = soon.toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone: "UTC" });
  await expect(robin.getByRole("button", { name: new RegExp(`Finish The Lantern Keeper by ${short} · \\d+ days left`) })).toBeVisible();

  await sage.goto(club);
  await expect(sage.getByText(new RegExp(`by ${short} · \\d+ days left`))).toBeVisible();
  await expect(sage.getByRole("button", { name: /Finish The Lantern Keeper/ })).toHaveCount(0);
  await expect(sage.getByText("Next meeting")).toHaveCount(0);
  await addToLibrary(sage, "The Lantern Keeper");
  await sage.goto("/goals");
  await expect(sage.getByText(`For Early Birds, ${day}`)).toBeVisible();

  // The Books page says when the club started the book, and the date can go again.
  await robin.goto(`${club}/books`);
  await expect(robin.getByText("Started today")).toBeVisible();
  await robin.getByRole("button", { name: "Change the finish date for The Lantern Keeper" }).click();
  await robin.getByRole("button", { name: "Remove the date" }).click();
  await expect(robin.getByText("No date set")).toBeVisible();
});

async function schedule(page: Page, club: string) {
  await page.goto(`${club}/meetings/new`);
  await page.getByLabel("Title").fill("Part one");
  await page.getByLabel("Starts").fill(`${new Date().getFullYear() + 1}-03-12T19:30`);
  await page.getByRole("button", { name: "Schedule meeting" }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Part one" })).toBeVisible();
}

test("a club schedules a meeting and members answer", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  const club = await startClub(robin, "Early Birds");
  await chooseBook(robin, club, "The Lantern Keeper");
  await joinByLink(robin, club, sage);

  await schedule(robin, club);
  await expect(robin.getByText(/7:30 PM/).first()).toBeVisible();

  await sage.goto(new URL(robin.url()).pathname);
  const going = sage.getByRole("group", { name: "RSVP" }).getByRole("button", { name: "Going", exact: true });
  await going.click();
  await expect(going).toHaveAttribute("aria-pressed", "true");
  await robin.goto(club);
  await expect(robin.getByRole("link", { name: /Part one/ }).first()).toBeVisible();
});

test("a club without a book yet schedules a meeting", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await schedule(page, await startClub(page, "Early Birds"));
});

test("the club chat says when a meeting is now, and that it was canceled", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  const club = await startClub(page, "Early Birds");
  await schedule(page, club);
  const meeting = new URL(page.url()).pathname;

  await page.goto("/messages");
  await page.getByRole("main").getByRole("link", { name: /Early Birds/ }).first().click();
  await page.waitForURL("**/messages/*");
  const chat = page.url();
  const line = page.getByRole("link", { name: /scheduled Part one/ });
  await expect(line).toContainText("Mar 12, 7:30 PM");

  await page.goto(`${meeting}/edit`);
  await page.getByLabel("Starts").fill(`${new Date().getFullYear() + 1}-03-19T18:00`);
  await page.getByRole("button", { name: "Save changes" }).click();
  await page.waitForURL(`**${meeting}`);
  await page.goto(chat);
  await expect(line).toContainText("Mar 19, 6:00 PM");

  await page.goto(`${meeting}/edit`);
  await page.getByRole("button", { name: "Cancel this meeting" }).click();
  await page.waitForURL(`**${club}/meetings`);
  await page.goto(chat);
  await expect(line).toContainText("scheduled Part one, now canceled");
  await expect(line).toHaveAttribute("href", `${club}/meetings`);
});

test("an invite declined by mistake can be taken back, then accepted", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await befriend(robin, sage);
  const club = await startClub(robin, "Early Birds");
  await robin.goto(`${club}/people`);
  await robin.getByRole("listitem").filter({ hasText: "Sage Tester" }).getByRole("button", { name: "Invite", exact: true }).click();
  await expect(robin.getByRole("heading", { name: "Waiting for an answer" })).toBeVisible();

  await sage.goto("/clubs");
  await sage.getByRole("button", { name: "Decline" }).click();
  await expect(sage.getByText("Declined. Early Birds can invite you again in a week.")).toBeVisible();
  await expect(sage.getByRole("button", { name: "Decline" })).toHaveCount(0);
  await sage.getByRole("button", { name: "Undo" }).click();
  await sage.getByRole("button", { name: "Join", exact: true }).first().click();
  await expect(sage).toHaveURL(new RegExp(`${club}$`));
});

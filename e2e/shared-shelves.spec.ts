import type { Page } from "@playwright/test";
import { addToLibrary, befriend, expect, saved, test } from "./readers";

/** A new stamp's card would come up over an open menu or the search, and closing it closes them. */
const noStamps = { before: (page: Page) => page.route("**/rest/v1/rpc/sync_achievements*", (route) => route.abort()) };

/**
 * Opens a menu that floats over the page and picks from it. Scrolling closes such a menu, and
 * the click that opens it can come in the same moment as the end of the scroll to its button,
 * so it starts again when the menu is gone.
 */
async function pick(page: Page, button: string | RegExp, role: "menuitem" | "menuitemradio", item: string | RegExp) {
  const row = page.getByRole(role, { name: item });
  await expect(async () => {
    if (!(await row.isVisible())) await page.getByRole("button", { name: button }).click({ timeout: 3000 });
    await row.click({ timeout: 1500 });
  }).toPass({ timeout: 20_000 });
}

/** Drags a book by its handle onto the row at `onto` (0 is first): with the mouse, or a finger. */
async function drag(page: Page, title: string, onto: number, finger: boolean) {
  const handle = page.getByRole("button", { name: `Move ${title}` });
  await handle.scrollIntoViewIfNeeded();
  const places = async () => [await handle.boundingBox(), await page.locator("#books").getByRole("listitem").nth(onto).boundingBox()];
  // The books may still be sliding from the last change, and another one's handle would be under the mouse.
  let still = await places();
  await expect(async () => {
    const before = still;
    await page.waitForTimeout(300);
    still = await places();
    expect(still).toEqual(before);
  }).toPass({ timeout: 10_000 });
  const [from, to] = still.map((box) => box!);
  const x = from.x + from.width / 2;
  const down = from.y + from.height / 2;
  const up = to.y < from.y ? to.y : to.y + to.height;
  const between = [1, 2, 3, 4, 5, 6].map((n) => down + ((up - down) * n) / 6);
  if (!finger) {
    await page.mouse.move(x, down);
    await page.mouse.down();
    for (const y of between) await page.mouse.move(x, y);
    return page.mouse.up();
  }
  const touch = await page.context().newCDPSession(page);
  const send = (type: "touchStart" | "touchMove" | "touchEnd", y?: number) =>
    touch.send("Input.dispatchTouchEvent", { type, touchPoints: y === undefined ? [] : [{ x, y }] });
  await send("touchStart", down);
  for (const y of between) await send("touchMove", y);
  await send("touchEnd");
}

test("share a shelf: a friend cheers it, answers, adds its books and suggests one; a visitor opens its link", async ({ reader, visitor }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester", noStamps), reader("Sage Tester", noStamps)]);
  await befriend(robin, sage);

  // Sage makes a shelf of two books and opens its own page from the Library.
  await addToLibrary(sage, "The Lantern Keeper");
  await addToLibrary(sage, "The Salt Road");
  await sage.goto("/shelf");
  await sage.getByRole("button", { name: /choose a shelf$/ }).click();
  await sage.getByRole("menuitem", { name: "New shelf" }).click();
  await sage.getByLabel("Shelf name").fill("Lighthouse reads");
  await sage.getByRole("button", { name: "Make shelf" }).click();
  await sage.getByRole("button", { name: /choose a shelf$/ }).click();
  await sage.getByRole("menuitemradio", { name: /^Lighthouse reads/ }).click();
  await sage.waitForURL(/shelf=/);
  await sage.getByRole("main").getByRole("button", { name: "Add books" }).click();
  const box = sage.getByRole("dialog", { name: "Add to Lighthouse reads" });
  await box.getByRole("button", { name: "Add The Lantern Keeper" }).click();
  await box.getByRole("button", { name: "Add The Salt Road" }).click();
  await expect(box.getByRole("button", { name: "Added. Take The Salt Road off this shelf" })).toBeVisible();
  await box.getByRole("button", { name: "Close" }).click();
  await sage.getByRole("button", { name: /choose a shelf$/ }).click();
  await sage.getByRole("menuitem", { name: "Share this shelf" }).click();
  await sage.waitForURL("**/shelves/*");
  const shelf = new URL(sage.url()).pathname;
  await expect(sage.getByRole("heading", { level: 1, name: "Lighthouse reads" })).toBeVisible();

  // Numbers, a note on the first book, and out to friends.
  const books = sage.locator("#books");
  await saved(sage, () => sage.getByRole("switch", { name: /Number the books/ }).click());
  await expect(sage.getByRole("switch", { name: /Number the books/ })).toHaveAttribute("aria-checked", "true");
  await books.getByRole("button", { name: "Add a note" }).first().click();
  await books.getByRole("textbox", { name: /^Note on / }).fill("Read it by a window.");
  await books.getByRole("button", { name: "Save" }).click();
  await expect(books.getByText("Read it by a window.")).toBeVisible();
  await sage.getByRole("button", { name: "Share with friends" }).click();
  await sage.getByRole("alertdialog", { name: "Share this shelf with friends?" }).getByRole("button", { name: "Share" }).click();
  await expect(sage.getByRole("button", { name: "Shared with friends" })).toBeVisible();

  // It shows once in Robin's Activity, where it can be cheered, and opens the shelf's page.
  await robin.goto("/friends");
  const row = robin.getByRole("listitem").filter({ hasText: /Sage Tester\s+shared a shelf/ });
  await expect(row).toHaveCount(1);
  await row.getByRole("button", { name: "Applause" }).click();
  await expect(row.getByRole("button", { name: "Applause, 1" })).toHaveAttribute("aria-pressed", "true");
  await row.getByRole("link", { name: /Lighthouse reads/ }).click();
  await robin.waitForURL(`**${shelf}`);
  await expect(robin.getByText("You've read 0 of 2")).toBeVisible();
  await expect(robin.getByText("Read it by a window.")).toBeVisible();

  // The books Robin doesn't have go onto Want to read, and each says so.
  await robin.getByRole("button", { name: "Add 2 to Want to read" }).click();
  await expect(robin.getByText("Added 2 books to Want to read.")).toBeVisible();
  await expect(robin.locator("#books").getByText("On your list")).toHaveCount(2);

  // A reply, and a book for Sage to decide on.
  await robin.getByLabel("Reply to Sage").fill("The second one made me miss my stop.");
  await robin.getByRole("button", { name: "Reply", exact: true }).click();
  await expect(robin.getByText("The second one made me miss my stop.")).toBeVisible();
  await robin.getByRole("button", { name: "Suggest a book" }).click();
  const suggest = robin.getByRole("dialog", { name: "Suggest a book" });
  await suggest.getByLabel("Search for a book to suggest").fill("time machine");
  await suggest.getByRole("button", { name: "Pick The Time Machine" }).click();
  await suggest.getByLabel(/Why it belongs/).fill("There's a lighthouse in spirit.");
  await suggest.getByRole("button", { name: "Send to Sage" }).click();
  await expect(suggest).toBeHidden();
  await expect(robin.getByText(/You suggested\s+The Time Machine/)).toBeVisible();

  // Sage hears about it, says yes, and the book goes on at the end with who suggested it.
  await sage.goto("/notifications");
  await sage.getByRole("link", { name: /Robin Tester suggested a book for your shelf Lighthouse reads/ }).click();
  await sage.waitForURL(`**${shelf}*`);
  const waiting = sage.locator("#suggestions");
  await expect(waiting.getByText("There's a lighthouse in spirit.")).toBeVisible();
  await waiting.getByRole("button", { name: "Add to shelf" }).click();
  await expect(sage.locator("#books").getByText("Suggested by Robin")).toBeVisible();
  await expect(sage.locator("#books").getByRole("listitem")).toHaveCount(3);
  // Their own cheers are counts, not buttons, and the reply is there to answer.
  await expect(sage.getByRole("img", { name: "Applause, 1" })).toBeVisible();
  await expect(sage.getByText("The second one made me miss my stop.")).toBeVisible();

  // The third book moves to the top from its grip, and the order stays.
  await saved(sage, () => pick(sage, "Move The Time Machine", "menuitem", "Move to the top"));
  await expect(sage.locator("#books").getByRole("listitem").first()).toContainText("The Time Machine");
  await sage.reload();
  await expect(sage.locator("#books").getByRole("listitem").first()).toContainText("The Time Machine");

  // Taken off by mistake, it comes back where it stood, with Robin's words and name on it.
  await pick(sage, "Move The Time Machine", "menuitem", "Take off this shelf");
  await expect(sage.locator("#books").getByRole("listitem")).toHaveCount(2);
  await saved(sage, () => sage.getByRole("button", { name: "Undo" }).click());
  const back = sage.locator("#books").getByRole("listitem").first();
  await expect(back).toContainText("The Time Machine");
  await expect(back).toContainText("There's a lighthouse in spirit.");
  await expect(back).toContainText("Suggested by Robin");

  // Dragged down by the mouse and back up by a finger, past a row made taller by its note.
  const onShelf = sage.locator("#books").getByRole("listitem");
  await saved(sage, () => drag(sage, "The Time Machine", 2, false));
  await expect(onShelf.last()).toContainText("The Time Machine");
  await expect(sage.getByRole("menu")).toHaveCount(0);
  await saved(sage, () => drag(sage, "The Time Machine", 0, true));
  await expect(onShelf.first()).toContainText("The Time Machine");
  await sage.reload();
  await expect(onShelf.first()).toContainText("The Time Machine");
  await expect(onShelf.nth(1)).toContainText("Read it by a window.");

  // Robin is told, and keeps a copy that is theirs to change.
  await robin.goto("/notifications");
  await expect(robin.getByRole("link", { name: /Sage Tester added your suggestion to Lighthouse reads/ })).toBeVisible();
  await robin.goto(shelf);
  await robin.getByRole("button", { name: "Save a copy" }).click();
  await robin.waitForURL((url) => url.pathname.startsWith("/shelves/") && url.pathname !== shelf);
  await expect(robin.getByText(/^Your shelf/)).toBeVisible();
  await expect(robin.getByRole("link", { name: "Saved from Sage's shelf" })).toBeVisible();
  await expect(robin.locator("#books").getByRole("listitem")).toHaveCount(3);

  // Without an account the address asks to sign in, until Sage opens the shelf to anyone with the link.
  const address = new URL(shelf, sage.url()).toString();
  await visitor.goto(address);
  await expect(visitor.getByRole("heading", { level: 1, name: "This shelf isn't open to everyone" })).toBeVisible();
  await saved(sage, () => pick(sage, /^Who can see it/, "menuitemradio", /^Anyone with the link/));
  await expect(sage.getByRole("button", { name: /^Who can see it: Anyone with the link/ })).toBeVisible();
  await visitor.goto(address);
  expect(visitor.url()).toBe(address);
  await expect(visitor.getByRole("heading", { level: 1, name: "Lighthouse reads" })).toBeVisible();
  await expect(visitor.getByText(/A shelf by Sage · 3 books · numbered/)).toBeVisible();
  await expect(visitor.getByText("Read it by a window.")).toBeVisible();
  // No replies, cheers or names of friends for somebody passing by.
  await expect(visitor.getByText("The second one made me miss my stop.")).toHaveCount(0);
  await expect(visitor.getByText("Suggested by Robin")).toHaveCount(0);
  await expect(visitor.getByRole("heading", { name: "Keep a shelf of your own" })).toBeVisible();
});

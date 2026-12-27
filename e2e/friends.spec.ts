import { addToLibrary, expect, logPage, test, yourPage } from "./readers";

test("friends see each other's reading only once the request is accepted", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await addToLibrary(sage, "The Lantern Keeper");
  await logPage(sage, 96, 30);
  const sagesPage = await yourPage(sage);

  await robin.goto(sagesPage);
  await expect(robin.getByText("Sage Tester's shelf isn't shared with you.")).toBeVisible();
  await expect(robin.getByText("The Lantern Keeper")).toHaveCount(0);
  await robin.getByRole("button", { name: "Add friend" }).click();
  await expect(robin.getByRole("button", { name: "Cancel request" })).toBeVisible();

  await sage.goto("/friends");
  await sage.getByRole("listitem").filter({ hasText: "Friend request" }).getByRole("button", { name: "Accept" }).click();
  await expect(sage.getByText("Friend request")).toHaveCount(0);

  await robin.goto(sagesPage);
  await expect(robin.getByRole("main").getByText("The Lantern Keeper").first()).toBeVisible();
  await robin.goto("/friends");
  await expect(robin.getByRole("main").getByRole("link", { name: "The Lantern Keeper", exact: true }).first()).toBeVisible();
});

test("Friends and Messages fit with larger browser text, and a request shows the whole name", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await robin.goto(await yourPage(sage));
  await robin.getByRole("button", { name: "Add friend" }).click();
  await expect(robin.getByRole("button", { name: "Cancel request" })).toBeVisible();

  // The browser's own setting, which a size put on the page wouldn't stand for.
  const browser = await sage.context().newCDPSession(sage);
  await browser.send("Page.setFontSizes", { fontSizes: { standard: 24, fixed: 13 } });
  for (const path of ["/friends", "/clubs", "/messages"]) {
    await sage.goto(path);
    const tabs = await sage.getByRole("navigation", { name: "Social" }).getByRole("list").boundingBox();
    expect.soft(tabs!.x + tabs!.width, `${path}: the tabs run off the screen`).toBeLessThanOrEqual(sage.viewportSize()!.width);
    expect.soft(await sage.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth), `${path} slides sideways`).toBeLessThanOrEqual(0);
  }
  await sage.goto("/friends");
  const name = sage.getByRole("listitem").filter({ hasText: "Friend request" }).getByText("Robin Tester", { exact: true });
  await expect(name).toBeVisible();
  expect(await name.evaluate((el) => el.scrollWidth - el.clientWidth), "the name is cut short").toBeLessThanOrEqual(0);
});

test("blocking a friend asks first, from their page and from the chat", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  const sagesPage = await yourPage(sage);
  await robin.goto(sagesPage);
  await robin.getByRole("button", { name: "Add friend" }).click();
  await expect(robin.getByRole("button", { name: "Cancel request" })).toBeVisible();
  await sage.goto("/friends");
  await sage.getByRole("listitem").filter({ hasText: "Friend request" }).getByRole("button", { name: "Accept" }).click();
  await expect(sage.getByText("Friend request")).toHaveCount(0);

  const question = robin.getByRole("alertdialog", { name: "Block Sage Tester?" });
  const name = robin.getByRole("heading", { name: "Sage Tester", level: 1 });
  const askToBlock = async () => {
    await robin.getByRole("button", { name: "More for Sage Tester" }).click();
    await robin.getByRole("menuitem", { name: "Block" }).click();
    await expect(question).toContainText("any friendship ends");
  };

  // Thinking better of it changes nothing.
  await robin.goto(sagesPage);
  const before = await name.boundingBox();
  await askToBlock();
  // The question opens under the header, whose name keeps its room.
  const [after, asked] = [await name.boundingBox(), await question.boundingBox()];
  expect([after!.x, after!.width, after!.height]).toEqual([before!.x, before!.width, before!.height]);
  expect(asked!.y).toBeGreaterThan(after!.y + after!.height);
  await question.getByRole("button", { name: "Cancel" }).click();
  await expect(question).toHaveCount(0);
  await robin.goto(sagesPage);
  await robin.getByRole("link", { name: "Message", exact: true }).click();
  await robin.waitForURL("**/messages/*");

  await askToBlock();
  await question.getByRole("button", { name: "Block" }).click();
  await robin.waitForURL("**/friends");
  await robin.goto(sagesPage);
  await expect(robin.getByRole("main").getByText("Sage Tester")).toHaveCount(0);
});

test("a book is lent from its menu in the Library, and a friend can ask for it", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await addToLibrary(sage, "The Lantern Keeper");
  await robin.goto(await yourPage(sage));
  await robin.getByRole("button", { name: "Add friend" }).click();
  await expect(robin.getByRole("button", { name: "Cancel request" })).toBeVisible();
  await sage.goto("/friends");
  await sage.getByRole("listitem").filter({ hasText: "Friend request" }).getByRole("button", { name: "Accept" }).click();
  await expect(sage.getByText("Friend request")).toHaveCount(0);

  const lend = sage.getByRole("menuitem", { name: "Lend this copy" });
  // Again when the menu is gone: the first press can come before the page's scripts, and closing
  // the card of a new stamp closes the menu too.
  const inMenu = (then: () => Promise<void>) =>
    expect(async () => {
      if (!(await lend.isVisible())) await sage.getByRole("button", { name: "More for The Lantern Keeper" }).first().click({ timeout: 2000 });
      await expect(lend).toBeVisible({ timeout: 1000 });
      await then();
    }).toPass({ timeout: 25_000 });
  await sage.goto("/shelf");
  const lent = sage.getByText("Friends can now borrow your paper copy");
  const lendIt = async () => {
    // Already lent, when a card closed the menu right after the press.
    if ((await lend.innerText({ timeout: 1000 })).includes("Friends can borrow it")) return;
    await lend.click({ timeout: 2000 });
    await expect(lent).toBeVisible({ timeout: 4000 });
  };
  await inMenu(lendIt);
  // Undo takes it back off. A card that closed the menu took the Undo along: the book is lent then.
  const undo = sage.getByRole("menuitem", { name: "Undo" });
  if (await undo.isVisible()) {
    await undo.click();
    await expect(lend).toHaveAttribute("aria-busy", "false");
    await expect(lent).toHaveCount(0);
    await expect(lend).not.toContainText("Friends can borrow it");
  }
  await inMenu(lendIt);
  // It says so from now on, and goes to everything about it.
  await sage.reload();
  await inMenu(async () => {
    await expect(lend).toContainText("Friends can borrow it", { timeout: 1000 });
    await lend.click({ timeout: 2000 });
  });
  await sage.waitForURL(/\/books\/.*#lend$/);
  await expect(sage.getByRole("switch", { name: "Friends can borrow it" })).toBeChecked();

  await robin.goto("/friends/lending");
  const copy = robin.getByRole("main").getByRole("link", { name: /The Lantern Keeper/ }).first();
  // A friend's copy has the book's menu too. It isn't Robin's to lend.
  const menu = robin.getByRole("menu", { name: "The Lantern Keeper" });
  await expect(async () => {
    if (!(await menu.isVisible())) await copy.click({ button: "right", timeout: 2000 });
    await expect(menu.getByRole("menuitem", { name: "Want to read" })).toBeVisible({ timeout: 1000 });
    await expect(menu.getByRole("menuitem", { name: "Lend this copy" })).toHaveCount(0);
  }).toPass({ timeout: 25_000 });
  await robin.keyboard.press("Escape");
  await copy.click();
  await robin.getByRole("button", { name: "Ask to borrow" }).click();
  await expect(robin.getByRole("button", { name: "Ask to borrow" })).toHaveCount(0);
  await sage.goto("/shelf");
  await inMenu(() => expect(lend).toContainText("Robin asked", { timeout: 1000 }));
});

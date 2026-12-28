import { addToLibrary, befriend, expect, logPage, test } from "./readers";

test("a paper book goes to a friend and comes back, with its owner always first", async ({ reader }) => {
  test.setTimeout(60_000);
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await addToLibrary(sage, "The Lantern Keeper");
  const sagesBook = new URL(sage.url()).pathname;
  await befriend(robin, sage);

  await robin.goto("/friends/lending");
  await expect(robin.getByText("Nothing to borrow yet")).toBeVisible();
  await sage.goto(`${sagesBook}#lend`);
  const lend = sage.getByRole("switch", { name: /Friends can borrow it/ });
  await lend.click();
  await expect(lend).toBeChecked();
  await expect(lend).toBeEnabled(); // it shows as on before it's saved
  await expect(sage.getByRole("button", { name: "4 weeks", exact: true })).toHaveAttribute("aria-pressed", "true");

  // Robin asks, and Sage says yes from Social.
  await robin.goto("/friends/lending");
  await robin.getByRole("main").getByRole("link", { name: /The Lantern Keeper/ }).first().click();
  await robin.getByLabel("Add a message").fill("No rush, after the holidays");
  await robin.getByRole("button", { name: "Ask to borrow" }).click();
  await expect(robin.getByText(/Waiting for Sage to say yes/)).toBeVisible();
  await sage.goto("/friends");
  await expect(sage.getByText("“No rush, after the holidays”")).toBeVisible();
  // "Not now" would keep Robin from asking for two weeks: tapped by mistake, it can be taken back.
  await sage.getByRole("button", { name: "Not now: The Lantern Keeper" }).click();
  await expect(sage.getByText("Not now. They can ask again in two weeks.")).toBeVisible();
  await expect(sage.getByText("“No rush, after the holidays”")).toHaveCount(0);
  await sage.getByRole("button", { name: "Undo" }).click();
  await expect(sage.getByText("“No rush, after the holidays”")).toBeVisible();
  await sage.getByRole("button", { name: "Lend it: The Lantern Keeper" }).click();
  await expect(sage.getByRole("button", { name: "Lend it: The Lantern Keeper" })).toHaveCount(0);

  // It's in Robin's Library, says whose it is, and isn't theirs to lend on.
  await robin.goto("/shelf?shelf=borrowed");
  await robin.getByRole("main").getByRole("link", { name: /The Lantern Keeper/ }).first().click();
  await expect(robin.getByText("Borrowed from Sage")).toBeVisible();
  await expect(robin.getByText(/^Goes back by /)).toBeVisible();
  await expect(robin.getByText("Lend this copy")).toHaveCount(0);
  await robin.getByRole("button", { name: "Start reading" }).first().click();
  await logPage(robin, 96, 30);

  // Sage sees who has it and how far they are, and asks for it back.
  await sage.goto(`${sagesBook}#lend`);
  await expect(sage.getByText("Robin is 30% in").first()).toBeVisible();
  await sage.getByRole("button", { name: "Ask for it back" }).click();
  await sage.getByLabel("A word for Robin").fill("My sister wants it next");
  await sage.getByRole("button", { name: "Send", exact: true }).click();
  await expect(sage.getByText("You asked for it back.")).toBeVisible();

  await robin.goto("/friends");
  await expect(robin.getByText("Sage asked for it back")).toBeVisible();
  await robin.getByRole("button", { name: "I gave it back: The Lantern Keeper" }).click();
  await expect(robin.getByText("Sage asked for it back")).toHaveCount(0);

  // Home again, and Sage's until they lend it. Robin keeps their place in it.
  await sage.reload();
  await sage.getByRole("button", { name: "Ready to lend again" }).click();
  await expect(sage.getByRole("button", { name: "Ready to lend again" })).toHaveCount(0);
  await robin.goto("/friends/lending");
  await robin.getByRole("main").getByRole("link", { name: /The Lantern Keeper/ }).first().click();
  await expect(robin.getByRole("button", { name: "Ask to borrow" })).toBeVisible();
  await robin.goto(sagesBook);
  await expect(robin.getByText("Borrowed from Sage")).toHaveCount(0);
  await expect(robin.getByText(/^30%/).first()).toBeVisible();
});

test("a book is lent from its menu in the Library, and a friend can ask for it", async ({ reader }) => {
  test.setTimeout(60_000);
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await addToLibrary(sage, "The Lantern Keeper");
  await befriend(robin, sage);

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
  if (await undo.click({ timeout: 3000 }).then(() => true, () => false)) {
    await inMenu(async () => {
      await expect(lend).toHaveAttribute("aria-busy", "false", { timeout: 4000 });
      await expect(lent).toHaveCount(0, { timeout: 1000 });
      await expect(lend).not.toContainText("Friends can borrow it", { timeout: 1000 });
    });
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

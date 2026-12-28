import { addToLibrary, befriend, expect, logPage, test, yourPage } from "./readers";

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

test("a suggestion you're not interested in can be brought back", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await befriend(robin, sage);
  // Loved by a friend: Discover shows it.
  await addToLibrary(sage, "The Lantern Keeper");
  await sage.getByRole("button", { name: "I finished it" }).click();
  await expect(sage.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();
  const five = sage.getByRole("radio", { name: "5 stars", exact: true });
  // The page is still settling in from the finish: tapped again until the stars take it.
  await expect(async () => {
    if ((await five.getAttribute("aria-checked")) !== "true") await five.click({ timeout: 2_000 });
    await expect(five).toBeChecked({ timeout: 1_000 });
  }).toPass({ timeout: 20_000 });
  await sage.waitForLoadState("networkidle");

  await robin.goto("/shelf/discover");
  const options = robin.getByRole("button", { name: "More options for The Lantern Keeper" });
  // The card starts under the phone's tab bar, and a scroll closes an open menu: bring it up first.
  await options.first().evaluate((el) => el.scrollIntoView({ block: "center", behavior: "instant" }));
  await options.first().click();
  await robin.getByRole("menuitem", { name: /Not interested/ }).click();
  await expect(robin.getByText("It won't be suggested again.")).toBeVisible();
  await expect(options).toHaveCount(0);
  await robin.getByRole("button", { name: "Undo" }).click();
  await expect(options.first()).toBeVisible();
});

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
  const askToBlock = async () => {
    await robin.getByRole("button", { name: "More for Sage Tester" }).click();
    await robin.getByRole("menuitem", { name: "Block" }).click();
    await expect(question).toContainText("any friendship ends");
  };

  // Thinking better of it changes nothing.
  await robin.goto(sagesPage);
  await askToBlock();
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

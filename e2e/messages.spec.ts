import { addToLibrary, befriend, expect, test, yourPage } from "./readers";

test("friends write to each other, and a new message shows until it's read", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await befriend(robin, sage);
  await robin.goto(await yourPage(sage));
  await robin.getByRole("link", { name: "Message", exact: true }).click();
  await robin.waitForURL("**/messages/*");
  const write = robin.getByRole("textbox", { name: "Message Sage Tester" });
  // The arrow comes with the first letter.
  const send = robin.getByRole("button", { name: "Send", exact: true });
  await expect(send).toHaveCount(0);
  await write.fill("Have you met the lamp yet?");
  await send.click();
  await expect(robin.getByRole("log").getByText("Have you met the lamp yet?")).toBeVisible();
  await expect(write).toHaveValue("");
  await expect(send).toHaveCount(0);
  await expect(robin.getByRole("log").getByText(/^Today \d+:\d\d [AP]M$/)).toHaveCount(1);

  // Sage sees one waiting, reads it and answers.
  await sage.goto("/friends");
  const tab = sage.getByRole("navigation", { name: "Social" }).getByRole("link", { name: /^Messages/ });
  await expect(tab).toContainText("1");
  await tab.click();
  await sage.waitForURL("**/messages"); // Friends lists Robin too
  await sage.getByRole("main").getByRole("link", { name: /Robin Tester/ }).click();
  await expect(sage.getByRole("log").getByText("Have you met the lamp yet?")).toBeVisible();
  await sage.getByRole("textbox", { name: "Message Robin Tester" }).fill("Tonight!");
  await sage.getByRole("button", { name: "Send", exact: true }).click();
  await expect(sage.getByRole("log").getByText("Tonight!")).toBeVisible();
  await sage.goto("/friends");
  await expect(sage.getByRole("heading", { level: 1 }).first()).toBeVisible();
  await expect(tab).not.toContainText("1");

  await robin.reload();
  await expect(robin.getByRole("log").getByText("Tonight!")).toBeVisible();
});

test("a link to a book shows the book, and opens its page", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await befriend(robin, sage);
  await addToLibrary(robin, "The Lantern Keeper");
  const book = robin.url();
  await robin.goto(await yourPage(sage));
  await robin.getByRole("link", { name: "Message", exact: true }).click();
  await robin.waitForURL("**/messages/*");
  const write = robin.getByRole("textbox", { name: "Message Sage Tester" });
  await write.fill(`This one next? ${book}`);
  await robin.getByRole("button", { name: "Send", exact: true }).click();

  // As it's sent, the card takes the link's place. It says where the book stands in your library.
  const card = (page: typeof robin) => page.getByRole("log").getByRole("link", { name: /The Lantern Keeper/ });
  await expect(card(robin)).toContainText("Reading, 0%");
  await expect(robin.getByRole("log").getByText("This one next?", { exact: true })).toBeVisible();
  await expect(robin.getByRole("log")).not.toContainText("/books/");

  // Sage's chat opens with it, without a place: it isn't in their library.
  await sage.goto(robin.url());
  await expect(card(sage)).toBeVisible();
  await expect(card(sage)).not.toContainText("Reading");
  await card(sage).click();
  await expect(sage.getByRole("heading", { level: 1, name: "The Lantern Keeper" })).toBeVisible();

  // The name over the chat opens the friend's page.
  await sage.goto(robin.url());
  await sage.getByRole("link", { name: "Robin Tester, view profile" }).click();
  await sage.waitForURL("**/people/*");
});

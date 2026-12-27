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
  await expect(sage.getByRole("button", { name: "4 weeks", exact: true })).toHaveAttribute("aria-pressed", "true");

  // Robin asks, and Sage says yes from Social.
  await robin.goto("/friends/lending");
  await robin.getByRole("main").getByRole("link", { name: /The Lantern Keeper/ }).first().click();
  await robin.getByLabel("Add a message").fill("No rush, after the holidays");
  await robin.getByRole("button", { name: "Ask to borrow" }).click();
  await expect(robin.getByText(/Waiting for Sage to say yes/)).toBeVisible();
  await sage.goto("/friends");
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

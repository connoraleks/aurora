import { addToLibrary, befriend, expect, test } from "./readers";

test("a friend cheers a finished book and answers it, and the reader answers back", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  await befriend(robin, sage);
  await addToLibrary(sage, "The Lantern Keeper");
  await sage.getByRole("button", { name: "I finished it" }).click();
  await expect(sage.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();

  // The finish shows in Activity once, as the row a friend can cheer and answer.
  await robin.goto("/friends");
  const row = robin.getByRole("listitem").filter({ hasText: /Sage Tester\s+finished\s+The Lantern Keeper/ });
  await expect(row).toHaveCount(1);
  await row.getByRole("button", { name: "On fire" }).click();
  await expect(row.getByRole("button", { name: "On fire, 1" })).toHaveAttribute("aria-pressed", "true");
  await row.getByRole("button", { name: "Reply", exact: true }).click();
  await row.getByLabel("Reply to Sage").fill("I'm starting it this weekend.");
  await row.getByRole("button", { name: "Reply", exact: true }).last().click();
  await expect(row.getByText("I'm starting it this weekend.")).toBeVisible();
  await expect(row.getByRole("button", { name: "1 reply" })).toBeVisible();

  // The reader hears about it, and the news opens the review with its replies.
  await sage.goto("/notifications");
  await sage.getByRole("link", { name: /Robin Tester replied to your finish of The Lantern Keeper/ }).click();
  await sage.waitForURL("**/reviews/*");
  const review = new URL(sage.url()).pathname;
  await expect(sage.getByText("I'm starting it this weekend.")).toBeVisible();
  // Their own cheers are counts, not buttons.
  await expect(sage.getByRole("img", { name: "On fire, 1" })).toBeVisible();
  await sage.getByLabel("Answer your friends").fill("Tell me when you reach the lighthouse.");
  await sage.getByRole("button", { name: "Reply", exact: true }).click();
  await expect(sage.getByText("Tell me when you reach the lighthouse.")).toBeVisible();

  // Robin sees the answer on the same page, with the reviewer marked, and takes their own reply back.
  // Opened again if the page came before the reply did: the two readers are two browsers.
  await expect(async () => {
    await robin.goto(review);
    await expect(robin.getByText("Tell me when you reach the lighthouse.")).toBeVisible({ timeout: 3000 });
  }).toPass({ timeout: 20_000 });
  await expect(robin.getByText("Reviewer", { exact: true })).toBeVisible();
  await robin.getByRole("button", { name: "More for your reply" }).click();
  await robin.locator("[role=menuitem]", { hasText: "Delete" }).click();
  const question = robin.getByRole("alertdialog", { name: "Delete this reply?" });
  await question.getByRole("button", { name: "Delete" }).click();
  await expect(robin.getByText("I'm starting it this weekend.")).toHaveCount(0);
  await expect(robin.getByText("Tell me when you reach the lighthouse.")).toBeVisible();

  // The book's page has the same cheers and replies under the friend who finished it.
  await robin.goto("/friends");
  await robin.getByRole("listitem").filter({ hasText: /Sage Tester\s+finished\s+The Lantern Keeper/ }).getByRole("link", { name: "The Lantern Keeper", exact: true }).click();
  await robin.waitForURL("**/books/*");
  const people = robin.locator("#people");
  await expect(people.getByRole("button", { name: "On fire, 1" })).toBeVisible();
  await expect(people.getByRole("button", { name: "1 reply" })).toBeVisible();
});

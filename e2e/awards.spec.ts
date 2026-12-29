import { expect, test } from "./readers";

/** An award's list is a fact: a book the reader has had is marked on it, never missing from it. */
test("a winner you've read stays among the award winners, marked as read", async ({ reader }) => {
  const { page } = await reader("Robin Tester", { before: (page) => page.route("**/rest/v1/rpc/sync_achievements*", (route) => route.abort()) });
  await page.goto("/shelf/discover");
  const row = page.getByRole("region", { name: "Award winners" });
  const cards = row.getByRole("article");
  const winner = cards.first();
  await expect(winner.getByText(/^Won the/)).toBeVisible();
  const title = await winner.getByRole("heading").innerText();
  const before = await cards.count();

  const read = page.getByRole("menuitem", { name: "I've read it" });
  // The menu closes when the page scrolls, and getting to the button scrolls it. That can come after
  // the menu is up, so the press belongs to the same try.
  await expect(async () => {
    if (!(await read.isVisible())) await winner.getByRole("button", { name: `More options for ${title}` }).click();
    await expect(read).toBeVisible({ timeout: 1000 });
    // Nothing to turn down on a list of who won.
    await expect(page.getByRole("menuitem", { name: /^Not interested/ })).toHaveCount(0);
    await read.click({ timeout: 1000 });
  }).toPass({ timeout: 20_000 });
  // Its page, for the stars and a review.
  await page.waitForURL("**/books/*");
  await page.goto("/shelf/discover");

  await expect(winner.getByText("Read", { exact: true })).toBeVisible();
  await expect(winner.getByRole("heading")).toHaveText(title);
  await expect(cards).toHaveCount(before);
});

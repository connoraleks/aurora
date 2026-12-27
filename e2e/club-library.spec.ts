import { chooseBook, expect, joinByLink, startClub, test } from "./readers";

test("a free book in the club library is there for everyone, and whoever added it can take it out", async ({ reader }) => {
  const [{ page: robin }, { page: sage }] = await Promise.all([reader("Robin Tester"), reader("Sage Tester")]);
  const club = await startClub(robin, "Early Birds");
  await chooseBook(robin, club, "The Lantern Keeper");
  await joinByLink(robin, club, sage);

  // Any member may add one. A book that isn't free doesn't come up.
  await sage.goto(`${club}/library`);
  await expect(sage.getByRole("link", { name: /The Lantern Keeper/ }).first()).toBeVisible();
  await sage.getByRole("link", { name: "Add a free book" }).first().click();
  await expect(sage.getByRole("heading", { name: "Try one of these" })).toBeVisible();
  const search = sage.getByLabel("Title or author");
  await search.fill("The Salt Road");
  await expect(sage.getByText("No free edition found.")).toBeVisible();
  await search.fill("The Time Machine");
  await expect(sage.getByText("Ebook and audiobook")).toHaveCount(1);
  await sage.getByRole("button", { name: "Add The Time Machine" }).click();
  await expect(sage.getByText("In the library")).toBeVisible();

  // Robin opens it from the shelf: where to read it, and who added it.
  await robin.goto(`${club}/library`);
  await robin.getByRole("link", { name: /The Time Machine/ }).first().click();
  const panel = robin.getByRole("complementary", { name: "The Time Machine" });
  await expect(panel.getByRole("link", { name: /Standard Ebooks/ })).toHaveAttribute("href", /standardebooks\.org\/ebooks\/h-g-wells\/the-time-machine/);
  await expect(panel.getByRole("link", { name: /LibriVox/ })).toHaveAttribute("href", /librivox\.org/);
  await expect(panel.getByText(/^Sage Tester added it /)).toBeVisible();

  await sage.goto(`${club}/library`);
  await sage.getByRole("link", { name: /The Time Machine/ }).first().click();
  await sage.getByRole("button", { name: "Remove The Time Machine from the club library" }).click();
  await sage.getByRole("alertdialog", { name: "Take The Time Machine out of the club library?" }).getByRole("button", { name: "Remove" }).click();
  await sage.waitForURL(`**${club}/library`);
  await expect(sage.getByText("Nothing here yet")).toBeVisible();
});

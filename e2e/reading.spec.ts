import { addToLibrary, expect, logPage, placeInBook, test } from "./readers";

test("add a book, log progress and finish it", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await expect(placeInBook(page, 0)).toBeVisible();
  await logPage(page, 96, 30);

  // The same place everywhere it shows.
  await page.goto("/home");
  const main = page.getByRole("main");
  await expect(main.getByText("The Lantern Keeper").first()).toBeVisible();
  await expect(main.getByText("30%").first()).toBeVisible();
  await page.goto("/shelf");
  await main.getByRole("link", { name: /The Lantern Keeper/ }).first().click();
  await expect(placeInBook(page, 30)).toBeVisible();

  await page.getByRole("button", { name: "I finished it" }).click();
  await expect(page.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();
  await page.reload();
  await expect(page.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();
});

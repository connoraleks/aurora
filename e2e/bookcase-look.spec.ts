import { addToLibrary, expect, test, yourPage } from "./readers";

test("change your shelves from the Library's options, and find the rest from there", async ({ reader }) => {
  const { page } = await reader("Robin Tester", {
    // No stamp for the first book: pressing its button is a click outside the options, which closes them.
    before: (page) => page.route("**/rest/v1/rpc/sync_achievements*", (route) => route.abort()),
  });
  await addToLibrary(page, "The Lantern Keeper");
  await page.goto("/shelf");
  const shelves = page.locator("[data-shelf-tiles]").first();
  await page.getByRole("button", { name: "Filter and view" }).click();
  const oak = page.getByRole("menuitemradio", { name: "Oak", exact: true });
  await oak.click();
  await expect(oak).toHaveAttribute("aria-checked", "true");
  // The books behind the panel stand on it, with the panel still open to try another.
  await expect(shelves).toHaveAttribute("data-shelf", "oak");
  const walnut = page.getByRole("menuitemradio", { name: "Walnut", exact: true });
  await walnut.click();
  await expect(shelves).toHaveAttribute("data-shelf", "walnut");

  // It was saved, on your page too.
  await page.reload();
  await expect(shelves).toHaveAttribute("data-shelf", "walnut");
  await page.goto(await yourPage(page));
  await expect(page.locator('[data-shelf-tiles][data-shelf="walnut"]').first()).toBeVisible();

  await page.goto("/shelf");
  await page.getByRole("button", { name: "Filter and view" }).click();
  await page.getByRole("link", { name: /^Bookcase look/ }).click();
  await expect(page.getByRole("heading", { level: 1, name: "Bookcase look" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Walnut", exact: true })).toHaveAttribute("aria-pressed", "true");
});

test("Theme and colors has your bookcase's look too, saved with the colors", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await page.goto("/settings");
  await page.getByRole("link", { name: /^Theme and colors/ }).click();
  await page.getByRole("button", { name: /^Bookcase look/ }).click();
  await page.getByRole("button", { name: "Glass", exact: true }).click();
  await page.getByRole("button", { name: "Paper", exact: true }).click();
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await page.waitForURL(/\/settings\b/);

  await page.goto("/profile/customize/theme");
  await expect(page.getByRole("button", { name: "Bookcase look Glass" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Paper", exact: true })).toHaveAttribute("aria-pressed", "true");
});

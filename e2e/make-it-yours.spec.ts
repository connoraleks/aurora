import { closeWalkthrough, expect, saved, test, walkthroughWorks } from "./readers";

test("an account that hasn't had Make it yours gets it once, and closing it is enough", async ({ reader }) => {
  const { page } = await reader("Robin Tester", { walked: false });
  await closeWalkthrough(page);
  const greeting = page.getByRole("heading", { level: 1, name: /Robin/ });
  await expect(greeting).toBeVisible();

  // Not by the tabs, not by the browser's Back, not on a new visit, not once this browser has forgotten.
  await page.getByRole("navigation", { name: "Main" }).getByRole("link", { name: "Library", exact: true }).click();
  await page.waitForURL("**/shelf");
  await page.getByRole("navigation", { name: "Main" }).getByRole("link", { name: "Home", exact: true }).click();
  await expect(greeting).toBeVisible();
  await page.reload();
  await expect(greeting).toBeVisible();
  await page.context().clearCookies({ name: "make_it_yours_seen" });
  await page.goto("/home");
  await expect(greeting).toBeVisible();
  await expect(page).toHaveURL(/\/home$/);
});

test("Make it yours opens once, not again a second later", async ({ reader }) => {
  const { page } = await reader("Robin Tester", { walked: false });
  await expect(page).toHaveURL(/\/make-it-yours/);
  await walkthroughWorks(page);
  // Home sent them here with a timer behind it, for a browser whose scripts don't run. It has to be
  // off by now: it takes the reader back here from wherever they are.
  await page.evaluate(() => void Object.assign(window, { samePage: true }));
  await page.waitForTimeout(1_500);
  expect(await page.evaluate(() => "samePage" in window), "the page was still the one that opened").toBe(true);
});

test("Make it yours doesn't cover a link, and closes even when the account can't be told", async ({ reader }) => {
  const { page } = await reader("Robin Tester", {
    walked: false,
    // Nothing the walkthrough saves gets through, as if the connection had dropped.
    before: (p) => p.route("**/make-it-yours**", (route) => (route.request().method() === "POST" ? route.abort() : route.fallback())),
  });
  await walkthroughWorks(page);
  // A browser that knows nothing of it, going straight somewhere else.
  await page.context().clearCookies({ name: "make_it_yours_seen" });
  await page.goto("/clubs/new");
  await expect(page.getByLabel("Club name")).toBeVisible();
  await expect(page).toHaveURL(/\/clubs\/new$/);
  await page.goto("/home");
  await closeWalkthrough(page);
  await expect(page.getByRole("heading", { level: 1, name: /Robin/ })).toBeVisible();
});

test("a new reader's genres and favorite books dress the walkthrough and their page, not their Library", async ({ reader }) => {
  const { page } = await reader("Robin Tester", { walked: false });
  await walkthroughWorks(page);
  await expect(page.getByRole("heading", { name: "What do you like to read?" })).toBeVisible();
  await page.getByRole("button", { name: "Fantasy", exact: true }).click();
  await expect(page.getByRole("button", { name: "Fantasy", exact: true })).toHaveAttribute("aria-pressed", "true");

  await page.getByRole("button", { name: "Next" }).click();
  await expect(page.getByRole("heading", { name: "Pick your favorite books" })).toBeVisible();
  for (const [words, title] of [["lantern", "The Lantern Keeper"], ["salt road", "The Salt Road"]]) {
    await page.getByRole("searchbox", { name: "Search for a book you love" }).fill(words);
    await page.getByRole("button", { name: `Add ${title}` }).click();
    await expect(page.getByRole("button", { name: `Remove ${title}` })).toBeVisible();
  }
  // Saves go one after the other, and opening the page again below would drop one that waits.
  await saved(page, () => page.getByRole("button", { name: "Remove The Salt Road" }).click(), /"topBooks":\["[^"]+"\]/);
  await expect(page.getByRole("button", { name: "Remove The Salt Road" })).toHaveCount(0);

  // Their own book stands on the shelf they dress, in place of the stand-ins.
  for (let i = 0; i < 3; i++) await page.getByRole("button", { name: "Next" }).click();
  await expect(page.getByRole("heading", { name: "Set up your bookcase" })).toBeVisible();
  await expect(page.getByRole("img", { name: /The Lantern Keeper/ })).toBeVisible();

  // Kept when they come back.
  await expect(async () => {
    await page.goto("/make-it-yours");
    await expect(page.getByRole("button", { name: "Fantasy", exact: true })).toHaveAttribute("aria-pressed", "true", { timeout: 1000 });
  }).toPass();
  await walkthroughWorks(page);
  await page.getByRole("button", { name: "Next" }).click();
  await expect(page.getByRole("button", { name: "Remove The Lantern Keeper" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Remove The Salt Road" })).toHaveCount(0);

  await page.goto("/shelf");
  await expect(page.getByText("The Lantern Keeper")).toHaveCount(0);
});

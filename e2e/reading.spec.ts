import type { Page } from "@playwright/test";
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

test("how you read a book is asked, never guessed", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await page.getByRole("button", { name: "Log progress" }).click();
  await page.getByLabel("Page", { exact: true }).last().fill("96");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByText("Pick Paper, Ebook or Audiobook first.")).toBeVisible();
  await page.getByRole("button", { name: "Close", exact: true }).click();

  // Finishing it doesn't make it paper either; Edit details is where to say.
  await page.getByRole("button", { name: "I finished it" }).click();
  await expect(page.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();
  const details = `${new URL(page.url()).pathname}/details`;
  await page.goto(details);
  await expect(page.getByLabel("Format")).toHaveValue("");
  await page.getByLabel("Format").selectOption("Audiobook");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page).not.toHaveURL(/details/);
  await page.goto(details);
  await expect(page.getByLabel("Format")).toHaveValue("audiobook");
});

test("a book's menu opens where you right-click, over the card it is in", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await logPage(page, 96, 30);
  await page.goto("/stats/history");

  const book = page.getByRole("main").getByRole("link", { name: "Cover of The Lantern Keeper" });
  const menu = page.getByRole("menu", { name: "The Lantern Keeper" });
  const logProgress = menu.getByRole("menuitem", { name: "Log progress" });
  // From the start again when the menu didn't open or is gone: the first click can come before the
  // page's scripts, or in the same moment as the end of the scroll to the book (scrolling closes a
  // menu), and closing the card of a new stamp, which can come at any moment, closes the menu too.
  await expect(async () => {
    if (await menu.isVisible()) await page.keyboard.press("Escape");
    await book.scrollIntoViewIfNeeded();
    const spot = (await book.boundingBox())!;
    const x = spot.x + 20;
    const y = spot.y + spot.height / 2;
    await page.mouse.click(x, y, { button: "right" });
    await expect(logProgress).toBeVisible({ timeout: 1000 });
    // It used to open lower down, under the next card: a frosted card held it to its own corner.
    await expect(async () => {
      const box = (await menu.boundingBox({ timeout: 500 }))!;
      expect(Math.abs(box.x - Math.min(x, page.viewportSize()!.width - box.width - 8))).toBeLessThan(2);
      expect(box.y).toBeLessThanOrEqual(y + 2);
      expect(box.y + box.height).toBeLessThanOrEqual(page.viewportSize()!.height);
    }).toPass({ timeout: 3000 });
    // Nothing is painted over it: a click on the row reaches it.
    await logProgress.click({ timeout: 3000 });
  }).toPass({ timeout: 25_000 });
  await expect(page).toHaveURL(/\/books\/.*#log$/);
});

test("a book's page leads to Libby and hoopla, for borrowing with a library card", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");

  const row = page.locator("#copy");
  await expect(row).toContainText("Libraries and stores");
  await row.locator("summary").first().click();
  await expect(row.getByRole("heading", { name: "Borrow from your library" })).toBeVisible();
  const search = "The%20Lantern%20Keeper%20Ada%20Whitcombe";
  await expect(row.getByRole("link", { name: /Libby/ })).toHaveAttribute("href", `https://www.overdrive.com/search?q=${search}`);
  await expect(row.getByRole("link", { name: /hoopla/ })).toHaveAttribute("href", `https://www.hoopladigital.com/search?q=${search}`);
});

/** The line at the foot of the window about what just happened. */
const note = (page: Page) => page.locator("[data-note]");

test("a book finished by mistake goes back to where you were", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await logPage(page, 96, 30);
  await page.getByRole("button", { name: "Close", exact: true }).click();

  // Undo, right after.
  await page.getByRole("button", { name: "I finished it" }).click();
  await expect(note(page)).toContainText("Finished. Nice one!");
  await note(page).getByRole("button", { name: "Undo" }).click();
  await expect(placeInBook(page, 30)).toBeVisible();
  await expect(page.getByRole("button", { name: "Status: Reading. Change" })).toBeVisible();

  // Or later, by moving it back.
  await page.getByRole("button", { name: "I finished it" }).click();
  await page.getByRole("button", { name: "Status: Finished. Change" }).click();
  await page.getByRole("button", { name: "Reading it again" }).click();
  await expect(note(page)).toContainText("Moved to Reading now");
  await expect(placeInBook(page, 30)).toBeVisible();
  await page.reload();
  await expect(placeInBook(page, 30)).toBeVisible();
});

test("a move that can't be saved says so", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  // A first book earns a stamp, which draws the page again and then notes that it was seen. Both have
  // to be over: Next leaves for the browser's own "no internet" page when a redraw can't be fetched.
  const redrawn = page.waitForResponse((r) => {
    const headers = r.request().headers();
    return r.request().method() === "GET" && "rsc" in headers && !("next-router-prefetch" in headers) && /\/books\/[0-9a-f-]{36}$/.test(new URL(r.url()).pathname);
  });
  const seen = page.waitForResponse((r) => "next-action" in r.request().headers() && r.request().postData() === "[]");
  await addToLibrary(page, "The Lantern Keeper");
  await (await redrawn).finished();
  await expect(placeInBook(page, 0)).toBeVisible();
  await (await seen).finished();

  await page.context().setOffline(true);
  await page.getByRole("button", { name: "I finished it" }).click();
  await expect(note(page)).toContainText("That didn't save. Check your connection and try again.");
  await expect(page.getByRole("button", { name: "Status: Reading. Change" })).toBeVisible();

  // A note for the log stays in its box when it can't be saved, and Close asks before it goes.
  await page.getByRole("button", { name: "Log progress" }).click();
  await page.getByText("Add a note").click();
  const box = page.getByPlaceholder(/A thought for your reading log/);
  await box.fill("The lighthouse again");
  await page.getByRole("radio", { name: "Paper", exact: true }).click();
  await page.getByLabel("Page", { exact: true }).last().fill("96");
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByText("That didn't save. Check your connection and try again.").last()).toBeVisible();
  await expect(box).toHaveValue("The lighthouse again");
  const asked: string[] = [];
  page.once("dialog", (dialog) => {
    asked.push(dialog.message());
    void dialog.dismiss();
  });
  await page.getByRole("button", { name: "Close", exact: true }).click();
  expect(asked).toEqual(["Discard what you wrote?"]);
  await expect(box).toHaveValue("The lighthouse again");

  await page.context().setOffline(false);
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(placeInBook(page, 30)).toBeVisible();
  await expect(box).toHaveValue("");
  await page.getByRole("button", { name: "Close", exact: true }).click();
  await expect(box).toHaveCount(0);
});

test("the stars stay put under a pointer, whatever they say", async ({ reader }) => {
  const { page } = await reader("Robin Tester");
  await addToLibrary(page, "The Lantern Keeper");
  await page.getByRole("button", { name: "I finished it" }).click();
  await expect(page.getByRole("button", { name: "Status: Finished. Change" })).toBeVisible();
  const stars = page.getByRole("radiogroup", { name: "Rating" });
  await expect(stars).toBeVisible();
  const left = async () => (await stars.boundingBox())!.x;
  const before = await left();
  for (const name of ["0.5 stars", "1 star", "4.5 stars", "5 stars"]) {
    await page.getByRole("radio", { name: name, exact: true }).hover();
    expect(await left(), `${name} moved them`).toBeCloseTo(before, 1);
  }
});

import { addToLibrary, expect, test } from "./readers";

test("a shared quote brings a link that shows the book and how to join", async ({ reader, visitor }) => {
  const { page } = await reader("Robin Tester");
  // The test browser has no share sheet: keep what the page hands to it.
  await page.addInitScript(() => {
    const sent: { text?: string; url?: string; files: number }[] = [];
    Object.assign(window, { sent });
    Object.defineProperty(navigator, "canShare", { value: () => true });
    Object.defineProperty(navigator, "share", { value: async (data: ShareData) => void sent.push({ text: data.text, url: data.url, files: data.files?.length ?? 0 }) });
  });
  const lastSent = () => page.evaluate(() => (window as unknown as { sent: { text?: string; url?: string; files: number }[] }).sent.at(-1));
  await addToLibrary(page, "The Lantern Keeper");
  const book = page.url().split(/[?#]/)[0];
  await page.goto(`${book}#quotes`);
  await page.getByRole("button", { name: "Add a quote" }).click();
  await page.getByRole("textbox", { name: "The passage" }).fill("The light went out at the stroke of nine.");
  await page.getByRole("spinbutton", { name: "Page", exact: true }).fill("12");
  await page.getByRole("button", { name: "Save quote" }).click();
  const quote = page.getByRole("figure").filter({ hasText: "stroke of nine" });

  await quote.getByRole("button", { name: "Share", exact: true }).click();
  await expect.poll(lastSent).toMatchObject({ files: 0 });
  expect((await lastSent())!.text).toMatch(new RegExp(`stroke of nine\\.”\\n.*The Lantern Keeper\\n\\n${book}$`));

  await quote.getByRole("button", { name: "More for this quote" }).click();
  await page.getByRole("menuitem", { name: "Share as picture" }).click();
  await expect(quote.getByText("Share sends a Book Worms link with the picture")).toBeVisible();
  await quote.getByRole("button", { name: "Share", exact: true }).last().click();
  await expect.poll(lastSent).toEqual({ files: 1, url: book });

  // Whoever gets it, without an account.
  await visitor.goto(book);
  expect(visitor.url()).toBe(book);
  await expect(visitor.getByRole("heading", { level: 1, name: "The Lantern Keeper" })).toBeVisible();
  await expect(visitor.getByRole("link", { name: "Get the iPhone app" })).toHaveAttribute("href", /apps\.apple\.com/);
  expect(await visitor.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
  await expect(visitor).toHaveTitle("The Lantern Keeper on Book Worms");
  const card = new URL((await visitor.locator('meta[property="og:image"]').getAttribute("content"))!);
  const picture = await visitor.request.get(card.pathname);
  expect([picture.status(), picture.headers()["content-type"]]).toEqual([200, "image/jpeg"]);

  await visitor.getByRole("link", { name: "Get started" }).click();
  await visitor.waitForURL("**/sign-in?**");
  expect(new URL(visitor.url()).searchParams.get("next")).toBe(new URL(book).pathname);
});

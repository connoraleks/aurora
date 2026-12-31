import { test as base, expect, type Browser, type Page } from "@playwright/test";
import { randomUUID } from "node:crypto";

export { expect };

/**
 * Known trouble, waiting for its own fix: take a line out with the change that fixes it.
 * Anything not on this list fails the test.
 */
const KNOWN: { page: RegExp; says: RegExp }[] = [
  // A comment's time is written in the server's time zone, then again in the reader's, so the
  // discussion is drawn twice for everyone outside UTC (comment-item.tsx, found 2026-12-24).
  { page: /\/clubs\/[^/]+\/books\/[^/]+$/, says: /React error #418/ },
];

const LOCAL = new Set(["localhost", "127.0.0.1"]);

/** A page that keeps to this machine and reports what the browser complained about. */
async function openBrowser(browser: Browser, problems: string[]): Promise<Page> {
  const context = await browser.newContext();
  // Covers and usage stats live elsewhere. Nothing a test does may reach them.
  await context.route((url) => !LOCAL.has(url.hostname), (route) => route.abort());
  // What's new pops up when a release goes live, which can be in the middle of a test.
  await context.addInitScript(() => localStorage.setItem("whatsNew.seen", "9999"));
  const page = await context.newPage();
  // A new stamp ("Beginnings" comes with a first book) covers the page a moment after what earned
  // it. Readers have to press its button before anything else, so the tests do too. With several
  // waiting the card stays up and the button says Next.
  await page.addLocatorHandler(
    page.locator('[role="dialog"][aria-labelledby="unlock-title"]'),
    (card) => card.getByRole("button", { name: /^(Nice|Next)$/ }).click(),
    { noWaitAfter: true },
  );
  const report = (text: string) => {
    const path = new URL(page.url()).pathname;
    if (!KNOWN.some((known) => known.page.test(path) && known.says.test(text))) problems.push(`${path}: ${text}`);
  };
  page.on("pageerror", (error) => report(error.message));
  page.on("console", (message) => {
    // Hydration trouble is only a console line in a browser, and shows as a page that flickers.
    if (message.type() === "error" && /hydrat|Minified React error/i.test(message.text())) report(message.text());
  });
  page.on("response", (response) => {
    if (response.status() >= 500) report(`${response.status()} from ${response.url()}`);
  });
  return page;
}

function env(name: string): string {
  const value = process.env[name];
  if (!value) throw new Error(`${name} is not set. Run the tests with npm run test:e2e.`);
  return value;
}

export type Reader = { page: Page; email: string; password: string; name: string };

/** `walked: false`: hasn't had the Make it yours walkthrough, so it opens instead of Home. */
type ReaderOptions = { walked?: boolean; /** Runs on their page before they sign in. */ before?: (page: Page) => Promise<unknown> };

/** A new account that has finished signing up and had the walkthrough, signed in through the sign-in page. */
async function makeReader(page: Page, name: string, { walked = true, before }: ReaderOptions = {}): Promise<Reader> {
  const username = `t_${randomUUID().replaceAll("-", "").slice(0, 16)}`;
  const reader = { page, name, email: `${username}@example.com`, password: randomUUID() };
  const api = env("NEXT_PUBLIC_SUPABASE_URL");
  const headers = { apikey: env("SUPABASE_SECRET_KEY"), "Content-Type": "application/json" };
  const made = await fetch(`${api}/auth/v1/admin/users`, {
    method: "POST",
    headers,
    body: JSON.stringify({ email: reader.email, password: reader.password, email_confirm: true, user_metadata: { full_name: name, has_password: true } }),
  });
  expect(made.status, await made.clone().text()).toBe(200);
  const { id } = (await made.json()) as { id: string };
  const named = await fetch(`${api}/rest/v1/profiles?id=eq.${id}`, {
    method: "PATCH",
    headers,
    body: JSON.stringify({ username, display_name: name, onboarded_at: new Date().toISOString() }),
  });
  expect(named.status, await named.clone().text()).toBe(204);
  if (walked) {
    const saved = await fetch(`${api}/rest/v1/signup_answers`, {
      method: "POST",
      headers,
      body: JSON.stringify({ user_id: id, make_it_yours_seen_at: new Date().toISOString() }),
    });
    expect(saved.status, await saved.clone().text()).toBe(201);
  }

  await before?.(page);
  await signInWithPassword(reader);
  return reader;
}

export async function signInWithPassword({ page, email, password }: Pick<Reader, "page" | "email" | "password">) {
  await page.goto("/sign-in");
  await page.getByLabel("Email").fill(email);
  await page.getByRole("button", { name: "Continue", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Welcome back" })).toBeVisible();
  await page.getByLabel("Password", { exact: true }).fill(password);
  await page.getByRole("button", { name: "Sign in", exact: true }).click();
  await page.waitForURL(/\/(home|make-it-yours)\b/);
}

/**
 * Waits for Make it yours to answer a press. Its words are there before the page's scripts are,
 * and a press before then does nothing; it notes that it opened as soon as its buttons work.
 */
export async function walkthroughWorks(page: Page) {
  await expect.poll(async () => (await page.context().cookies()).some((c) => c.name === "make_it_yours_seen")).toBe(true);
}

/** Make it yours opened by itself, for someone who hasn't had it: closes it. */
export async function closeWalkthrough(page: Page) {
  await expect(page).toHaveURL(/\/make-it-yours/);
  await expect(page.getByText("A few quick ways to make Book Worms yours.")).toBeVisible();
  await walkthroughWorks(page);
  await page.getByRole("button", { name: "Close", exact: true }).click();
  await page.waitForURL("**/home");
}

/** The 6-digit code the local mail catcher (Mailpit) got for this address. */
export async function emailedCode(email: string): Promise<string> {
  const mail = env("MAILPIT_URL");
  let code: string | undefined;
  await expect(async () => {
    const found = (await (await fetch(`${mail}/api/v1/search?query=${encodeURIComponent(`to:${email}`)}`)).json()) as { messages: { ID: string }[] };
    expect(found.messages.length).toBeGreaterThan(0);
    const message = (await (await fetch(`${mail}/api/v1/message/${found.messages[0].ID}`)).json()) as { Text: string };
    code = /\b\d{6}\b/.exec(message.Text)?.[0];
    expect(code).toBeTruthy();
  }).toPass({ timeout: 15_000 });
  return code!;
}

/** Finds a book in the add-a-book search (e2e/outside-world.mjs has the books) and presses its button. */
export async function pickBook(page: Page, title: string, button: string) {
  await page.getByLabel(/Search by title/).fill(title);
  await page.getByRole("listitem").filter({ hasText: title }).getByRole("button", { name: button }).click();
}

export async function addToLibrary(page: Page, title: string) {
  await page.goto("/books/add");
  await pickBook(page, title, "Add");
  await expect(page.getByRole("heading", { level: 1, name: title })).toBeVisible();
}

/**
 * Does something the page shows at once and saves behind it (a switch, a choice, stars, a new
 * order), and waits for the server's answer to it: the next step may be somebody else's page.
 * `waitForLoadState("networkidle")` can't do this: once a page has been quiet, it returns at once.
 * A save with nothing in it ("[]") is a new stamp's card saying it was seen, not what `act` did.
 * `what` tells it from an earlier save that may still be waiting for its turn.
 */
export async function saved(page: Page, act: () => Promise<unknown>, what = /^(?!\[\]$)/) {
  const asked = page.waitForRequest((r) => r.method() === "POST" && "next-action" in r.headers() && what.test(r.postData() ?? ""));
  await act();
  await (await asked).response();
}

/** Where you are on a book's page: "30% read", or "30% Page 96 of 320" once a page is logged (drawn apart, so no space between). */
export function placeInBook(page: Page, percent: number) {
  return page.getByRole("paragraph").filter({ hasText: new RegExp(`^${percent}%\\s*(read|Page \\d+ of \\d+)$`) });
}

/** From a book you're reading in paper: logs a page and waits for the page to say so. */
export async function logPage(page: Page, pageNumber: number, percent: number) {
  await page.getByRole("button", { name: "Log progress" }).click();
  await page.getByRole("radio", { name: "Paper", exact: true }).click();
  await page.getByLabel("Page", { exact: true }).last().fill(String(pageNumber));
  await page.getByRole("button", { name: "Save", exact: true }).click();
  await expect(page.getByText(`Saved: ${percent}%.`)).toBeVisible();
  await expect(placeInBook(page, percent)).toBeVisible();
}

/** The address of your own page, from the You tab. */
export async function yourPage(page: Page): Promise<string> {
  await page.goto("/home");
  return (await page.getByRole("navigation", { name: "Main" }).getByRole("link", { name: "You", exact: true }).getAttribute("href"))!;
}

/** One asks from the other's page, the other says yes. */
export async function befriend(asks: Page, says: Page) {
  await asks.goto(await yourPage(says));
  await asks.getByRole("button", { name: "Add friend" }).click();
  await expect(asks.getByRole("button", { name: "Cancel request" })).toBeVisible();
  await says.goto("/friends");
  await says.getByRole("listitem").filter({ hasText: "Friend request" }).getByRole("button", { name: "Accept" }).click();
  await expect(says.getByText("Friend request")).toHaveCount(0);
}

/** Starts a club and returns its address. */
export async function startClub(page: Page, name: string): Promise<string> {
  await page.goto("/clubs/new");
  await page.getByLabel("Club name").fill(name);
  await page.getByRole("button", { name: "Create club" }).click();
  await expect(page.getByRole("heading", { level: 1, name })).toBeVisible();
  return new URL(page.url()).pathname;
}

/** What a new club reads first. */
export async function chooseBook(page: Page, club: string, title: string) {
  await page.goto(club);
  await page.getByRole("link", { name: "Choose a book" }).click();
  await pickBook(page, title, "Choose for club");
  await page.waitForURL(`**${club}`);
}

/** The second reader joins with a link the owner makes. */
export async function joinByLink(owner: Page, club: string, member: Page) {
  await owner.goto(`${club}/people`);
  await owner.getByRole("button", { name: "New link" }).click();
  const code = await owner.locator("code").innerText();
  await member.goto(`/join/${code}`);
  await member.getByRole("button", { name: "Join club" }).click();
  await member.waitForURL(`**${club}`);
}

export const test = base.extend<{ problems: string[]; visitor: Page; reader: (name: string, options?: ReaderOptions) => Promise<Reader> }>({
  // Every test ends by checking that no page threw, flickered or got a server error.
  problems: async ({}, provide) => {
    const problems: string[] = [];
    await provide(problems);
    expect(problems, "what went wrong on the pages").toEqual([]);
  },
  /** Somebody who isn't signed in. */
  visitor: async ({ browser, problems }, provide) => {
    const page = await openBrowser(browser, problems);
    await provide(page);
    await page.context().close();
  },
  /** A signed-in reader in a browser of their own; ask for as many as the test has people. */
  reader: async ({ browser, problems }, provide) => {
    const pages: Page[] = [];
    await provide(async (name, options) => {
      const page = await openBrowser(browser, problems);
      pages.push(page);
      return makeReader(page, name, options);
    });
    for (const page of pages) await page.context().close();
  },
});

import { befriend, expect, test, yourPage, type Reader } from "./readers";

type Finished = {
  title: string;
  author: string;
  year: number;
  pages: number;
  genre: string;
  /** 1 to 10, half stars. */
  rating: number | null;
  finishedOn: string;
  private?: boolean;
};

/**
 * Puts finished books in a reader's library the way an import leaves them: the books, and a
 * rated, dated copy of each. Typing in six books and their ratings by hand is what
 * reading.spec.ts covers; this page only counts what is there.
 */
async function finished(reader: Reader, books: Finished[]) {
  const api = process.env.NEXT_PUBLIC_SUPABASE_URL!;
  const headers = { apikey: process.env.SUPABASE_SECRET_KEY!, "Content-Type": "application/json", Prefer: "return=representation" };
  const username = reader.email.split("@")[0];
  const [{ id: user }] = (await (await fetch(`${api}/rest/v1/profiles?username=eq.${username}&select=id`, { headers })).json()) as { id: string }[];
  const made = await fetch(`${api}/rest/v1/books`, {
    method: "POST",
    headers,
    body: JSON.stringify(books.map((b) => ({ title: b.title, authors: [b.author], published_year: b.year, page_count: b.pages, subjects: [b.genre] }))),
  });
  expect(made.status, await made.clone().text()).toBe(201);
  const rows = (await made.json()) as { id: string; title: string }[];
  const copies = await fetch(`${api}/rest/v1/user_books`, {
    method: "POST",
    headers,
    body: JSON.stringify(
      books.map((b) => ({
        user_id: user,
        book_id: rows.find((r) => r.title === b.title)!.id,
        status: "finished",
        format: "physical",
        rating: b.rating,
        finished_on: b.finishedOn,
        private: b.private ?? false,
      })),
    ),
  });
  expect(copies.status, await copies.clone().text()).toBe(201);
}

test("your books in numbers: a year and all time, the books behind a number, and what a friend sees", async ({ reader }) => {
  const [sageReader, { page: robin }] = await Promise.all([reader("Sage Tester"), reader("Robin Tester")]);
  const sage = sageReader.page;
  // The year the readers are in (the tests' browsers are in New York).
  const year = Number(new Intl.DateTimeFormat("en-US", { timeZone: "America/New_York", year: "numeric" }).format(new Date()));
  await finished(sageReader, [
    { title: "Glass Harbor", author: "Ada Whitcombe", year: 2021, pages: 320, genre: "fantasy", rating: 10, finishedOn: `${year}-01-01` },
    { title: "The Ninth Lantern", author: "Ada Whitcombe", year: 2018, pages: 410, genre: "fantasy", rating: 8, finishedOn: `${year}-01-01` },
    { title: "Salt and Ember", author: "Ada Whitcombe", year: 2015, pages: 280, genre: "fantasy", rating: 9, finishedOn: `${year}-01-01` },
    { title: "Quiet Orbit", author: "Idris Okonjo", year: 1994, pages: 190, genre: "science-fiction", rating: 6, finishedOn: `${year}-01-01` },
    { title: "A Winter Ledger", author: "Mina Halloran", year: 1962, pages: 640, genre: "mystery", rating: null, finishedOn: `${year - 1}-06-10` },
    { title: "A Private Matter", author: "Tess Varga", year: 2020, pages: 300, genre: "romance", rating: 2, finishedOn: `${year}-01-01`, private: true },
  ]);

  // Your reading leads to it with what you read most.
  await sage.goto("/stats");
  await expect(sage.getByRole("heading", { name: "Your books in numbers" })).toBeVisible();
  await expect(sage.getByText(`You read most in ${year}`)).toBeVisible();
  await expect(sage.getByText("Ada Whitcombe")).toBeVisible();
  await sage.getByRole("link", { name: "Your books in numbers" }).click();
  await sage.waitForURL("**/stats/numbers");
  await expect(sage.getByRole("heading", { level: 1, name: "Your books in numbers" })).toBeVisible();

  // This year: five books, the private one among them, since these are your own.
  const short = sage.getByRole("region", { name: "In short" });
  await expect(short.getByRole("link", { name: "Books finished 5" })).toBeVisible();
  await expect(short.getByText("1,500")).toBeVisible();
  await expect(sage.getByRole("link", { name: /^Fantasy 3 books/ })).toBeVisible();
  await expect(sage.getByRole("list", { name: "Books by rating, half a star to five stars" }).getByRole("link", { name: "5 stars: 1 book", exact: true })).toBeVisible();

  // Highest rated needs three rated books: only fantasy has them.
  const genres = sage.getByRole("group", { name: "Genres by" });
  await genres.getByRole("button", { name: "Highest rated" }).click();
  await expect(genres.getByRole("button", { name: "Highest rated" })).toHaveAttribute("aria-pressed", "true");
  await expect(sage.getByRole("link", { name: /^Fantasy 3 books/ })).toBeVisible();
  await expect(sage.getByRole("link", { name: /^Science fiction/ })).toHaveCount(0);

  // All time adds last year's book, which isn't rated yet.
  await sage.getByRole("navigation", { name: "Which books" }).getByRole("link", { name: "All time" }).click();
  await sage.waitForURL(/scope=all/);
  await expect(short.getByRole("link", { name: "Books finished 6" })).toBeVisible();
  await expect(sage.getByRole("link", { name: /1 book · Rate them/ })).toBeVisible();

  // The books behind a number, best rated first, then by title.
  await sage.getByRole("link", { name: /^Ada Whitcombe 3 books/ }).click();
  await sage.waitForURL(/in=author/);
  await expect(sage.getByRole("heading", { level: 1, name: "Ada Whitcombe, all time" })).toBeVisible();
  const titles = sage.getByRole("main").getByRole("listitem").getByRole("link", { name: /Glass Harbor|The Ninth Lantern|Salt and Ember/ });
  await expect(titles).toHaveText(["Glass Harbor", "Salt and Ember", "The Ninth Lantern"]);
  await sage.getByRole("button", { name: /^Order: Highest rated/ }).click();
  await sage.getByRole("menuitemradio", { name: "Title" }).click();
  await sage.waitForURL(/order=title/);
  await expect(titles).toHaveText(["Glass Harbor", "The Ninth Lantern", "Salt and Ember"]);
  await sage.getByRole("link", { name: /^Back to/ }).click();
  await sage.waitForURL(/\/stats\/numbers\?scope=all/);

  // A friend gets to it from Sage's page, and never sees the private book counted.
  await befriend(robin, sage);
  const sagePage = await yourPage(sage);
  await robin.goto(sagePage);
  await expect(robin.getByText(`Reads most in ${year}`)).toBeVisible();
  await robin.getByRole("link", { name: "Sage's books in numbers" }).click();
  await robin.waitForURL(`**${sagePage}/numbers`);
  await expect(robin.getByRole("heading", { level: 1, name: "Sage's books in numbers" })).toBeVisible();
  const theirs = robin.getByRole("region", { name: "In short" });
  await expect(theirs.getByRole("link", { name: "Books finished 4" })).toBeVisible();
  await expect(robin.getByText("Gives most often")).toBeVisible();
  await expect(robin.getByRole("link", { name: /^Romance/ })).toHaveCount(0);
  await theirs.getByRole("link", { name: "Books finished 4" }).click();
  await robin.waitForURL(/in=all/);
  await expect(robin.getByRole("link", { name: "Quiet Orbit", exact: true })).toBeVisible();
  await expect(robin.getByText("A Private Matter")).toHaveCount(0);

  // The numbers at the top of Sage's page lead to the same books. A private book is in the
  // number, as it has always been, and never on the page behind it.
  for (const [number, scope] of [["6 books read", "all"], ["5 this year", String(year)]]) {
    await robin.goto(sagePage);
    await robin.getByRole("link", { name: number, exact: true }).click();
    await robin.waitForURL(`**${sagePage}/numbers/books?scope=${scope}&in=all`);
    await expect(robin.getByRole("link", { name: "Quiet Orbit", exact: true })).toBeVisible();
    await expect(robin.getByText("A Private Matter")).toHaveCount(0);
  }

  // Somebody who isn't their friend has no such page.
  const stranger = (await reader("Quinn Tester")).page;
  await stranger.goto(`${sagePage}/numbers`);
  await expect(stranger.getByRole("heading", { name: "We can't find that page" })).toBeVisible();
});

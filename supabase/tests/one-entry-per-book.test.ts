import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let connor: string;
let sean: string;
let james: string;

beforeAll(async () => {
  db = await createTestDb();
  connor = await db.createUser("one-connor@example.com");
  sean = await db.createUser("one-sean@example.com");
  james = await db.createUser("one-james@example.com");
});
afterAll(() => db?.close());

interface Book {
  title: string;
  authors?: string[];
  subtitle?: string | null;
  pages?: number | null;
  isbn?: string | null;
  ol?: string | null;
}

/** What the website and the iPhone app both call to add a book. */
async function add(user: string, b: Book): Promise<string> {
  return db.as(user, async (q) => {
    const [row] = await q<{ id: string }>(
      "select public.upsert_book(p_title => $1, p_authors => $2, p_subtitle => $3, p_page_count => $4, p_isbn13 => $5, p_open_library_id => $6) as id",
      [b.title, b.authors ?? [], b.subtitle ?? null, b.pages ?? null, b.isbn ?? null, b.ol ?? null],
    );
    return row.id;
  });
}

/** A row as it was before books were matched by title: straight into the table. */
async function insert(b: Book & { cover?: string; goodreads?: string; series?: string; pagesRaw?: number }): Promise<string> {
  const [row] = await db.admin<{ id: string }>(
    `insert into public.books (title, authors, subtitle, page_count, isbn13, open_library_id, cover_url, goodreads_id, series_name, hardcover_series_id)
     values ($1, $2, $3, $4, $5, $6, $7, $8, $9, case when $9::text is not null then '77' end) returning id`,
    [b.title, b.authors ?? [], b.subtitle ?? null, b.pages ?? null, b.isbn ?? null, b.ol ?? null, b.cover ?? null, b.goodreads ?? null, b.series ?? null],
  );
  return row.id;
}

const join = async (kept: string, joined: string) =>
  (await db.admin<{ ok: boolean }>("select app.join_books($1, $2, 'test') as ok", [kept, joined]))[0].ok;

describe("adding a book somebody already added", () => {
  const same: [string, Book, Book][] = [
    [
      "½ and 1/2, from two Open Library records",
      { title: "The 7 1/2 deaths of Evelyn Hardcastle", authors: ["Stuart Turton"], pages: 480, isbn: "9781541411159", ol: "OL17929039W" },
      { title: "The 7½ Deaths of Evelyn Hardcastle", authors: ["Stuart Turton"], pages: 1, isbn: "9781665253154", ol: "OL31169989W" },
    ],
    [
      "another edition, a page apart",
      { title: "Piranesi", authors: ["Susanna Clarke"], pages: 272, isbn: "9781635575637" },
      { title: "Piranesi", authors: ["Clarke, Susanna"], pages: 273, isbn: "9781526622426" },
    ],
    [
      "an EPUB that only knows its title and author",
      { title: "Project Hail Mary", authors: ["Andy Weir"], pages: 476, ol: "OL21745884W" },
      { title: "Project Hail Mary: A Novel", authors: ["Andy Weir"] },
    ],
    [
      "an author written the other way around",
      { title: "Death's End", authors: ["Cixin Liu"], pages: 600 },
      { title: "Death’s end", authors: ["Liu Cixin", "Ken Liu"], pages: 604 },
    ],
    [
      "a file name for a title",
      { title: "Harry Potter and the Prisoner of Azkaban", authors: ["J.K. Rowling"], pages: 435 },
      { title: "Rowling, J.K - Harry Potter 03 - Harry Potter and the Prisoner of Azkaban", authors: ["J. K. Rowling"] },
    ],
    [
      "an alternate title and an illustrator",
      { title: "The Hobbit", authors: ["J.R.R. Tolkien"], pages: 310 },
      { title: "The Hobbit, or There and Back Again (Middle-earth #0)", authors: ["by J. R. R. Tolkien; illustrations by Alan Lee"], pages: 366 },
    ],
    [
      "a subtitle only one of them has",
      { title: "Sapiens", authors: ["Yuval Noah Harari"], pages: 443 },
      { title: "Sapiens: A Brief History of Humankind", authors: ["Yuval Noah Harari"], pages: 464 },
    ],
  ];
  it.each(same)("finds it: %s", async (_, first, second) => {
    expect(await add(sean, second)).toBe(await add(connor, first));
  });

  const different: [string, Book, Book][] = [
    ["another author's book", { title: "Dark Matter", authors: ["Blake Crouch"], pages: 342 }, { title: "Dark Matter", authors: ["Michelle Paver"], pages: 256 }],
    ["a relative's book", { title: "Dune", authors: ["Frank Herbert"], pages: 600 }, { title: "Dune", authors: ["Brian Herbert"], pages: 600 }],
    ["the graphic novel", { title: "Kindred", authors: ["Octavia E. Butler"], pages: 264 }, { title: "Kindred: A Graphic Novel Adaptation", authors: ["Octavia E. Butler"], pages: 240 }],
    ["the box set", { title: "Red Rising", authors: ["Pierce Brown"], pages: 382 }, { title: "Red Rising (Boxed Set)", authors: ["Pierce Brown"] }],
    ["two subtitles", { title: "Serpentine: Part of Her World", authors: ["P. Pull"], pages: 200 }, { title: "Serpentine: Another Tale", authors: ["P. Pull"], pages: 200 }],
    ["the second in a series", { title: "Dungeon Crawler Carl", authors: ["Matt Dinniman"], pages: 446 }, { title: "Dungeon Crawler Carl: Book 2", authors: ["Matt Dinniman"], pages: 440 }],
    ["two numbers in a series", { title: "Emberlight: Book One", authors: ["A. Writer"], pages: 300 }, { title: "Emberlight: Book Two", authors: ["A. Writer"], pages: 300 }],
    ["the short story it came from", { title: "Flowers for Algernon", authors: ["Daniel Keyes"], pages: 311 }, { title: "Flowers for Algernon", authors: ["Daniel Keyes"], pages: 48 }],
    ["a subtitle and nothing else to go on", { title: "Mistborn", authors: ["Brandon Sanderson"], pages: 541 }, { title: "Mistborn: Secret History", authors: ["Brandon Sanderson"] }],
    ["a name many books share", { title: "Poems", authors: ["Emily Dickinson"], pages: 200 }, { title: "Poems", authors: ["Emily Dickinson"], pages: 210 }],
  ];
  it.each(different)("keeps apart: %s", async (_, first, second) => {
    expect(await add(sean, second)).not.toBe(await add(connor, first));
  });

  it("doesn't guess which subtitle a bare title means when several are known", async () => {
    await insert({ title: "Percy Jackson: The Lightning Thief", authors: ["Rick Riordan"], pages: 377 });
    await insert({ title: "Percy Jackson: The Sea of Monsters", authors: ["Rick Riordan"], pages: 279 });
    const [{ id }] = await db.admin<{ id: string | null }>("select app.find_book('Percy Jackson', null, '{Rick Riordan}', 300) as id");
    expect(id).toBeNull();
  });

  it("never lands a book on a comic of the same name", async () => {
    const [comic] = await db.admin<{ id: string }>(
      "insert into public.books (title, authors, comic_kind, metron_id, page_count) values ('Saga', '{Brian K. Vaughan}', 'collected', '991', 160) returning id",
    );
    expect(await add(connor, { title: "Saga", authors: ["Brian K. Vaughan"], pages: 160 })).not.toBe(comic.id);
  });

  it("keeps the ids of every edition it has met on one entry where there's room", async () => {
    const id = await add(connor, { title: "Circe", authors: ["Madeline Miller"], pages: 393 });
    await add(sean, { title: "Circe", authors: ["Madeline Miller"], pages: 400, isbn: "9780316556347", ol: "OL17767463W" });
    const [row] = await db.admin("select isbn13, open_library_id, page_count from public.books where id = $1", [id]);
    expect(row).toEqual({ isbn13: "9780316556347", open_library_id: "OL17767463W", page_count: 393 });
  });

  it("puts an imported edition on the entry that's here", async () => {
    const id = await add(connor, { title: "The Night Circus", authors: ["Erin Morgenstern"], pages: 387, ol: "OL15942630W" });
    const row = { title: "The Night Circus", authors: ["Erin Morgenstern"], isbn13: "9780307744432", goodreads_id: "9361589", page_count: 516, status: "finished", rating: 9 };
    const saved = await db.as(sean, async (q) => {
      const [{ id: imp }] = await q<{ id: string }>("select public.start_import('goodreads', 'books.csv', 1) as id");
      const [{ r }] = await q<{ r: { book_id: string; result: string } }>("select public.import_book($1, $2) as r", [imp, row]);
      return r;
    });
    expect(saved).toMatchObject({ book_id: id, result: "added" });
  });
});

describe("joining two entries", () => {
  const covers = (n: number) => `https://covers.openlibrary.org/b/id/${n}-L.jpg`;

  it("moves every reader with their rating, progress, format and dates", async () => {
    const kept = await insert({ title: "Joined Up", authors: ["Jo Ner"], pages: 480, ol: "OL901W", cover: covers(1) });
    const other = await insert({ title: "Joined up", authors: ["Jo Ner"], pages: 350, isbn: "9780000000901", goodreads: "901", cover: covers(2), series: "Pairs" });
    await db.as(connor, (q) => q("insert into public.user_books (book_id, status) values ($1, 'want_to_read')", [kept]));
    const entry = await db.as(sean, async (q) => {
      const [row] = await q<{ id: string }>("insert into public.user_books (book_id, status, format) values ($1, 'reading', 'audiobook') returning id", [other]);
      await q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'audiobook', 100)", [row.id]);
      await q("update public.user_books set rating = 10, review = 'Loved it' where id = $1", [row.id]);
      await q("insert into public.quotes (book_id, body, visibility) values ($1, 'A line worth keeping', 'private')", [other]);
      return row.id;
    });
    const at = "2026-02-03T04:05:06Z";
    await db.admin("alter table public.user_books disable trigger user");
    await db.admin("update public.user_books set updated_at = $2, reviewed_at = $2 where id = $1", [entry, at]);
    await db.admin("alter table public.user_books enable trigger user");
    const notes = (await db.admin("select count(*)::int as n from public.notifications"))[0].n;

    expect(await join(kept, other)).toBe(true);

    const [row] = await db.admin("select * from public.user_books where id = $1", [entry]);
    expect(row).toMatchObject({ book_id: kept, status: "finished", format: "audiobook", rating: 10, review: "Loved it" });
    expect(Number(row.progress_percent)).toBe(100);
    expect([row.updated_at.toISOString(), row.reviewed_at.toISOString()]).toEqual(["2026-02-03T04:05:06.000Z", "2026-02-03T04:05:06.000Z"]);
    // They still see the edition they had: its cover and its length.
    expect(row).toMatchObject({ cover_url: covers(2), total_pages: 350 });
    expect((await db.admin("select book_id from public.progress_events where user_book_id = $1", [entry]))[0].book_id).toBe(kept);
    expect((await db.admin("select book_id from public.quotes where user_id = $1", [sean]))[0].book_id).toBe(kept);
    expect((await db.admin("select count(*)::int as n from public.notifications"))[0].n).toBe(notes);
    // The kept entry took what it was missing; the joined one is in no series list.
    const [k] = await db.admin("select isbn13, goodreads_id, open_library_id, series_name, page_count from public.books where id = $1", [kept]);
    expect(k).toEqual({ isbn13: "9780000000901", goodreads_id: "901", open_library_id: "OL901W", series_name: "Pairs", page_count: 480 });
    const [j] = await db.admin("select merged_into, series_name, hardcover_series_id from public.books where id = $1", [other]);
    expect(j).toEqual({ merged_into: kept, series_name: null, hardcover_series_id: null });

    // An app still showing the old entry saves to the kept one.
    await db.as(james, (q) => q("insert into public.user_books (book_id) values ($1)", [other]));
    expect((await db.admin("select book_id from public.user_books where user_id = $1", [james]))[0].book_id).toBe(kept);

    // Taken back: its readers return to it, and it isn't matched again.
    const [{ id: joinId }] = await db.admin<{ id: string }>("select id from app.book_joins where joined_id = $1", [other]);
    await db.admin("select app.unjoin_books($1)", [joinId]);
    expect((await db.admin("select book_id from public.user_books where id = $1", [entry]))[0].book_id).toBe(other);
    expect((await db.admin("select isbn13, series_name, merged_into from public.books where id = $1", [other]))[0]).toEqual({ isbn13: "9780000000901", series_name: "Pairs", merged_into: null });
    await db.admin("select app.join_split_books()");
    expect((await db.admin("select merged_into from public.books where id = $1", [other]))[0].merged_into).toBeNull();
  });

  it("still finds the kept entry by the joined one's own ids", async () => {
    const kept = await insert({ title: "Two Records", authors: ["Al Pha"], pages: 200, isbn: "9780000000911", ol: "OL911W" });
    const other = await insert({ title: "Two Records", authors: ["Al Pha"], pages: 200, isbn: "9780000000912", ol: "OL912W" });
    expect(await join(kept, other)).toBe(true);
    expect(await add(connor, { title: "Whatever", isbn: "9780000000912" })).toBe(kept);
    expect(await add(connor, { title: "Whatever", ol: "OL912W" })).toBe(kept);
  });

  it("leaves a pair alone when a reader has both", async () => {
    const a = await insert({ title: "Both Copies", authors: ["Al Pha"], pages: 200 });
    const b = await insert({ title: "Both Copies", authors: ["Al Pha"], pages: 200 });
    await db.as(connor, (q) => q("insert into public.user_books (book_id) values ($1), ($2)", [a, b]));
    expect(await join(a, b)).toBe(false);
    expect((await db.admin("select count(*)::int as n from public.books where id = any($1) and merged_into is null", [[a, b]]))[0].n).toBe(2);
  });

  it("joins the ones that become recognizable later, onto the entry people have", async () => {
    const empty = await insert({ title: "Late Bloomer", authors: ["Al Pha"], pages: 200 });
    const read = await insert({ title: "Late Bloomer", authors: ["Al Pha"], pages: 210 });
    const elsewhere = await insert({ title: "Late Bloomer", authors: ["Someone Else"], pages: 210 });
    await db.as(sean, (q) => q("insert into public.user_books (book_id) values ($1)", [read]));
    await db.admin("select app.join_split_books()");
    const rows = await db.admin("select id, merged_into from public.books where id = any($1)", [[empty, read, elsewhere]]);
    expect(Object.fromEntries(rows.map((r) => [r.id, r.merged_into]))).toEqual({ [empty]: read, [read]: null, [elsewhere]: null });
  });

  it("is out of readers' reach", async () => {
    const a = await insert({ title: "Hands Off", authors: ["Al Pha"] });
    const b = await insert({ title: "Hands On", authors: ["Al Pha"] });
    await expect(db.as(sean, (q) => q("select app.join_books($1, $2, 'mine')", [a, b]))).rejects.toThrow(/permission denied/);
    await expect(db.as(sean, (q) => q("select * from app.book_joins"))).rejects.toThrow(/permission denied/);
    await expect(db.as(sean, (q) => q("update public.books set merged_into = $1 where id = $2", [a, b]))).rejects.toThrow(/permission denied/);
  });
});

describe("Wrong book on an import", () => {
  it("moves the entry to the book the export named, and only your own entry", async () => {
    const wrong = await add(connor, { title: "Emma", authors: ["Jane Austen"], pages: 474 });
    const entry = await db.as(sean, async (q) => {
      const [{ id: imp }] = await q<{ id: string }>("select public.start_import('goodreads', 'books.csv', 1) as id");
      const row = { title: "Emma", authors: ["Jane Austen"], status: "finished", needs_check: true, original: { title: "Emma", authors: ["Kaoru Mori"], pages: 190 } };
      const [{ r }] = await q<{ r: { user_book_id: string; book_id: string } }>("select public.import_book($1, $2) as r", [imp, row]);
      expect(r.book_id).toBe(wrong);
      return r.user_book_id;
    });
    await expect(db.as(james, (q) => q("select public.use_import_original($1)", [entry]))).rejects.toThrow();
    const [{ ok }] = await db.as(sean, (q) => q<{ ok: boolean }>("select public.use_import_original($1) as ok", [entry]));
    expect(ok).toBe(true);
    const [row] = await db.admin(
      "select b.id, b.title, b.authors, b.page_count, u.needs_check, u.import_original, u.status from public.user_books u join public.books b on b.id = u.book_id where u.id = $1",
      [entry],
    );
    expect(row).toMatchObject({ title: "Emma", authors: ["Kaoru Mori"], page_count: 190, needs_check: false, import_original: null, status: "finished" });
    expect(row.id).not.toBe(wrong);
  });
});

describe("match_books", () => {
  it("tells search which results are already here, by id or by title and author", async () => {
    const id = await add(connor, { title: "Babel", authors: ["R. F. Kuang"], pages: 544, isbn: "9780063021426" });
    const rows = await db.as(sean, (q) =>
      q<{ idx: number; book_id: string }>("select * from public.match_books($1)", [
        JSON.stringify([
          { title: "Not Here", authors: ["Nobody"] },
          { title: "Babel", authors: ["R.F. Kuang"], pages: 560, isbn13: "9780008501853" },
          { title: "?", authors: [], isbn13: "9780063021426" },
        ]),
      ]),
    );
    expect(rows).toEqual([
      { idx: 1, book_id: id },
      { idx: 2, book_id: id },
    ]);
    await expect(db.as(null, (q) => q("select * from public.match_books('[]')"))).rejects.toThrow(/permission denied/);
  });
});

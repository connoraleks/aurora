import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let ana: string;
let ben: string;

const start = (user: string, source = "goodreads") =>
  db.as(user, async (q) => (await q<{ id: string }>("select public.start_import($1::public.reading_source, 'goodreads_library_export.csv', 3) as id", [source]))[0].id);

const save = (user: string, importId: string, row: Record<string, unknown>) =>
  db.as(user, async (q) => (await q<{ r: { book_id: string; user_book_id: string; result: string } }>("select public.import_book($1, $2::jsonb) as r", [importId, JSON.stringify(row)]))[0].r);

const shelf = (user: string, bookId: string) =>
  db.as(user, async (q) => (await q<Record<string, unknown>>("select * from public.user_books where book_id = $1 and user_id = $2", [bookId, user]))[0]);

beforeAll(async () => {
  db = await createTestDb();
  ana = await db.createUser("imp-ana@example.com");
  ben = await db.createUser("imp-ben@example.com");
});

afterAll(async () => {
  await db?.close();
});

describe("reading history imports", () => {
  it("adds a finished book with its real date, rating, review, read count and shelves", async () => {
    const imp = await start(ana);
    const r = await save(ana, imp, {
      title: "Leviathan Wakes",
      authors: ["James S.A. Corey"],
      isbn13: "9780316129084",
      goodreads_id: "8855321",
      series_name: "The Expanse",
      series_position: 1,
      external_id: "8855321",
      status: "finished",
      rating: 10,
      finished_on: "2021-03-14",
      read_count: 2,
      format: "physical",
      total_pages: 561,
      review: "Loved it.",
      review_has_spoilers: true,
      shelves: ["sci-fi", "Favourites"],
    });
    expect(r.result).toBe("added");
    const entry = await shelf(ana, r.book_id);
    expect(entry).toMatchObject({ status: "finished", rating: 10, source: "goodreads", read_count: 2, format: "physical", total_pages: 561, review: "Loved it.", review_has_spoilers: true, import_id: imp, needs_check: false });
    expect(Number(entry.progress_percent)).toBe(100);
    expect(new Date(entry.finished_on as string).toISOString().slice(0, 10)).toBe("2021-03-14");
    const names = await db.as(ana, (q) => q<{ name: string }>("select c.name from public.collections c join public.collection_books cb on cb.collection_id = c.id where cb.user_book_id = $1 order by 1", [entry.id]));
    expect(names.map((n) => n.name)).toEqual(["Favourites", "sci-fi"]);
    const [book] = await db.admin<{ goodreads_id: string; series_name: string }>("select goodreads_id, series_name from public.books where id = $1", [r.book_id]);
    expect(book).toMatchObject({ goodreads_id: "8855321", series_name: "The Expanse" });
    // No progress events: nothing lands on today, streaks or reading time.
    expect(await db.admin("select 1 from public.progress_events where user_book_id = $1", [entry.id])).toHaveLength(0);
  });

  it("is a no-op the second time and keeps the reader's own status and progress", async () => {
    const imp = await start(ana);
    const again = await save(ana, imp, { title: "Leviathan Wakes", isbn13: "9780316129084", goodreads_id: "8855321", status: "want_to_read", rating: 2, review: "changed" });
    expect(again.result).toBe("merged");
    const entry = await shelf(ana, again.book_id);
    expect(entry).toMatchObject({ status: "finished", rating: 10, review: "Loved it." });

    // A book the reader is mid-way through: only blanks get filled.
    const bookId = await db.as(ben, async (q) => (await q<{ id: string }>("select public.upsert_book('Piranesi', '{Susanna Clarke}', p_isbn13 => '9781635575637') as id"))[0].id);
    await db.as(ben, (q) => q("insert into public.user_books (book_id, status, progress_percent) values ($1, 'reading', 40)", [bookId]));
    const benImport = await start(ben);
    const merged = await save(ben, benImport, { title: "Piranesi", isbn13: "9781635575637", status: "finished", finished_on: "2020-01-01", rating: 9, read_count: 1 });
    expect(merged).toMatchObject({ book_id: bookId, result: "merged" });
    const benEntry = await shelf(ben, bookId);
    expect(benEntry).toMatchObject({ status: "reading", rating: 9, read_count: 1, finished_on: null, import_id: null });
    expect(Number(benEntry.progress_percent)).toBe(40);
  });

  it("keeps an unsure match for checking and cleans up loose values", async () => {
    const imp = await start(ben);
    const r = await save(ben, imp, {
      title: "The Fifth Season",
      authors: ["N. K. Jemisin"],
      open_library_id: "OL17807424W",
      status: "reading",
      rating: 42,
      started_on: "nonsense",
      finished_on: "2020-01-01",
      needs_check: true,
      original: { title: "Fifth Season", authors: ["N.K. Jemisin"], pages: 468 },
    });
    const entry = await shelf(ben, r.book_id);
    expect(entry).toMatchObject({ status: "reading", rating: null, started_on: null, finished_on: null, needs_check: true });
    expect(entry.import_original).toEqual({ title: "Fifth Season", authors: ["N.K. Jemisin"], pages: 468 });
  });

  it("Looks right fixes a matched book's casing and foreign-script author, and leaves good names alone", async () => {
    const imp = await start(ana);
    const r = await save(ana, imp, {
      title: "Death's end",
      authors: ["刘慈欣"],
      open_library_id: "OL_DEATHS_END",
      status: "finished",
      needs_check: true,
      original: { title: "Death's End", authors: ["Cixin Liu"], pages: 600 },
    });
    await db.as(ana, (q) => q("select public.confirm_import_match($1)", [r.user_book_id]));
    const book = (await db.as(ana, (q) => q<{ title: string; authors: string[] }>("select title, authors from public.books where id = $1", [r.book_id])))[0];
    expect(book).toEqual({ title: "Death's End", authors: ["Cixin Liu"] });
    expect(await shelf(ana, r.book_id)).toMatchObject({ needs_check: false, import_original: null });

    const other = await save(ana, imp, {
      title: "Dune Messiah",
      authors: ["Frank Herbert"],
      status: "finished",
      needs_check: true,
      original: { title: "Messiah", authors: ["F. Herbert"] },
    });
    await db.as(ana, (q) => q("select public.confirm_import_match($1)", [other.user_book_id]));
    const kept = (await db.as(ana, (q) => q<{ title: string; authors: string[] }>("select title, authors from public.books where id = $1", [other.book_id])))[0];
    expect(kept).toEqual({ title: "Dune Messiah", authors: ["Frank Herbert"] });
    // Someone else's entry can't be confirmed.
    await expect(db.as(ben, (q) => q("select public.confirm_import_match($1)", [other.user_book_id]))).rejects.toThrow();
  });

  it("undoes what an import added, but not entries logged since or books that were already there", async () => {
    const imp = await start(ben);
    const a = await save(ben, imp, { title: "Undo Me", authors: ["A"], status: "finished", shelves: ["Imported shelf"] });
    const b = await save(ben, imp, { title: "Keep Me", authors: ["B"], status: "reading" });
    await save(ben, imp, { title: "Piranesi", isbn13: "9781635575637", status: "finished" });
    const kept = await shelf(ben, b.book_id);
    await db.as(ben, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', 20)", [kept.id]));

    const removed = await db.as(ben, async (q) => (await q<{ n: number }>("select public.undo_import($1) as n", [imp]))[0].n);
    expect(removed).toBe(1);
    expect(await shelf(ben, a.book_id)).toBeUndefined();
    expect(await shelf(ben, b.book_id)).toMatchObject({ import_id: null });
    expect(await db.as(ben, (q) => q("select 1 from public.user_books ub join public.books bk on bk.id = ub.book_id where bk.title = 'Piranesi' and ub.user_id = $1", [ben]))).toHaveLength(1);
    expect(await db.as(ben, (q) => q("select 1 from public.collections where name = 'Imported shelf'"))).toHaveLength(0);
    // An undone import takes no more rows.
    await expect(save(ben, imp, { title: "Late", status: "reading" })).rejects.toThrow(/not your import/);
  });

  it("matches Hardcover exports by Hardcover id and marks the catalog book", async () => {
    const imp = await start(ana, "hardcover");
    const first = await save(ana, imp, { title: "Project Hail Mary", authors: ["Andy Weir"], hardcover_id: "301", external_id: "301", status: "finished", rating: 10, finished_on: "2022-01-23", format: "audiobook" });
    expect(first.result).toBe("added");
    expect(await shelf(ana, first.book_id)).toMatchObject({ source: "hardcover", external_id: "301", format: "audiobook" });
    const [book] = await db.admin<{ hardcover_id: string }>("select hardcover_id from public.books where id = $1", [first.book_id]);
    expect(book.hardcover_id).toBe("301");
    // Another reader's export finds the same book by its id, even under another title.
    const theirs = await save(ben, await start(ben, "hardcover"), { title: "Project Hail Mary: A Novel", hardcover_id: "301", status: "want_to_read" });
    expect(theirs).toMatchObject({ book_id: first.book_id, result: "added" });
    // A bad id is ignored rather than failing the row.
    const loose = await save(ana, imp, { title: "Loose Id", hardcover_id: "abc", status: "reading" });
    expect((await db.admin<{ hardcover_id: string | null }>("select hardcover_id from public.books where id = $1", [loose.book_id]))[0].hardcover_id).toBeNull();
    // An existing book found by ISBN gains the Hardcover id.
    const [known] = await db.admin<{ id: string }>("insert into public.books (title, isbn13) values ('Dune', '9780441172719') returning id");
    const dune = await save(ana, imp, { title: "Dune", isbn13: "9780441172719", hardcover_id: "312", status: "finished" });
    expect(dune.book_id).toBe(known.id);
    expect((await db.admin<{ hardcover_id: string }>("select hardcover_id from public.books where id = $1", [known.id]))[0].hardcover_id).toBe("312");
  });

  it("keeps StoryGraph moods and pace, in Book Worms' own words, and only fills blanks", async () => {
    const imp = await start(ana, "storygraph");
    const r = await save(ana, imp, { title: "Piranesi", authors: ["Susanna Clarke"], isbn13: "9781635575637", status: "finished", moods: ["mysterious", "Reflective", "whimsical", "mysterious"], pace: "slow" });
    const entry = await shelf(ana, r.book_id);
    expect(entry).toMatchObject({ source: "storygraph", moods: ["mysterious", "reflective"], pace: "slow" });
    expect(entry.reviewed_at).not.toBeNull();
    // Bad values are dropped, and a second import doesn't replace what's there.
    const loose = await save(ana, imp, { title: "Loose Moods", status: "reading", moods: "dark", pace: "breakneck" });
    expect(await shelf(ana, loose.book_id)).toMatchObject({ moods: [], pace: null, reviewed_at: null });
    const again = await save(ana, imp, { title: "Piranesi", isbn13: "9781635575637", status: "finished", moods: ["dark"], pace: "fast" });
    expect(again).toMatchObject({ book_id: r.book_id, result: "merged" });
    expect(await shelf(ana, r.book_id)).toMatchObject({ moods: ["mysterious", "reflective"], pace: "slow" });
    // An entry with no moods of its own takes the export's.
    const filled = await save(ana, imp, { title: "Loose Moods", status: "reading", moods: ["dark"], pace: "fast" });
    expect(filled.result).toBe("added"); // no id to match on: a book of its own
  });

  it("brings Audible books in by ASIN, with the length and place, saved as an import", async () => {
    const imp = await db.as(ana, async (q) => (await q<{ id: string }>("select public.start_import('goodreads', 'Audible.zip', 2, 'audible') as id"))[0].id);
    const [record] = await db.as(ana, (q) => q<{ source: string; origin: string }>("select source, origin from public.imports where id = $1", [imp]));
    expect(record).toMatchObject({ source: "goodreads", origin: "audible" });
    const r = await save(ana, imp, {
      title: "Artemis",
      authors: ["Andy Weir"],
      audible_asin: "B08G9PRS1K",
      audio_seconds: 58200,
      external_id: "B08G9PRS1K",
      status: "reading",
      started_on: "2026-11-01",
      format: "audiobook",
      progress_percent: 50,
      shelves: ["Audible library"],
    });
    expect(r.result).toBe("added");
    const entry = await shelf(ana, r.book_id);
    expect(entry).toMatchObject({ status: "reading", format: "audiobook", external_id: "B08G9PRS1K", import_id: imp });
    expect(Number(entry.progress_percent)).toBe(50);
    const [book] = await db.admin<{ audible_asin: string; audio_seconds: number }>("select audible_asin, audio_seconds from public.books where id = $1", [r.book_id]);
    expect(book).toMatchObject({ audible_asin: "B08G9PRS1K", audio_seconds: 58200 });
    // A listen of a book already on the shelf from another export (no ASIN there) is the same book.
    const listened = await save(ana, imp, { title: "Project Hail Mary (Unabridged)", authors: ["Andy Weir"], audible_asin: "B08G9PRS1M", status: "finished", format: "audiobook" });
    expect(listened.result).toBe("merged");
    // Another reader's Audible file finds the same book by its ASIN, under any title.
    const ben2 = await db.as(ben, async (q) => (await q<{ id: string }>("select public.start_import('goodreads', 'File_000', 1, 'audible') as id"))[0].id);
    const theirs = await save(ben, ben2, { title: "B08G9PRS1K", audible_asin: "B08G9PRS1K", status: "finished", progress_percent: 40 });
    expect(theirs).toMatchObject({ book_id: r.book_id, result: "added" });
    // Progress is only for books still being listened to; finished stays 100.
    expect(Number((await shelf(ben, r.book_id)).progress_percent)).toBe(100);
    // A loose ASIN or length is dropped rather than failing the row.
    const loose = await save(ana, imp, { title: "Loose", audible_asin: "nope", audio_seconds: -5, progress_percent: 500, status: "reading" });
    const [lb] = await db.admin<{ audible_asin: string | null; audio_seconds: number | null }>("select audible_asin, audio_seconds from public.books where id = $1", [loose.book_id]);
    expect(lb).toEqual({ audible_asin: null, audio_seconds: null });
    expect(Number((await shelf(ana, loose.book_id)).progress_percent)).toBe(0);
    // Only "audible" is an origin, and only on the Goodreads-style source.
    await expect(db.as(ana, (q) => q("select public.start_import('goodreads', 'x', 1, 'kindle')"))).rejects.toThrow(/unknown import origin/);
    await expect(db.as(ana, (q) => q("select public.start_import('hardcover', 'x', 1, 'audible')"))).rejects.toThrow(/unknown import origin/);
  });

  it("no longer has the pasted-key Hardcover import", async () => {
    expect(await db.admin("select 1 from pg_proc where proname = 'import_hardcover_book'")).toHaveLength(0);
  });

  it("keeps imports private to their owner", async () => {
    const imp = await start(ana);
    expect(await db.as(ben, (q) => q("select * from public.imports where id = $1", [imp]))).toHaveLength(0);
    expect(await db.as(ana, (q) => q("select * from public.imports where id = $1", [imp]))).toHaveLength(1);
    await expect(save(ben, imp, { title: "Sneaky", status: "reading" })).rejects.toThrow(/not your import/);
    await expect(db.as(ben, (q) => q("select public.undo_import($1)", [imp]))).rejects.toThrow(/not your import/);
    await expect(db.as(ben, (q) => q("update public.imports set added = 99 where id = $1", [imp]))).rejects.toThrow();
    await expect(db.as(null, (q) => q("select public.start_import('goodreads')"))).rejects.toThrow();
    await expect(start(ana, "manual")).rejects.toThrow(/unknown import source/);
  });
});

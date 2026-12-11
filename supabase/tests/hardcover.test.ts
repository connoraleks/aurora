import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let ana: string;
let ben: string;

const IMPORT = `select public.import_hardcover_book(
  p_hardcover_id => $1, p_title => $2, p_authors => $3, p_isbn13 => $4,
  p_series_id => $5, p_series_name => $6, p_series_slug => $7, p_series_position => $8, p_series_count => $9,
  p_status => $10::public.shelf_status, p_rating => $11::smallint, p_started_on => $12::date, p_finished_on => $13::date,
  p_user_book_id => $14
) as id`;

type Args = [string, string, string[], string | null, string | null, string | null, string | null, number | null, number | null, string | null, number | null, string | null, string | null, string | null];

const run = (user: string, args: Args) => db.as(user, async (q) => (await q<{ id: string }>(IMPORT, args))[0].id);

beforeAll(async () => {
  db = await createTestDb();
  ana = await db.createUser("hc-ana@example.com");
  ben = await db.createUser("hc-ben@example.com");
});

afterAll(async () => {
  await db?.close();
});

describe("Hardcover import", () => {
  it("adds the book with its series and shelves it with the past finish date", async () => {
    const id = await run(ana, ["123", "A Study in Scarlet", ["Arthur Conan Doyle"], "9780140439083", "77", "Sherlock Holmes", "sherlock-holmes", 1, 9, "finished", 8, "2019-02-01", "2019-03-01", "555"]);
    const [book] = await db.admin<{ series_name: string; series_position: string; series_count: number; hardcover_id: string }>(
      "select * from public.books where id = $1",
      [id],
    );
    expect(book).toMatchObject({ series_name: "Sherlock Holmes", series_count: 9, hardcover_id: "123" });
    expect(Number(book.series_position)).toBe(1);
    const [shelf] = await db.as(ana, (q) =>
      q<{ status: string; rating: number; finished_on: Date; source: string; progress_percent: string }>(
        "select status, rating, finished_on, source, progress_percent from public.user_books where book_id = $1",
        [id],
      ),
    );
    expect(shelf).toMatchObject({ status: "finished", rating: 8, source: "hardcover" });
    expect(Number(shelf.progress_percent)).toBe(100);
    expect(new Date(shelf.finished_on).getUTCFullYear()).toBe(2019);
  });

  it("keeps a finished book without a date out of every year", async () => {
    const id = await run(ana, ["124", "The Sign of the Four", ["Arthur Conan Doyle"], null, null, null, null, null, null, "finished", null, null, null, null]);
    const [shelf] = await db.as(ana, (q) => q<{ finished_on: Date | null }>("select finished_on from public.user_books where book_id = $1", [id]));
    expect(shelf.finished_on).toBeNull();
  });

  it("matches existing books by ISBN and never overwrites the reader's own shelf", async () => {
    const existing = await db.as(ben, async (q) =>
      (await q<{ id: string }>("select public.upsert_book('Piranesi', '{Susanna Clarke}', p_isbn13 => '9781635575637') as id"))[0].id,
    );
    await db.as(ben, (q) => q("insert into public.user_books (book_id, status, progress_percent) values ($1, 'reading', 40)", [existing]));
    const id = await run(ben, ["900", "Piranesi", ["Susanna Clarke"], "9781635575637", null, null, null, null, null, "want_to_read", 9, null, null, "1"]);
    expect(id).toBe(existing);
    const [shelf] = await db.as(ben, (q) => q<{ status: string; rating: number }>("select status, rating from public.user_books where book_id = $1", [id]));
    expect(shelf).toMatchObject({ status: "reading", rating: 9 });
    const [book] = await db.admin<{ hardcover_id: string }>("select hardcover_id from public.books where id = $1", [id]);
    expect(book.hardcover_id).toBe("900");
  });

  it("rejects bad ids and doesn't let a second import change filled-in series", async () => {
    await expect(run(ana, ["abc", "X", [], null, null, null, null, null, null, null, null, null, null, null])).rejects.toThrow();
    const id = await run(ben, ["123", "A Study in Scarlet", [], null, "1", "Wrong Series", "wrong", 4, 2, null, null, null, null, null]);
    const [book] = await db.admin<{ series_name: string }>("select series_name from public.books where id = $1", [id]);
    expect(book.series_name).toBe("Sherlock Holmes");
    expect(await db.as(ben, (q) => q("select * from public.user_books where book_id = $1", [id]))).toHaveLength(0);
  });
});

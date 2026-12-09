import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let other: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("reader@example.com");
  other = await db.createUser("other@example.com");
});

afterAll(async () => {
  await db?.close();
});

const upsert = (user: string | null, args: unknown[]) =>
  db.as(user, async (q) => {
    const [row] = await q<{ id: string }>(
      "select public.upsert_book($1, $2, $3, $4, $5, $6, $7, $8, $9) as id",
      args,
    );
    return row.id;
  });

describe("upsert_book", () => {
  it("re-uses a book matched by any identifier and fills its gaps", async () => {
    const first = await upsert(reader, ["Piranesi", ["Susanna Clarke"], null, null, 2020, null, null, "OL1W", null]);
    // Same work from Google Books, now with an ISBN and page count.
    const second = await upsert(other, ["Piranesi", ["Susanna Clarke"], null, "https://x.test/c.jpg", 2020, 272, "9780306406157", "OL1W", "g1"]);
    expect(second).toBe(first);
    const third = await upsert(other, ["Piranesi (UK)", [], null, null, null, null, "9780306406157", null, null]);
    expect(third).toBe(first);

    const [book] = await db.admin("select title, page_count, isbn13, google_books_id, cover_url from public.books where id = $1", [first]);
    expect(book).toEqual({
      title: "Piranesi",
      page_count: 272,
      isbn13: "9780306406157",
      google_books_id: "g1",
      cover_url: "https://x.test/c.jpg",
    });
  });

  it("creates a new book when nothing matches, and refuses signed-out callers", async () => {
    const id = await upsert(reader, ["A Manual Entry", ["Me"], null, null, null, 120, null, null, null]);
    const again = await upsert(reader, ["A Manual Entry", ["Me"], null, null, null, 120, null, null, null]);
    // Without identifiers there is nothing safe to match on, so each manual add is its own row.
    expect(again).not.toBe(id);
    await expect(upsert(null, ["Nope", [], null, null, null, null, null, null, null])).rejects.toThrow();
  });
});

describe("progress logging", () => {
  it("moves the shelf along and keeps history", async () => {
    const bookId = await upsert(reader, ["Logging Test", [], null, null, null, 200, null, "OL2W", null]);
    const shelfId = await db.as(reader, async (q) => {
      const [row] = await q<{ id: string }>(
        "insert into public.user_books (book_id, status, format, total_pages) values ($1, 'want_to_read', 'physical', 200) returning id",
        [bookId],
      );
      await q("insert into public.progress_events (user_book_id, format, percent, page) values ($1, 'physical', 25, 50)", [row.id]);
      return row.id;
    });
    let [shelf] = await db.admin("select status, progress_percent::float as p, started_on from public.user_books where id = $1", [shelfId]);
    expect(shelf).toMatchObject({ status: "reading", p: 25 });
    expect(shelf.started_on).not.toBeNull();

    await db.as(reader, (q) =>
      q("insert into public.progress_events (user_book_id, format, percent, page) values ($1, 'physical', 100, 200)", [shelfId]),
    );
    [shelf] = await db.admin("select status, finished_on from public.user_books where id = $1", [shelfId]);
    expect(shelf.status).toBe("finished");
    expect(shelf.finished_on).not.toBeNull();

    // Nobody else can log against your shelf.
    await expect(
      db.as(other, (q) =>
        q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 10)", [shelfId]),
      ),
    ).rejects.toThrow();
  });
});

describe("undoing progress", () => {
  it("falls back to the previous entry", async () => {
    const bookId = await upsert(reader, ["Undo Test", [], null, null, null, 100, null, "OL3W", null]);
    const shelfId = await db.as(reader, async (q) => {
      const [row] = await q<{ id: string }>("insert into public.user_books (book_id) values ($1) returning id", [bookId]);
      await q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 30)", [row.id]);
      await q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 100)", [row.id]);
      return row.id;
    });
    await db.as(reader, (q) =>
      q("delete from public.progress_events where user_book_id = $1 and percent = 100", [shelfId]),
    );
    const [shelf] = await db.admin("select status, progress_percent::float as p, finished_on from public.user_books where id = $1", [shelfId]);
    expect(shelf).toEqual({ status: "reading", p: 30, finished_on: null });
  });
});

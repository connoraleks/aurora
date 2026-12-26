import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type Query, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;

const BOOK = "urn:uuid:piranesi-epub";

interface Place {
  user_id: string;
  book_key: string;
  chapter_index: number | null;
  char_offset: number | null;
  page: number | null;
  percent: string;
  synced_at: Date;
}

/** What the phone sends: insert, or update the row for this book. */
function save(q: Query, place: Record<string, unknown>) {
  const row = { book_key: BOOK, chapter_index: 0, char_offset: 0, percent: 0, ...place };
  const columns = Object.keys(row);
  const updates = columns.filter((c) => c !== "book_key").map((c) => `${c} = excluded.${c}`).join(", ");
  return q(
    `insert into public.reading_places (${columns.join(", ")}) values (${columns.map((_, i) => `$${i + 1}`).join(", ")})
     on conflict (user_id, book_key) do update set ${updates}`,
    Object.values(row),
  );
}

const mine = (viewer: string | null) => db.as(viewer, (q) => q<Place>("select * from public.reading_places order by book_key"));

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("place-reader@example.com");
  friend = await db.createUser("place-friend@example.com");
  // Friends, so anything a friend could see is on the table.
  await db.as(reader, (q) => q("insert into public.friendships (addressee_id) values ($1)", [friend]));
  await db.as(friend, (q) => q("update public.friendships set status = 'accepted' where addressee_id = $1", [friend]));
});

afterAll(async () => {
  await db?.close();
});

describe("your exact place on every device", () => {
  it("keeps one place for each book file, the one read last", async () => {
    await db.as(reader, (q) => save(q, { chapter_index: 4, char_offset: 1200, percent: 31.25, updated_at: "2026-12-20T10:00:00Z" }));
    await db.as(reader, (q) => save(q, { chapter_index: 5, char_offset: 80, percent: 36, updated_at: "2026-12-20T11:00:00Z" }));
    expect(await mine(reader)).toMatchObject([{ user_id: reader, chapter_index: 5, char_offset: 80, percent: "36.00" }]);
  });

  it("skips a place that was read earlier but arrives later", async () => {
    await db.as(reader, (q) => save(q, { chapter_index: 1, char_offset: 0, percent: 5, updated_at: "2026-12-20T10:30:00Z" }));
    expect((await mine(reader))[0]).toMatchObject({ chapter_index: 5 });
  });

  it("follows the reader back when they read an earlier part again", async () => {
    await db.as(reader, (q) => save(q, { chapter_index: 2, char_offset: 10, percent: 12, updated_at: "2026-12-20T12:00:00Z" }));
    expect((await mine(reader))[0]).toMatchObject({ chapter_index: 2, percent: "12.00" });
  });

  it("holds a comic's page, and never half a place", async () => {
    await db.as(reader, (q) => save(q, { book_key: "comic:100-24", chapter_index: null, char_offset: null, page: 11, percent: 50 }));
    expect((await mine(reader)).find((p) => p.book_key === "comic:100-24")?.page).toBe(11);
    for (const broken of [
      { chapter_index: null, char_offset: null },
      { chapter_index: 3, char_offset: null },
      { chapter_index: 3, char_offset: 5, page: 2 },
      { chapter_index: -1 },
      { chapter_index: null, char_offset: null, page: -1 },
      { percent: 101 },
    ]) {
      await expect(db.as(reader, (q) => save(q, { book_key: "broken", ...broken }))).rejects.toThrow(/check constraint/);
    }
  });

  it("doesn't let a fast clock pin a place forever", async () => {
    await db.as(reader, (q) => save(q, { book_key: "fast-clock", percent: 10, updated_at: "2099-01-01T00:00:00Z" }));
    await db.as(reader, (q) => save(q, { book_key: "fast-clock", percent: 20, updated_at: new Date(Date.now() + 1000).toISOString() }));
    expect((await mine(reader)).find((p) => p.book_key === "fast-clock")?.percent).toBe("20.00");
  });

  it("is the reader's alone: a friend, a stranger and a signed-out visitor see nothing", async () => {
    expect(await mine(friend)).toEqual([]);
    await expect(mine(null)).rejects.toThrow(/permission denied/);
    await expect(db.as(friend, (q) => save(q, { user_id: reader, percent: 99 }))).rejects.toThrow(/row-level security/);
    await db.as(friend, (q) => q("update public.reading_places set percent = 99 where user_id = $1", [reader]));
    expect((await mine(reader)).every((p) => p.percent !== "99.00")).toBe(true);
  });

  it("can't be deleted or handed to another book or reader", async () => {
    await expect(db.as(reader, (q) => q("delete from public.reading_places"))).rejects.toThrow(/permission denied/);
    await expect(db.as(reader, (q) => q("update public.reading_places set book_key = 'other' where book_key = $1", [BOOK]))).rejects.toThrow(/cannot move a place/);
  });

  it("never moves the shelf, so clubs and spoiler gates don't follow it", async () => {
    const [book] = await db.admin<{ id: string }>("insert into public.books (title, authors) values ('Piranesi', '{Susanna Clarke}') returning id");
    const [copy] = await db.as(reader, (q) => q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [book.id]));
    await db.as(reader, (q) => save(q, { percent: 90, updated_at: new Date().toISOString() }));
    const rows = await db.as(reader, (q) => q("select 1 from public.progress_events where user_book_id = $1", [copy.id]));
    expect(rows).toEqual([]);
  });

  it("goes with the account", async () => {
    const leaving = await db.createUser("place-leaving@example.com");
    await db.as(leaving, (q) => save(q, { percent: 5 }));
    await db.as(leaving, (q) => q("select public.delete_my_account()"));
    expect(await db.admin("select 1 from public.reading_places where user_id = $1", [leaving])).toEqual([]);
  });
});

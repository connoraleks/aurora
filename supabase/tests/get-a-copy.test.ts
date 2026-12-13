import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let me: string;
let other: string;

interface Sources {
  publishers: string[];
  gutenberg_id: string | null;
  standard_ebooks_id: string | null;
  librivox_id: string | null;
  sources_checked_at: string | null;
}

async function book(title: string) {
  const [row] = await db.admin<{ id: string }>(
    "insert into public.books (title, authors) values ($1, '{A Writer}') returning id",
    [title],
  );
  return row.id;
}

const save = (user: string, bookId: string, publishers: string[] | null, gutenberg: string | null, se: string | null, librivox: string | null) =>
  db.as(user, (q) => q("select public.set_book_sources($1, $2, $3, $4, $5)", [bookId, publishers, gutenberg, se, librivox]));

async function sources(bookId: string) {
  const [row] = await db.admin<Sources>(
    "select publishers, gutenberg_id, standard_ebooks_id, librivox_id, sources_checked_at from public.books where id = $1",
    [bookId],
  );
  return row;
}

beforeAll(async () => {
  db = await createTestDb();
  me = await db.createUser("copy-me@example.com");
  other = await db.createUser("copy-other@example.com");
});

afterAll(async () => {
  await db?.close();
});

describe("set_book_sources", () => {
  it("saves where a book can be found, once", async () => {
    const b = await book("Pride and Prejudice");
    await save(me, b, ["Standard Ebooks"], "1342", "jane-austen/pride-and-prejudice", "253");
    let row = await sources(b);
    expect(row).toMatchObject({
      publishers: ["Standard Ebooks"],
      gutenberg_id: "1342",
      standard_ebooks_id: "jane-austen/pride-and-prejudice",
      librivox_id: "253",
    });
    expect(row.sources_checked_at).not.toBeNull();

    await save(other, b, ["Someone Else"], "999", "evil/book", "1");
    row = await sources(b);
    expect(row.gutenberg_id).toBe("1342");
    expect(row.standard_ebooks_id).toBe("jane-austen/pride-and-prejudice");
    expect(row.publishers).toEqual(["Standard Ebooks"]);
  });

  it("drops anything that isn't shaped like an id, and remembers it looked", async () => {
    const b = await book("Odd Ids");
    await save(me, b, null, "../etc/passwd", "https://evil.example/x.epub", "orgullo-y-prejuicio");
    const row = await sources(b);
    expect(row).toMatchObject({ publishers: [], gutenberg_id: null, standard_ebooks_id: null, librivox_id: null });
    expect(row.sources_checked_at).not.toBeNull();

    const c = await book("More Odd Ids");
    await save(me, c, [], "0", "Jane-Austen/Emma", "12345678901");
    expect(await sources(c)).toMatchObject({ gutenberg_id: null, standard_ebooks_id: null, librivox_id: null });
  });

  it("tidies the publisher list: trimmed, no repeats, no blanks, at most 40", async () => {
    const b = await book("Many Publishers");
    const many = ["  Tor  ", "Tor", "", "   ", ...Array.from({ length: 60 }, (_, i) => `Press ${i}`), "x".repeat(300)];
    await save(me, b, many, null, null, null);
    const row = await sources(b);
    expect(row.publishers).toHaveLength(40);
    expect(row.publishers.slice(0, 3)).toEqual(["Tor", "Press 0", "Press 1"]);

    const c = await book("Long Publisher");
    await save(me, c, ["x".repeat(300)], null, null, null);
    expect((await sources(c)).publishers[0]).toHaveLength(120);
  });

  it("is not for signed-out callers, and readers can't write the columns directly", async () => {
    const b = await book("Locked");
    await expect(db.as(null, (q) => q("select public.set_book_sources($1, '{}', '1', null, null)", [b]))).rejects.toThrow();
    await expect(db.as(me, (q) => q("update public.books set gutenberg_id = '5' where id = $1", [b]))).rejects.toThrow();
    expect((await sources(b)).sources_checked_at).toBeNull();
  });
});

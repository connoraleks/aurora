import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("format-reader@example.com");
});

afterAll(async () => {
  await db?.close();
});

let books = 0;
async function shelve(format: string | null = null, status = "reading"): Promise<string> {
  const [book] = await db.admin<{ id: string }>("insert into public.books (title) values ($1) returning id", [`Book ${(books += 1)}`]);
  const [copy] = await db.as(reader, (q) =>
    q<{ id: string }>("insert into public.user_books (book_id, status, format) values ($1, $2, $3) returning id", [book.id, status, format]),
  );
  return copy.id;
}

const log = (copy: string, format: string, percent: number, source = "manual", readAlong = false) =>
  db.as(reader, (q) =>
    q("insert into public.progress_events (user_book_id, format, percent, source, read_along) values ($1, $2, $3, $4, $5)", [copy, format, percent, source, readAlong]),
  );

const copyOf = async (id: string) =>
  (await db.admin<{ format: string | null; status: string; updated_at: string }>("select format, status, updated_at::text from public.user_books where id = $1", [id]))[0];

describe("a book's format", () => {
  it("isn't guessed from an entry nobody gave a format", async () => {
    const copy = await shelve();
    await log(copy, "physical", 30);
    await log(copy, "physical", 100);
    expect(await copyOf(copy)).toMatchObject({ status: "finished", format: null });
  });

  it("comes from an entry that says ebook or audiobook, which nothing fills in", async () => {
    const copy = await shelve();
    await log(copy, "audiobook", 30);
    await log(copy, "ebook", 40);
    expect((await copyOf(copy)).format).toBe("audiobook");
  });

  it("comes from reading it in the app, over what it was marked with on the way in", async () => {
    const unsaid = await shelve();
    await log(unsaid, "ebook", 5, "in_app");
    expect((await copyOf(unsaid)).format).toBe("ebook");

    const imported = await shelve("physical", "want_to_read");
    await log(imported, "audiobook", 5, "in_app");
    expect((await copyOf(imported)).format).toBe("audiobook");
  });

  it("stays what the reader picked once they've started", async () => {
    const copy = await shelve();
    await log(copy, "ebook", 5, "in_app");
    await db.as(reader, (q) => q("update public.user_books set format = 'physical' where id = $1", [copy]));
    await log(copy, "ebook", 9, "in_app");
    expect((await copyOf(copy)).format).toBe("physical");
  });

  it("can be set, or taken off, without counting as an update to the book", async () => {
    const copy = await shelve("physical", "want_to_read");
    const before = (await copyOf(copy)).updated_at;
    await db.as(reader, (q) => q("update public.user_books set format = null where id = $1", [copy]));
    expect(await copyOf(copy)).toMatchObject({ format: null, updated_at: before });
    await db.as(reader, (q) => q("update public.user_books set format = 'audiobook' where id = $1", [copy]));
    expect(await copyOf(copy)).toMatchObject({ format: "audiobook", updated_at: before });
  });
});

describe("read_along", () => {
  it("comes back with a finish that's undone and done again", async () => {
    const copy = await shelve();
    await log(copy, "ebook", 40, "in_app", true);
    await log(copy, "ebook", 100, "in_app", true);
    const [{ point }] = await db.as(reader, (q) => q<{ point: unknown }>("select public.shelf_undo_point($1) as point", [copy]));
    await db.as(reader, (q) => q("update public.user_books set status = 'reading' where id = $1", [copy]));
    await db.as(reader, (q) => q("select public.undo_shelf_move($1, $2)", [copy, JSON.stringify(point)]));
    const events = await db.admin("select percent::float as percent, read_along from public.progress_events where user_book_id = $1 order by created_at", [copy]);
    expect(events).toEqual([
      { percent: 40, read_along: true },
      { percent: 100, read_along: true },
    ]);
  });
});

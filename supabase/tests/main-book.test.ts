import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// Home's main book: user_books.last_active_at moves when you read in the app, log or start a
// book or drag it to the front of Reading now, and not for imports or other rearranging
// (migrations 20270110000300_main_book.sql, 20270110000500_main_book_drag.sql).
let db: TestDb;
let ana: string;

beforeAll(async () => {
  db = await createTestDb();
  ana = await db.createUser("main-ana@example.com");
});

afterAll(async () => {
  await db?.close();
});

async function shelve(title: string, status = "reading") {
  return db.as(ana, async (q) => {
    const [{ id: bookId }] = await q<{ id: string }>("select public.upsert_book($1) as id", [title]);
    const [{ id }] = await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, $2) returning id", [bookId, status]);
    return { id, bookId };
  });
}

const row = async (id: string) =>
  (await db.admin<{ last_active_at: Date | null; updated_at: Date }>("select last_active_at, updated_at from public.user_books where id = $1", [id]))[0];

/** Pretend the shelf row was last touched an hour ago, so a change is visible. */
const age = (id: string) =>
  db.admin("update public.user_books set last_active_at = now() - interval '1 hour', updated_at = now() - interval '1 hour' where id = $1", [id]);

describe("main book", () => {
  it("counts adding a book as Reading, not as Want to read", async () => {
    const reading = await shelve("Main Reading");
    const later = await shelve("Main Later", "want_to_read");
    expect((await row(reading.id)).last_active_at).not.toBeNull();
    expect((await row(later.id)).last_active_at).toBeNull();

    // Moving it to Reading counts.
    await db.as(ana, (q) => q("update public.user_books set status = 'reading' where id = $1", [later.id]));
    expect((await row(later.id)).last_active_at).not.toBeNull();
  });

  it("counts your own logs, not imported ones", async () => {
    const book = await shelve("Main Logged");
    await age(book.id);
    const before = (await row(book.id)).last_active_at!;
    await db.as(ana, (q) => q("insert into public.progress_events (user_book_id, format, percent, source) values ($1, 'ebook', 10, 'goodreads')", [book.id]));
    expect((await row(book.id)).last_active_at).toEqual(before);
    await db.as(ana, (q) => q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', 20)", [book.id]));
    expect((await row(book.id)).last_active_at!.getTime()).toBeGreaterThan(before.getTime());
  });

  it("counts opening it in the reader, without touching updated_at", async () => {
    const book = await shelve("Main Opened");
    await age(book.id);
    const before = await row(book.id);
    await db.as(ana, (q) => q("select public.set_reading_now($1)", [book.bookId]));
    const after = await row(book.id);
    expect(after.last_active_at!.getTime()).toBeGreaterThan(before.last_active_at!.getTime());
    expect(after.updated_at).toEqual(before.updated_at);
  });

  it("doesn't count opening it while Show when I'm reading is off", async () => {
    const book = await shelve("Main Hidden");
    await age(book.id);
    const before = (await row(book.id)).last_active_at;
    await db.as(ana, (q) =>
      q("insert into public.user_settings (show_reading_now) values (false) on conflict (user_id) do update set show_reading_now = false"),
    );
    await db.as(ana, (q) => q("select public.set_reading_now($1)", [book.bookId]));
    expect((await row(book.id)).last_active_at).toEqual(before);
    await db.as(ana, (q) => q("update public.user_settings set show_reading_now = true"));
  });

  it("counts dragging a Reading book to the front of the Library, not other rearranging", async () => {
    const a = await shelve("Main Arranged A");
    const b = await shelve("Main Arranged B");
    const c = await shelve("Main Arranged C");
    for (const x of [a, b, c]) await age(x.id);
    await db.as(ana, (q) => q("select public.reorder_library($1::uuid[])", [[a.id, b.id, c.id]]));
    const before = (await row(c.id)).last_active_at!;
    const aBefore = (await row(a.id)).last_active_at;

    // A stays first: nothing counts.
    await db.as(ana, (q) => q("select public.reorder_library($1::uuid[])", [[a.id, c.id, b.id]]));
    expect((await row(c.id)).last_active_at).toEqual(before);
    expect((await row(a.id)).last_active_at).toEqual(aBefore);

    // C to the front: C is now the one you were last in, and updated_at stays put.
    const updated = (await row(c.id)).updated_at;
    await db.as(ana, (q) => q("select public.reorder_library($1::uuid[])", [[c.id, a.id, b.id]]));
    expect((await row(c.id)).last_active_at!.getTime()).toBeGreaterThan(before.getTime());
    expect((await row(c.id)).updated_at).toEqual(updated);
    expect((await row(a.id)).last_active_at).toEqual(aBefore);
  });

  it("doesn't count the front of a Want to read section", async () => {
    const a = await shelve("Main Later A", "want_to_read");
    const b = await shelve("Main Later B", "want_to_read");
    await db.as(ana, (q) => q("select public.reorder_library($1::uuid[])", [[a.id, b.id]]));
    await db.as(ana, (q) => q("select public.reorder_library($1::uuid[])", [[b.id, a.id]]));
    expect((await row(b.id)).last_active_at).toBeNull();
  });

  it("leaves imported books out until you're in them", async () => {
    const [{ id: importId }] = await db.as(ana, (q) => q<{ id: string }>("select public.start_import('goodreads') as id"));
    const book = await db.as(ana, async (q) => {
      const [{ id: bookId }] = await q<{ id: string }>("select public.upsert_book('Main Imported') as id");
      const [{ id }] = await q<{ id: string }>(
        "insert into public.user_books (book_id, status, source, import_id) values ($1, 'reading', 'goodreads', $2) returning id",
        [bookId, importId],
      );
      return id;
    });
    expect((await row(book)).last_active_at).toBeNull();
  });
});

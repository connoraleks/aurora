import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// 20270316000100_public_page.sql: the small page anyone can open once its reader switches it on.

let db: TestDb;
let reader: string;
let friend: string;
let stranger: string;
let blocked: string;

interface PageBook {
  title: string;
  authors: string[];
  cover_url: string | null;
  percent?: number;
  rating?: number | null;
}
interface PublicPage {
  username: string;
  name: string;
  books: number;
  since: number;
  portrait: { books: number; genres: { slug: string; books: number }[]; genre_books: number; hours: Record<string, number> | null };
  theme: { backdrop: string };
  theme_book: PageBook | null;
  top_books: PageBook[];
  reading: PageBook[];
  finished: PageBook[];
  dates_hidden: boolean;
}

/** `viewer` null: signed out. */
const open = async (viewer: string | null, name = "page_reader") =>
  (await db.as(viewer, (q) => q<{ p: PublicPage | null }>("select public.public_page($1) as p", [name])))[0].p;

const settings = (values: Record<string, unknown>) => {
  const names = Object.keys(values);
  const slots = names.map((_, i) => "$" + (i + 2)).join(", ");
  const sets = names.map((k) => k + " = excluded." + k).join(", ");
  return db.as(reader, (q) =>
    q("insert into public.user_settings (user_id, " + names.join(", ") + ") values ($1, " + slots + ") on conflict (user_id) do update set " + sets, [
      reader,
      ...Object.values(values),
    ]),
  );
};

const insert = async (table: string, row: Record<string, unknown>): Promise<string> => {
  const names = Object.keys(row);
  const slots = names.map((_, i) => "$" + (i + 1)).join(", ");
  const rows = await db.admin<{ id: string }>("insert into public." + table + " (" + names.join(", ") + ") values (" + slots + ") returning id", Object.values(row));
  return rows[0].id;
};

const OWN_COVER = "https://covers.openlibrary.org/b/id/42-L.jpg";

async function shelve(title: string, copy: Record<string, unknown>, book: Record<string, unknown> = {}): Promise<string> {
  const id = await insert("books", { title, authors: ["An Author"], subjects: ["fantasy"], page_count: 300, ...book });
  await insert("user_books", { user_id: reader, book_id: id, ...copy });
  return id;
}

let favorite: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("page-reader@example.com");
  friend = await db.createUser("page-friend@example.com");
  stranger = await db.createUser("page-stranger@example.com");
  blocked = await db.createUser("page-blocked@example.com");
  await db.admin("update public.profiles set username = 'page_reader', display_name = 'Page Reader', bio = 'Lives in Lisbon' where id = $1", [reader]);
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [reader, friend]);
  await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [reader, blocked]);

  favorite = await shelve("Open Favorite", { status: "finished", finished_on: "2026-11-02", rating: 9, cover_url: OWN_COVER, review: "Words of my own" });
  const secret = await shelve("Secret Favorite", { status: "finished", finished_on: "2026-12-01", rating: 10, private: true }, { subjects: ["romance"] });
  await shelve("Later Finish", { status: "finished", finished_on: "2026-12-05", rating: 7 });
  await shelve("A Comic Issue", { status: "finished", finished_on: "2026-12-06" }, { comic_kind: "issue" });
  await shelve("Open Reading", { status: "reading", progress_percent: 41.9 });
  await shelve("Secret Reading", { status: "reading", progress_percent: 10, private: true });
  await shelve("On The List", { status: "want_to_read" });
  await db.as(reader, (q) => q("select public.set_top_books($1::uuid[])", [[secret, favorite]]));
  await db.admin(
    "insert into public.profile_pages (user_id, status_text, status_set_at, status_pinned, backdrop, theme_book_id, theme_note) values ($1, 'Home sick', now(), true, 'cover', $2, 'A note')",
    [reader, favorite],
  );
});

afterAll(async () => {
  await db?.close();
});

describe("a public page", () => {
  it("is off until its reader switches it on, and says the same as a name nobody has", async () => {
    expect(await open(null)).toBeNull();
    // Friends have the full page; this one isn't on for them either.
    expect(await open(friend)).toBeNull();
    expect(await open(null, "nobody_at_all")).toBeNull();
  });

  it("is switched on by its reader only", async () => {
    await db.as(stranger, (q) => q("update public.user_settings set public_page = true where user_id = $1", [reader]));
    await expect(db.as(stranger, (q) => q("insert into public.user_settings (user_id, public_page) values ($1, true)", [reader]))).rejects.toThrow();
    expect(await open(null)).toBeNull();
    await settings({ public_page: true });
    expect((await open(null))?.name).toBe("Page Reader");
    expect((await open(stranger))?.name).toBe("Page Reader");
    // The address works however its capitals are typed.
    expect((await open(null, "Page_Reader"))?.username).toBe("page_reader");
  });

  it("shows the card's facts, the books being read and the latest finishes, in the reader's own covers", async () => {
    const page = (await open(null))!;
    // The private finish is counted, not named; a comic issue isn't a book.
    expect(page.books).toBe(3);
    expect(page.theme.backdrop).toBe("cover");
    expect(page.top_books.map((b) => [b.title, b.cover_url])).toEqual([["Open Favorite", OWN_COVER]]);
    expect(page.reading.map((b) => [b.title, b.percent])).toEqual([["Open Reading", 41]]);
    expect(page.finished.map((b) => [b.title, b.rating])).toEqual([
      ["Later Finish", 7],
      ["Open Favorite", 9],
    ]);
  });

  it("never carries a private book, a review, a date, a bio, a status line or a note", async () => {
    const text = JSON.stringify(await open(null));
    for (const kept of ["Secret", "romance", "Words of my own", "2026-1", "Lisbon", "Home sick", "A note", "On The List", reader]) {
      expect(text).not.toContain(kept);
    }
  });

  it("drops the theme book once it is private", async () => {
    expect((await open(null))?.theme_book?.title).toBe("Open Favorite");
    await db.admin("update public.user_books set private = true where user_id = $1 and book_id = $2", [reader, favorite]);
    const page = await open(null);
    expect(page?.theme_book).toBeNull();
    expect(page?.top_books).toEqual([]);
    await db.admin("update public.user_books set private = false where user_id = $1 and book_id = $2", [reader, favorite]);
  });

  it("keeps the order of finishing and the time of day back when the reader hides their dates", async () => {
    await settings({ bookcase_show_dates: false });
    const page = (await open(null))!;
    expect(page.dates_hidden).toBe(true);
    expect(page.portrait.hours).toBeNull();
    // Best rated first instead.
    expect(page.finished.map((b) => b.title)).toEqual(["Open Favorite", "Later Finish"]);
    await settings({ bookcase_show_dates: true });
  });

  it("isn't there across a block, or while the shelf is set to only me", async () => {
    expect(await open(blocked)).toBeNull();
    await settings({ shelf_visibility: "only_me" });
    expect(await open(null)).toBeNull();
    expect(await open(friend)).toBeNull();
    await settings({ shelf_visibility: "friends" });
    expect(await open(null)).not.toBeNull();
  });

  it("opens nothing else to people without an account", async () => {
    for (const sql of ["select * from public.user_books", "select * from public.profiles", "select * from public.user_settings"]) {
      await expect(db.as(null, (q) => q(sql))).rejects.toThrow(/permission denied/);
    }
    for (const viewer of [null, stranger]) {
      await expect(db.as(viewer, (q) => q("select app.reader_portrait_json($1, 'UTC', true)", [reader]))).rejects.toThrow(/permission denied/);
    }
    await expect(db.as(null, (q) => q("select public.reader_portrait($1, 'UTC')", [reader]))).rejects.toThrow(/permission denied/);
  });
});

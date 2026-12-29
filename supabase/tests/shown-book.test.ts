import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

/**
 * The one shared answer to "which cover does this book show" (migration 20270315000100).
 * The rule: a book shown as someone's wears their cover, a book in a club wears the club's,
 * anything else wears your own when you have the book, else the catalog's.
 */

let db: TestDb;
let vee: string; // the viewer
let rae: string; // Vee's friend
let pia: string; // Vee's friend, shelf set to only me
let picked: string; // Vee, Rae and Pia each chose their own art
let plain: string; // Rae has it, nobody chose art
let unowned: string; // nobody has it

const ol = (id: number) => `https://covers.openlibrary.org/b/id/${id}-L.jpg`;
const CATALOG = ol(100);
const RAES = ol(101);
const VEES = ol(102);
const PIAS = ol(103);
const PLAIN = ol(200);
const UNOWNED = ol(300);

/** The SQL form of PostgREST's `book:shown_book(...)` embed on `table`. */
const shown = (viewer: string, table: string, owner: string, bookId: string) =>
  db.as(viewer, (q) =>
    q<{ id: string; title: string; cover_url: string | null }>(
      `select b.id, b.title, b.cover_url from public.${table} t, public.shown_book(t) b where t.user_id = $1 and t.book_id = $2`,
      [owner, bookId],
    ),
  );

beforeAll(async () => {
  db = await createTestDb();
  vee = await db.createUser("shown-vee@example.com");
  rae = await db.createUser("shown-rae@example.com");
  pia = await db.createUser("shown-pia@example.com");
  await db.admin(
    "insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted'), ($1, $3, 'accepted')",
    [vee, rae, pia],
  );
  await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me')", [pia]);
  [picked, plain, unowned] = (
    await db.admin<{ id: string }>(
      "insert into public.books (title, cover_url) values ('Picked', $1), ('Plain', $2), ('Unowned', $3) returning id",
      [CATALOG, PLAIN, UNOWNED],
    )
  ).map((r) => r.id);

  for (const [reader, cover] of [
    [rae, RAES],
    [vee, VEES],
    [pia, PIAS],
  ] as const) {
    await db.as(reader, async (q) => {
      await q("insert into public.user_books (book_id, status) values ($1, 'reading')", [picked]);
      await q("select public.set_my_book_cover($1, $2)", [picked, cover]);
    });
  }
  await db.as(rae, async (q) => {
    await q("insert into public.user_books (book_id, status) values ($1, 'reading')", [plain]);
    for (const bookId of [picked, plain]) {
      const [copy] = await q<{ id: string }>("select id from public.user_books where book_id = $1 and user_id = auth.uid()", [bookId]);
      await q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', 0)", [copy.id]);
      await q("insert into public.quotes (book_id, body, percent) values ($1, 'A line worth keeping', 0)", [bookId]);
    }
    await q("insert into public.top_books (book_id, position) values ($1, 1), ($2, 2)", [picked, plain]);
  });
});

/** A reader is "reading now" one book at a time: point Rae's at `bookId`. */
const readingNow = async (bookId: string) => {
  await db.admin("delete from public.reading_presence where user_id = $1", [rae]);
  await db.admin("insert into public.reading_presence (user_id, book_id) values ($1, $2)", [rae, bookId]);
};

afterAll(async () => {
  await db?.close();
});

describe("a book shown as someone's wears their cover", () => {
  it.each(["user_books", "progress_events", "reading_presence", "quotes"])("%s: a friend sees the reader's pick", async (table) => {
    await readingNow(picked);
    expect(await shown(vee, table, rae, picked)).toEqual([{ id: picked, title: "Picked", cover_url: RAES }]);
    // No pick: the catalog's cover, and the rest of the book untouched.
    await readingNow(plain);
    expect(await shown(vee, table, rae, plain)).toEqual([{ id: plain, title: "Plain", cover_url: PLAIN }]);
  });

  it("the reader sees their own pick everywhere, Top 8 included", async () => {
    for (const table of ["user_books", "progress_events", "reading_presence", "quotes", "top_books"]) {
      await readingNow(picked);
      expect(await shown(rae, table, rae, picked), table).toEqual([{ id: picked, title: "Picked", cover_url: RAES }]);
      await readingNow(plain);
      expect(await shown(rae, table, rae, plain), table).toEqual([{ id: plain, title: "Plain", cover_url: PLAIN }]);
    }
  });

  it("returns the whole book row, with only the cover replaced", async () => {
    const [viaCopy] = await db.as(vee, (q) =>
      q("select to_jsonb(b) as book from public.user_books t, public.shown_book(t) b where t.user_id = $1 and t.book_id = $2", [rae, picked]),
    );
    const [catalog] = await db.admin("select to_jsonb(b) as book from public.books b where b.id = $1", [picked]);
    expect(viaCopy.book).toEqual({ ...catalog.book, cover_url: RAES });
  });

  it("never shows art from a shelf the viewer cannot see", async () => {
    // Pia's shelf is only hers: her copy, and so her art, stays out of sight.
    expect(await shown(vee, "user_books", pia, picked)).toEqual([]);
    const cover = (viewer: string, reader: string) =>
      db.as(viewer, async (q) => (await q<{ c: string }>("select public.cover_for($1, $2) as c", [picked, reader]))[0].c);
    expect(await cover(vee, pia)).toBe(CATALOG);
    expect(await cover(pia, pia)).toBe(PIAS);
    expect(await cover(vee, rae)).toBe(RAES);
  });
});

describe("a book shown in a club wears the club's cover", () => {
  it("follows the club's art, not the catalog's or the viewer's", async () => {
    const clubId = await db.as(rae, async (q) => (await q<{ id: string }>("select public.create_club('Shown Club') as id"))[0].id);
    await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [clubId, vee]);
    const clubBookId = await db.as(rae, async (q) => {
      const [row] = await q<{ id: string }>("insert into public.club_books (club_id, book_id) values ($1, $2) returning id", [clubId, picked]);
      return row.id;
    });
    const inClub = () =>
      db.as(vee, (q) =>
        q<{ title: string; cover_url: string }>(
          "select b.title, b.cover_url from public.club_books t, public.shown_book(t) b where t.id = $1",
          [clubBookId],
        ),
      );
    // The club starts on its owner's art (Rae's), though Vee has their own for this book.
    expect(await inClub()).toEqual([{ title: "Picked", cover_url: RAES }]);
    await db.as(rae, (q) => q("select public.set_club_book_cover($1, $2)", [clubBookId, ol(104)]));
    expect(await inClub()).toEqual([{ title: "Picked", cover_url: ol(104) }]);
  });
});

describe("a book on its own wears your cover when you have it", () => {
  const covers = (viewer: string) =>
    db.as(viewer, async (q) =>
      Object.fromEntries(
        (await q<{ title: string; cover: string }>("select b.title, public.shown_cover(b) as cover from public.books b where b.id = any($1)", [
          [picked, plain, unowned],
        ])).map((r) => [r.title, r.cover]),
      ),
    );

  it("shown_cover: yours, else the catalog's", async () => {
    expect(await covers(vee)).toEqual({ Picked: VEES, Plain: PLAIN, Unowned: UNOWNED });
    expect(await covers(rae)).toEqual({ Picked: RAES, Plain: PLAIN, Unowned: UNOWNED });
  });

  it("cover_for defaults to the signed-in reader", async () => {
    const [row] = await db.as(vee, (q) => q<{ mine: string; other: string }>("select public.cover_for($1) as mine, public.cover_for($2) as other", [picked, unowned]));
    expect(row).toEqual({ mine: VEES, other: UNOWNED });
  });

  it("notes between friends show the cover of whoever is looking", async () => {
    await db.as(rae, (q) =>
      q("insert into public.friend_notes (recipient_id, book_id, kind, percent, body) values ($1, $2, 'spot', 50, 'Wait for it')", [vee, picked]),
    );
    type Sent = { book: { id: string; cover_url: string } };
    const [sent] = await db.as(rae, (q) => q<{ notes: Sent[] }>("select public.sent_friend_notes($1) as notes", [picked]));
    expect(sent.notes.map((n) => n.book.cover_url)).toEqual([RAES]);
    const waiting = await db.as(vee, (q) => q<{ book_cover_url: string }>("select book_cover_url from public.waiting_notes($1)", [picked]));
    expect(waiting).toEqual([{ book_cover_url: VEES }]);
  });
});

describe("who may ask", () => {
  it("is closed to signed-out visitors", async () => {
    await expect(db.as(null, (q) => q("select public.cover_for($1, $2)", [picked, rae]))).rejects.toThrow(/permission denied/);
    await expect(db.as(null, (q) => q("select public.shown_cover(b) from public.books b"))).rejects.toThrow(/permission denied/);
    await expect(db.as(null, (q) => q("select b.id from public.quotes t, public.shown_book(t) b"))).rejects.toThrow(/permission denied/);
  });
});

/**
 * Every database function that touches a cover is on this list with the reason it may.
 * A new one fails here until it is classified, which is the moment to ask: should it
 * call public.cover_for (or return a row for shown_book) instead of choosing by hand?
 */
describe("every function that touches a cover is accounted for", () => {
  const SHARED = "the shared answer itself";
  const ASKS = "asks the shared answer";
  const OWN_JOIN = "joins the reader's or club's copy itself (same rule; fold into cover_for when next edited)";
  const WRITES = "sets or maintains a stored cover, shows none";
  const CATALOG_LIST = "books the viewer does not have, or a signed-out preview: the catalog's cover";

  const CLASSIFIED: Record<string, string> = {
    "public.cover_for(p_book uuid, p_reader uuid)": SHARED,
    "public.shown_cover(books)": SHARED,
    "public.shown_book(user_books)": SHARED,
    "public.shown_book(club_books)": SHARED,
    "public.shown_book(progress_events)": SHARED,
    "public.shown_book(reading_presence)": SHARED,
    "public.shown_book(quotes)": SHARED,
    "public.shown_book(top_books)": SHARED,
    "public.shown_book(club_library_books)": SHARED,

    "public.reading_log(p_tz text, p_from date, p_to date)": ASKS,
    "public.sent_friend_notes(p_book uuid)": ASKS,
    "app.message_json(m messages, p_place numeric)": ASKS,
    "app.conversation_json(c conversations)": ASKS,
    "public.conversation(p_conversation uuid)": ASKS,
    "public.waiting_notes(p_book uuid)": ASKS,
    "app.club_showing(p_club uuid)": ASKS,
    "public.club_room(p_club uuid, p_tz text)": ASKS,
    "public.my_lending(p_book uuid)": ASKS,
    "public.my_borrowing()": ASKS,
    "public.friends_lending(p_book uuid)": ASKS,
    "public.free_to_share(p_limit integer)": ASKS,
    "public.club_book_files(p_club uuid)": ASKS,
    "public.my_quickest_reads(p_limit integer)": ASKS,
    "public.my_reading_speeds(p_book uuid)": ASKS,
    "app.review_card(c user_books)": ASKS,
    "app.shelf_json(p_shelf uuid, p_limit integer, p_people boolean)": ASKS, // the shelf owner's cover; private copies are left out before it asks
    "public.shelf_page(p_shelf uuid)": ASKS, // a suggested book, with the cover of whoever is looking

    "app.profile_book_json(p_user uuid, p_book uuid)": OWN_JOIN,
    "public.reader_quotes(p_user uuid, p_limit integer)": OWN_JOIN,
    "app.buddy_read_json(p_id uuid)": OWN_JOIN,
    "public.club_cards()": OWN_JOIN,
    "public.my_club_invites()": OWN_JOIN,

    "app.books_clean_catalog_fields()": WRITES,
    "app.club_books_default_cover()": WRITES,
    "app.club_owner_cover(p_club uuid, p_book uuid)": WRITES,
    "app.club_owner_cover_follow()": WRITES,
    "app.join_books(p_kept uuid, p_joined uuid, p_reason text)": WRITES,
    "app.user_books_cover_to_clubs()": WRITES,
    "public.cover_catch_up_batch(p_limit integer)": WRITES,
    "public.import_book(p_import uuid, p_row jsonb)": WRITES,
    "public.is_catalog_cover(p_cover_id bigint)": WRITES,
    "public.refresh_book_cover(p_book uuid, p_cover_url text, p_open_library_id text, p_title text)": WRITES,
    "public.set_club_book_cover(p_club_book uuid, p_cover_url text)": WRITES,
    "public.set_my_book_cover(p_book uuid, p_cover_url text)": WRITES,
    "public.upsert_book(p_title text, p_authors text[], p_subtitle text, p_cover_url text, p_published_year integer, p_page_count integer, p_isbn13 text, p_open_library_id text, p_google_books_id text)": WRITES,
    "public.upsert_comic(p_title text, p_kind comic_kind, p_metron_id text, p_metron_series_id text, p_series_name text, p_issue_number text, p_series_position numeric, p_series_count integer, p_authors text[], p_cover_url text, p_published_year integer, p_page_count integer, p_isbn13 text)": WRITES,
    "public.use_import_original(p_entry uuid)": WRITES,

    "public.book_link_preview(p_book_id uuid)": CATALOG_LIST,
    "app.club_wishes(p_club uuid, p_mine boolean)": CATALOG_LIST, // only prefers the edition that has one
    "public.club_vote_books(p_club uuid, p_limit integer)": CATALOG_LIST,
    "public.club_wants(p_limit integer)": CATALOG_LIST,
    "public.club_wishlist_books(p_club uuid, p_limit integer)": CATALOG_LIST,
    "public.club_wishlist_overlap(p_club uuid, p_limit integer)": CATALOG_LIST,
    "public.friends_loved(p_limit integer)": CATALOG_LIST,
  };

  it("no function picks a cover without being on the list", async () => {
    const found = (
      await db.admin<{ fn: string }>(
        `select n.nspname || '.' || p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')' as fn
           from pg_proc p join pg_namespace n on n.oid = p.pronamespace
          where n.nspname in ('public', 'app') and p.prosrc ~* 'cover_url|cover_for|shown_cover|shown_book'
          order by 1`,
      )
    ).map((r) => r.fn);
    expect(found).toEqual(Object.keys(CLASSIFIED).sort());
  });
});

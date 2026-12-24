import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string; // the page
let friend: string;
let clubmate: string; // can see the library, isn't a friend
let stranger: string;
let blocked: string; // a friend the owner later blocks
let operator: string;
let books: string[];

interface Space {
  status: { text: string; pinned: boolean } | null;
  theme: { backdrop: string; accent: string; font: string };
  shows_books: boolean;
  top_books: { id: string; title: string; cover_url: string | null }[];
  theme_book: { id: string; title: string; note: string | null } | null;
  panels: { order: string[]; hidden: string[] };
  favorites: { authors: string[]; series: string[] };
  prompts: { key: string; answer: string }[];
  featured_review: { id: string; title: string; rating: number | null; review: string; has_spoilers: boolean } | null;
  featured_shelf: { id: string; name: string; description: string | null; count: number; books: { id: string; title: string }[] } | null;
}

const space = async (viewer: string) =>
  (await db.as(viewer, (q) => q<{ s: Space | null }>("select public.profile_space($1) as s", [owner])))[0].s;

const sign = (author: string, body: string) =>
  db.as(author, (q) => q<{ id: string }>("insert into public.guestbook_entries (profile_id, body) values ($1, $2) returning id", [owner, body]));

const notes = (viewer: string) =>
  db.as(viewer, (q) => q<{ body: string }>("select body from public.guestbook_entries where profile_id = $1 order by created_at", [owner]));

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("space-owner@example.com");
  friend = await db.createUser("space-friend@example.com");
  clubmate = await db.createUser("space-clubmate@example.com");
  stranger = await db.createUser("space-stranger@example.com");
  blocked = await db.createUser("space-blocked@example.com");
  operator = await db.createUser("space-op@example.com");
  await db.admin("insert into app.operators (user_id) values ($1)", [operator]);
  for (const other of [friend, blocked]) {
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [owner, other]);
  }
  const club = await db.as(owner, (q) => q<{ id: string }>("select public.create_club('Space club', null) as id"));
  await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [club[0].id, clubmate]);
  books = (
    await db.admin<{ id: string }>(
      "insert into public.books (title, cover_url) values ('One', 'https://covers.openlibrary.org/b/id/1-L.jpg'), ('Two', null), ('Three', null) returning id",
    )
  ).map((r) => r.id);
});

afterAll(async () => {
  await db?.close();
});

describe("your page: status, theme, Top 8, theme book", () => {
  it("shows the defaults and no books until the owner sets anything", async () => {
    expect(await space(friend)).toEqual({
      status: null,
      theme: { backdrop: "glow", accent: "cream", font: "serif", accent_color: null, backdrop_color: null, card_style: "match", card_color: null },
      shows_books: true,
      top_books: [],
      theme_book: null,
      panels: { order: [], hidden: [] },
      favorites: { authors: [], series: [] },
      prompts: [],
      featured_review: null,
      featured_shelf: null,
    });
  });

  it("saves a status, a theme and a theme book, and dates the status", async () => {
    await db.as(owner, (q) =>
      q(
        `insert into public.profile_pages (status_text, backdrop, accent, heading_font, theme_book_id, theme_note)
         values ('  Ch. 32,   do not talk to me ', 'rain', 'sage', 'rounded', $1, ' Read it every winter ')`,
        [books[1]],
      ),
    );
    const s = await space(friend);
    expect(s?.status).toMatchObject({ text: "Ch. 32, do not talk to me", pinned: false });
    expect(s?.theme).toEqual({ backdrop: "rain", accent: "sage", font: "rounded", accent_color: null, backdrop_color: null, card_style: "match", card_color: null });
    expect(s?.theme_book).toMatchObject({ id: books[1], title: "Two", note: "Read it every winter" });
  });

  it("drops an unpinned status after 7 days, keeps a pinned one", async () => {
    await db.admin("alter table public.profile_pages disable trigger profile_pages_fill");
    await db.admin("update public.profile_pages set status_set_at = now() - interval '8 days' where user_id = $1", [owner]);
    expect((await space(friend))?.status).toBeNull();
    await db.admin("update public.profile_pages set status_pinned = true where user_id = $1", [owner]);
    expect((await space(friend))?.status).toMatchObject({ pinned: true });
    await db.admin("alter table public.profile_pages enable trigger profile_pages_fill");
  });

  it("restarts the 7 days when the status changes, and clears the pin with the text", async () => {
    await db.as(owner, (q) => q("update public.profile_pages set status_text = 'Looking for a cozy fantasy' where user_id = $1", [owner]));
    const [row] = await db.admin<{ fresh: boolean; pinned: boolean }>(
      "select status_set_at > now() - interval '1 minute' as fresh, status_pinned as pinned from public.profile_pages where user_id = $1",
      [owner],
    );
    expect(row.fresh).toBe(true);
    await db.as(owner, (q) => q("update public.profile_pages set status_text = '   ' where user_id = $1", [owner]));
    const [cleared] = await db.admin<{ status_text: string | null; status_pinned: boolean }>(
      "select status_text, status_pinned from public.profile_pages where user_id = $1",
      [owner],
    );
    expect(cleared).toEqual({ status_text: null, status_pinned: false });
  });

  it("rejects themes that don't exist", async () => {
    // "Book cover" is a real backdrop; put the page back on Rainy window for the tests below.
    await db.as(owner, (q) => q("update public.profile_pages set backdrop = 'cover' where user_id = $1", [owner]));
    await db.as(owner, (q) => q("update public.profile_pages set backdrop = 'rain' where user_id = $1", [owner]));
    await expect(db.as(owner, (q) => q("update public.profile_pages set backdrop = 'neon' where user_id = $1", [owner]))).rejects.toThrow();
  });

  it("saves custom colors, needs a real color for Custom, and keeps 'across the app' to the owner", async () => {
    const set = (sql: string) => db.as(owner, (q) => q(`update public.profile_pages set ${sql} where user_id = $1`, [owner]));
    await expect(set("accent = 'custom'")).rejects.toThrow();
    await expect(set("accent = 'custom', accent_color = 'blue'")).rejects.toThrow();
    await expect(set("backdrop = 'custom', backdrop_color = '#12345'")).rejects.toThrow();
    await set("accent = 'custom', accent_color = '#5b8def', backdrop = 'custom', backdrop_color = '#2f6f73', app_wide = false");
    expect((await space(friend))?.theme).toEqual({ backdrop: "custom", accent: "custom", font: "rounded", accent_color: "#5b8def", backdrop_color: "#2f6f73", card_style: "match", card_color: null });
    // Whether your theme colors your own app is yours alone: profile_space() never says.
    expect(JSON.stringify(await space(friend))).not.toContain("app_wide");
    const [row] = await db.admin<{ app_wide: boolean }>("select app_wide from public.profile_pages where user_id = $1", [owner]);
    expect(row.app_wide).toBe(false);
    // Back to Rainy window and Sage for the tests below.
    await set("accent = 'sage', accent_color = null, backdrop = 'rain', backdrop_color = null, app_wide = true");
  });

  it("saves how your cards look, and friends see it on your page", async () => {
    const set = (sql: string) => db.as(owner, (q) => q(`update public.profile_pages set ${sql} where user_id = $1`, [owner]));
    await expect(set("card_style = 'marble'")).rejects.toThrow();
    await expect(set("card_style = 'custom'")).rejects.toThrow();
    await expect(set("card_style = 'custom', card_color = 'plum'")).rejects.toThrow();
    await set("card_style = 'custom', card_color = '#6b4a7a'");
    expect((await space(friend))?.theme).toMatchObject({ card_style: "custom", card_color: "#6b4a7a" });
    await set("card_style = 'match', card_color = null");
  });

  it("keeps the Top 8 in order, dedupes, and caps it at 8", async () => {
    await db.as(owner, (q) => q("select public.set_top_books($1)", [[books[2], books[0], books[2]]]));
    expect((await space(friend))?.top_books.map((b) => b.title)).toEqual(["Three", "One"]);
    expect((await space(friend))?.top_books[1].cover_url).toContain("covers.openlibrary.org");
    await expect(
      db.as(owner, (q) => q("select public.set_top_books($1)", [Array.from({ length: 9 }, () => crypto.randomUUID())])),
    ).rejects.toThrow(/at most 8/);
  });

  it("shows books only to people who can see the library, and nothing across a block", async () => {
    expect((await space(clubmate))?.top_books).toHaveLength(2);
    const s = await space(stranger);
    expect(s?.shows_books).toBe(false);
    expect(s?.top_books).toEqual([]);
    expect(s?.theme_book).toBeNull();
    expect(s?.theme.backdrop).toBe("rain");
    // The tables themselves stay the owner's.
    expect(await db.as(friend, (q) => q("select * from public.profile_pages"))).toEqual([]);
    expect(await db.as(friend, (q) => q("select * from public.top_books"))).toEqual([]);
  });
});

describe("showcases and favorites", () => {
  const set = (sql: string, params: unknown[] = []) =>
    db.as(owner, (q) => q(`update public.profile_pages set ${sql} where user_id = $1`, [owner, ...params]));

  it("keeps your panel order and hidden panels, without repeats or made-up panels", async () => {
    await set("panel_order = $2, panels_hidden = $3", [
      ["quotes", "top_books", "quotes", "bookcase"],
      ["guestbook", "guestbook"],
    ]);
    expect((await space(stranger))?.panels).toEqual({ order: ["quotes", "top_books", "bookcase"], hidden: ["guestbook"] });
    await expect(set("panel_order = $2", [["top_books", "playlist"]])).rejects.toThrow();
    await expect(set("panels_hidden = $2", [["playlist"]])).rejects.toThrow();
  });

  it("tidies favorite authors and series, one of each, five at most", async () => {
    await set("favorite_authors = $2, favorite_series = $3", [
      ["  Ursula K.   Le Guin ", "ursula k. le guin", "", "Susanna Clarke"],
      ["Earthsea"],
    ]);
    // Words the owner typed for their page: anyone who can see the profile sees them.
    expect((await space(stranger))?.favorites).toEqual({ authors: ["Ursula K. Le Guin", "Susanna Clarke"], series: ["Earthsea"] });
    await expect(set("favorite_authors = $2", [["a", "b", "c", "d", "e", "f"]])).rejects.toThrow();
    await expect(set("favorite_series = $2", [["x".repeat(61)]])).rejects.toThrow(/60 characters/);
  });

  it("keeps up to three answers to known questions, dropping blanks and repeats", async () => {
    await set("prompts = $2::jsonb", [
      JSON.stringify([
        { key: "comfort_read", answer: "  The   Hobbit " },
        { key: "hot_take", answer: "   " },
        { key: "comfort_read", answer: "Again" },
      ]),
    ]);
    expect((await space(stranger))?.prompts).toEqual([{ key: "comfort_read", answer: "The Hobbit" }]);
    await expect(set("prompts = $2::jsonb", [JSON.stringify([{ key: "favorite_color", answer: "Blue" }])])).rejects.toThrow(/Unknown question/);
    await expect(set("prompts = $2::jsonb", [JSON.stringify([{ key: "gift", answer: "x".repeat(141) }])])).rejects.toThrow(/140 characters/);
    await expect(
      set("prompts = $2::jsonb", [JSON.stringify(["gift", "reread", "cried", "next"].map((key) => ({ key, answer: "One" })))]),
    ).rejects.toThrow();
    await expect(set("prompts = $2::jsonb", [JSON.stringify({ key: "gift", answer: "One" })])).rejects.toThrow();
  });

  it("shows a featured review of your own to people who can see the library, while it has words", async () => {
    const [reviewed] = await db.as(owner, (q) =>
      q<{ id: string }>(
        "insert into public.user_books (book_id, status, rating, review, review_has_spoilers) values ($1, 'finished', 9, 'Loved every page', true) returning id",
        [books[0]],
      ),
    );
    const [unreviewed] = await db.as(owner, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [books[1]]),
    );
    await set("featured_review_id = $2", [reviewed.id]);
    expect((await space(friend))?.featured_review).toMatchObject({ id: books[0], title: "One", rating: 9, review: "Loved every page", has_spoilers: true });
    expect((await space(clubmate))?.featured_review).toMatchObject({ id: books[0] });
    expect((await space(stranger))?.featured_review).toBeNull();
    // A book with no review written shows nothing.
    await set("featured_review_id = $2", [unreviewed.id]);
    expect((await space(friend))?.featured_review).toBeNull();
    // Someone else's review can't be featured.
    const [theirs] = await db.as(friend, (q) =>
      q<{ id: string }>("insert into public.user_books (book_id, status, review) values ($1, 'finished', 'Mine') returning id", [books[0]]),
    );
    await expect(set("featured_review_id = $2", [theirs.id])).rejects.toThrow(/own reviews/);
    await set("featured_review_id = $2", [reviewed.id]);
  });

  it("shows a featured shelf of your own, in your order, to people who can see the library", async () => {
    const [shelf] = await db.as(owner, (q) =>
      q<{ id: string }>("insert into public.collections (name, description) values ('Cozy winter', 'For snow days') returning id"),
    );
    const copies = await db.admin<{ id: string; book_id: string }>("select id, book_id from public.user_books where user_id = $1", [owner]);
    const copy = (book: string) => copies.find((c) => c.book_id === book)!.id;
    await db.as(owner, (q) =>
      q("insert into public.collection_books (collection_id, user_book_id, position) values ($1, $2, 2), ($1, $3, 1)", [shelf.id, copy(books[0]), copy(books[1])]),
    );
    await set("featured_collection_id = $2", [shelf.id]);
    const s = await space(friend);
    expect(s?.featured_shelf).toMatchObject({ id: shelf.id, name: "Cozy winter", description: "For snow days", count: 2 });
    expect(s?.featured_shelf?.books.map((b) => b.title)).toEqual(["Two", "One"]);
    expect((await space(stranger))?.featured_shelf).toBeNull();
    // Someone else's shelf can't be featured.
    const [theirs] = await db.as(friend, (q) => q<{ id: string }>("insert into public.collections (name) values ('Not yours') returning id"));
    await expect(set("featured_collection_id = $2", [theirs.id])).rejects.toThrow(/own shelves/);
    // Deleting the shelf clears it from the page.
    await db.as(owner, (q) => q("delete from public.collections where id = $1", [shelf.id]));
    expect((await space(friend))?.featured_shelf).toBeNull();
  });

  it("sends nothing new across a block", async () => {
    await db.as(owner, (q) => q("insert into public.blocks (blocked_id) values ($1)", [operator]));
    expect(await space(operator)).toBeNull();
    await db.as(owner, (q) => q("delete from public.blocks where blocked_id = $1", [operator]));
  });
});

describe("guestbook", () => {
  it("lets friends sign, not strangers, clubmates or the owner", async () => {
    await sign(friend, "  You HAVE to read Piranesi next ");
    await expect(sign(stranger, "hi")).rejects.toThrow();
    await expect(sign(clubmate, "hi")).rejects.toThrow();
    await expect(sign(owner, "hi")).rejects.toThrow();
    expect(await notes(owner)).toEqual([{ body: "You HAVE to read Piranesi next" }]);
  });

  it("tells the owner, folding several notes into one", async () => {
    await sign(blocked, "Hello from me");
    const rows = await db.admin<{ kind: string; data: { count: number; profile_username: string; snippet: string } }>(
      "select kind, data from public.notifications where user_id = $1 and kind = 'guestbook'",
      [owner],
    );
    expect(rows).toHaveLength(1);
    expect(rows[0].data.count).toBe(2);
    expect(rows[0].data.snippet).toBe("Hello from me");
  });

  it("is readable by people who can see the library, minus blocked authors", async () => {
    expect(await notes(clubmate)).toHaveLength(2);
    expect(await notes(stranger)).toEqual([]);
    await db.as(owner, (q) => q("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [owner, blocked]));
    expect(await notes(friend)).toEqual([{ body: "You HAVE to read Piranesi next" }]);
  });

  it("lets the owner and the author delete, nobody else", async () => {
    const [note] = await sign(friend, "Second thoughts");
    expect(await db.as(clubmate, (q) => q("delete from public.guestbook_entries where id = $1 returning id", [note.id]))).toEqual([]);
    expect(await db.as(friend, (q) => q("delete from public.guestbook_entries where id = $1 returning id", [note.id]))).toHaveLength(1);
  });

  it("refuses notes over 280 characters", async () => {
    await expect(sign(friend, "x".repeat(281))).rejects.toThrow();
  });

  it("can be reported and an operator can take a note down", async () => {
    const [note] = await sign(friend, "something rude");
    await db.as(clubmate, (q) =>
      q("insert into public.reports (subject_type, subject_id, reason) values ('guestbook', $1, 'harassment')", [note.id]),
    );
    await expect(
      db.as(stranger, (q) => q("insert into public.reports (subject_type, subject_id, reason) values ('guestbook', $1, 'spam')", [note.id])),
    ).rejects.toThrow(/unknown guestbook note/);
    const inbox = await db.as(operator, (q) =>
      q<{ id: string; content: string; target_user_id: string }>("select id, content, target_user_id from public.operator_reports() where subject_type = 'guestbook'"),
    );
    expect(inbox[0]).toMatchObject({ content: "something rude", target_user_id: friend });
    await db.as(operator, (q) => q("select public.operator_resolve_report($1, 'remove')", [inbox[0].id]));
    expect((await notes(owner)).map((n) => n.body)).not.toContain("something rude");
  });
});

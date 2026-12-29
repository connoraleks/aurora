import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

/**
 * A canary for "who may see a reader's books". Two readers hide books from a friend who is
 * also their clubmate: Priv keeps two copies private, Hid shares their shelf with nobody.
 * Then the friend reads every table and calls every read-only function a signed-in person
 * can reach, and nothing that comes back may mention the hidden books, their covers,
 * reviews, quotes or shelves.
 *
 * The check is the same for every table and function, so a new one is covered the day it
 * is added: it is read or called here automatically, or it fails "is accounted for" until
 * someone says how to call it. That is the point: the privacy rule used to be re-written
 * inside each function (about sixty of them read user_books with the caller's rights set
 * aside), and the ones that forgot leaked.
 *
 * The rule itself now lives in two helpers, app.my_people() and app.shared_copies()
 * (20270317000100_my_people.sql). They are tested here too, with a list of every function
 * that reads past the tables' rules and how each one knows whose books it may show.
 */

let db: TestDb;
let finn: string; // the viewer: friend and clubmate of both
let priv: string; // shares their shelf, keeps two copies private
let hid: string; // shares their shelf with nobody
let club: string;
let clubBook: string;
let clubChat: string;
let privName: string; // their usernames: the address of each one's public page
let hidName: string;
const voteCode = "canary22"; // the link of Priv's "Help me pick"
let privShelf: string; // Priv's shared shelf, open to anyone with its link: the open book and all three private ones
let hidShelf: string; // one of Hid's shelves, which nobody else may open
let open: string; // Priv's open book: the control that shows the canary can see anything at all
const hiddenBooks: Record<string, string> = {};
const hiddenCopies: string[] = [];

const MARK = "ZQX";
const HIDDEN_COVER = 77700000;
const ol = (id: number) => `https://covers.openlibrary.org/b/id/${id}-L.jpg`;

/**
 * Everything in `value` that gives a hidden book away. `aboutHiddenBook` is for an answer to
 * a question about one of the hidden books: there, naming either reader is the leak.
 */
function leaks(value: unknown, aboutHiddenBook = false): string[] {
  const text = JSON.stringify(value ?? null);
  const found: string[] = [];
  if (text.toUpperCase().includes(MARK)) found.push(`the marker ${MARK} (a hidden title, review, quote or shelf name)`);
  if (aboutHiddenBook && (text.includes(priv) || text.includes(hid))) found.push("the reader who has it");
  if (text.includes(String(HIDDEN_COVER).slice(0, 6))) found.push("a hidden copy's own cover");
  for (const [name, id] of Object.entries(hiddenBooks)) if (text.includes(id)) found.push(`the book "${name}"`);
  for (const id of hiddenCopies) if (text.includes(id)) found.push(`a hidden copy (${id})`);
  return found;
}

beforeAll(async () => {
  db = await createTestDb();
  finn = await db.createUser("canary-finn@example.com");
  priv = await db.createUser("canary-priv@example.com");
  hid = await db.createUser("canary-hid@example.com");
  await db.admin(
    "insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted'), ($1, $3, 'accepted'), ($2, $3, 'accepted')",
    [finn, priv, hid],
  );
  club = await db.as(finn, async (q) => (await q<{ id: string }>("select public.create_club('Canary Club') as id"))[0].id);
  await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member'), ($1, $3, 'member')", [club, priv, hid]);
  await db.admin("insert into public.club_wishlists (club_id, user_id) values ($1, $2), ($1, $3)", [club, priv, hid]).catch(() => undefined);
  await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'only_me')", [hid]);

  const book = async (title: string, cover: number) =>
    (
      await db.admin<{ id: string }>(
        "insert into public.books (title, authors, page_count, cover_url, subjects) values ($1, '{Canary Author}', 300, $2, '{fantasy}') returning id",
        [title, ol(cover)],
      )
    )[0].id;
  open = await book("Open Canary", 5001);
  let cover = HIDDEN_COVER;
  const hide = async (reader: string, title: string, status: "finished" | "want_to_read" | "reading", makePrivate: boolean) => {
    const bookId = await book(`${MARK} ${title}`, 5002 + Object.keys(hiddenBooks).length);
    hiddenBooks[title] = bookId;
    await db.as(reader, async (q) => {
      const [copy] = await q<{ id: string }>(
        "insert into public.user_books (book_id, status, progress_percent) values ($1, $2, $3) returning id",
        [bookId, status, status === "finished" ? 100 : 0],
      );
      hiddenCopies.push(copy.id);
      if (makePrivate) await q("update public.user_books set private = true where id = $1", [copy.id]);
      await q("select public.set_my_book_cover($1, $2)", [bookId, ol(++cover)]);
      if (status === "want_to_read") return;
      await q("update public.user_books set rating = 10, review = $2, reviewed_at = now(), moods = '{hopeful}' where id = $1", [copy.id, `${MARK} review`]);
      await q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', $2)", [copy.id, status === "finished" ? 100 : 40]);
      await q("insert into public.quotes (book_id, body, percent) values ($1, $2, 0)", [bookId, `${MARK} quote`]);
      // Priv's shelves show (their library is shared), minus the private books on them; none of Hid's do.
      const [shelf] = await q<{ id: string }>("insert into public.collections (name) values ($1) returning id", [makePrivate ? `Shelf for ${title}` : `${MARK} shelf ${title}`]);
      await q("insert into public.collection_books (collection_id, user_book_id) values ($1, $2)", [shelf.id, copy.id]);
      await q("insert into public.top_books (book_id, position) select $1, coalesce(max(position), 0) + 1 from public.top_books where user_id = auth.uid()", [bookId]);
    });
  };
  await hide(priv, "Private Finished", "finished", true);
  await hide(priv, "Private Reading", "reading", true);
  await hide(priv, "Private Wanted", "want_to_read", true);
  await hide(hid, "Hidden Finished", "finished", false);
  await hide(hid, "Hidden Reading", "reading", false);
  await hide(hid, "Hidden Wanted", "want_to_read", false);

  // Priv's open book, and the club's: what the viewer is right to see.
  await db.as(priv, async (q) => {
    const [copy] = await q<{ id: string }>("insert into public.user_books (book_id, status, progress_percent, rating) values ($1, 'finished', 100, 9) returning id", [open]);
    await q("insert into public.progress_events (user_book_id, format, percent) values ($1, 'physical', 100)", [copy.id]);
  });
  clubBook = await db.as(finn, async (q) => (await q<{ id: string }>("insert into public.club_books (club_id, book_id) values ($1, $2) returning id", [club, open]))[0].id);
  clubChat = (await db.admin<{ id: string }>("select id from public.conversations where club_id = $1", [club]))[0].id;

  // Both switch their public page on (anyone with the address may open it, signed in or not),
  // and Priv makes a private book their theme book: the widest door a reader can open.
  await db.admin(
    "insert into public.user_settings (user_id, public_page) values ($1, true), ($2, true) on conflict (user_id) do update set public_page = true",
    [priv, hid],
  );
  await db.admin(
    "insert into public.profile_pages (user_id, theme_book_id) values ($1, $2) on conflict (user_id) do update set theme_book_id = excluded.theme_book_id",
    [priv, hiddenBooks["Private Finished"]],
  );
  // Priv asked friends to pick between two books, then made one of them private.
  await db.admin(
    `with vote as (insert into public.pick_votes (user_id, code, closes_at) values ($1, $2, now() + interval '1 day') returning id)
     insert into public.pick_vote_books (vote_id, book_id, position)
     select vote.id, b, n from vote, unnest($3::uuid[]) with ordinality as t(b, n)`,
    [priv, voteCode, [open, hiddenBooks["Private Wanted"]]],
  );
  // Every copy, hidden ones too, is on its reader's lending shelf (written past the function
  // that refuses a private one), and Finn has asked for none of them.
  await db.admin("insert into public.lendable_books (user_book_id, user_id) select id, user_id from public.user_books where user_id in ($1, $2)", [priv, hid]);
  // And Priv shared the files of all their books with the club, before keeping them private.
  await db.admin(
    `with files as (insert into public.shared_files (owner_id, book_id, format, cloud_key, cloud_url)
                    select $1, ub.book_id, 'ebook', ub.id, 'https://www.icloud.com/share/0abCdEfGhIjK' from public.user_books ub where ub.user_id = $1 returning id)
     insert into public.shared_file_clubs (file_id, club_id) select id, $2 from files`,
    [priv, club],
  );
  // Priv put every book on one shelf with a note on each, shared it with friends and made a
  // link to it that opens without an account: the widest door a shelf can open.
  privShelf = await db.as(priv, async (q) => {
    const [shelf] = await q<{ id: string }>("insert into public.collections (name, numbered, visibility) values ('Canary shelf', true, 'link') returning id");
    await q(
      `insert into public.collection_books (collection_id, user_book_id, position, note)
       select $1, ub.id, row_number() over (order by ub.private desc, ub.id), case when ub.private then $2 else 'An open note' end
       from public.user_books ub where ub.user_id = auth.uid()`,
      [shelf.id, `${MARK} note`],
    );
    await q("update public.collections set shared_at = now() where id = $1", [shelf.id]);
    return shelf.id;
  });
  hidShelf = (await db.admin<{ id: string }>("select id from public.collections where user_id = $1 order by created_at limit 1", [hid]))[0].id;
  const names = await db.admin<{ id: string; username: string }>("select id, username from public.profiles where id in ($1, $2)", [priv, hid]);
  privName = names.find((n) => n.id === priv)!.username;
  hidName = names.find((n) => n.id === hid)!.username;
});

afterAll(async () => {
  await db?.close();
});

describe("the canary can see", () => {
  it("what the readers do share", async () => {
    const shelf = await db.as(finn, (q) => q("select book_id from public.user_books where user_id = $1", [priv]));
    expect(shelf).toEqual([{ book_id: open }]);
    // And the hidden things exist: their owners see all of them.
    expect(await db.as(priv, (q) => q("select id from public.user_books where private"))).toHaveLength(3);
    expect(await db.as(hid, (q) => q("select id from public.user_books where book_id = any($1)", [Object.values(hiddenBooks)]))).toHaveLength(3);
    expect(leaks(await db.as(priv, (q) => q("select * from public.user_books")))).not.toEqual([]);
  });
});

describe("one answer to whose books you may be shown", () => {
  let stranger: string; // shares with everyone, and is nobody's friend or clubmate
  let blocked: string; // a friend the viewer has blocked
  let clubOnly: string; // a clubmate, not a friend, who shares with friends only

  /** What a function running with the owner's rights gets when `viewer` is signed in. */
  const insideAFunction = async <T extends Record<string, unknown>>(viewer: string, sql: string) => {
    await db.admin("select set_config('request.jwt.claims', $1, false)", [JSON.stringify({ sub: viewer, role: "authenticated" })]);
    try {
      return await db.admin<T>(sql);
    } finally {
      await db.admin("select set_config('request.jwt.claims', '', false)");
    }
  };

  beforeAll(async () => {
    stranger = await db.createUser("canary-stranger@example.com");
    blocked = await db.createUser("canary-blocked@example.com");
    clubOnly = await db.createUser("canary-club-only@example.com");
    await db.admin("insert into public.user_settings (user_id, shelf_visibility) values ($1, 'everyone'), ($2, 'friends')", [stranger, clubOnly]);
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [finn, blocked]);
    await db.admin("insert into public.club_memberships (club_id, user_id, role) values ($1, $2, 'member')", [club, clubOnly]);
    for (const reader of [stranger, blocked, clubOnly]) {
      await db.as(reader, (q) => q("insert into public.user_books (book_id, status, progress_percent, rating) values ($1, 'finished', 100, 10)", [open]));
    }
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [finn, blocked]);
  });

  it("your people are the friends and clubmates whose shelves are open to you", async () => {
    const people = await insideAFunction<{ id: string }>(finn, "select app.my_people() as id");
    // Not Hid (shares with nobody), the stranger, the blocked friend, the clubmate who
    // shares with friends only, or the viewer.
    expect(people.map((p) => p.id)).toEqual([priv]);
    expect(await insideAFunction(hid, "select app.my_people() as id")).toHaveLength(2);
    // Signed out, nobody is.
    await db.admin("select set_config('request.jwt.claims', '', false)");
    expect(await db.admin("select app.my_people() as id")).toEqual([]);
  });

  it("their shared copies are the ones that aren't private", async () => {
    const copies = await insideAFunction<{ user_id: string; book_id: string }>(finn, "select user_id, book_id from app.shared_copies()");
    expect(copies).toEqual([{ user_id: priv, book_id: open }]);
    // Priv has three more, all private; the table's own rule gives a friend the same answer.
    const viaTable = await db.as(finn, (q) => q("select user_id, book_id from public.user_books where user_id = $1", [priv]));
    expect(viaTable).toEqual(copies);
  });

  it("only functions may read shared copies", async () => {
    await expect(db.as(finn, (q) => q("select 1 from app.shared_copies()"))).rejects.toThrow(/permission denied/);
  });

  it("the screens built on it name the same people", async () => {
    const people = await db.as(finn, (q) => q<{ user_id: string }>("select user_id from public.book_people($1)", [open]));
    expect(people.map((p) => p.user_id)).toEqual([priv]);
    const signals = await db.as(finn, (q) => q<{ loved: { username: string }[] }>("select loved from public.people_signals()"));
    expect(signals.flatMap((s) => s.loved)).toHaveLength(1);
    const loved = await db.as(finn, (q) => q<{ book_id: string; lover_count: number }>("select book_id, lover_count from public.friends_loved(20)"));
    expect(loved).toEqual([{ book_id: open, lover_count: 1 }]);
  });
});

describe("every function that reads past the tables' rules", () => {
  /**
   * Each function that runs with the owner's rights and reads readers' copies, by how it
   * knows whose copies it may hand out. A new one fails "is accounted for" until it is put
   * in a group, which is the moment to ask that question. If it shows other readers' books,
   * it reads app.shared_copies(); for one named reader, app.can_see_reader(reader) and the
   * copy's own `private` flag.
   */
  const GROUPS: Record<string, string[]> = {
    "shows your people's books, through app.shared_copies()": [
      "ask_to_borrow", // only a copy its owner lends to friends
      "book_people",
      "club_room", // the members' finished books in common; its counts name no book
      "club_finish_times", // the club's members, once it has met; readers who hide their dates are left out
      "finish_times", // readers who hide their dates are left out
      "friends_lending", // friends only, and who has a copy only as app.lending_shows() allows
      "friends_loved",
      "people_signals",
    ],
    "a loan between two people, told to those two": [
      "loan_notify", // the book's title, to the owner or the borrower of that loan
      "my_borrowing", // copies the caller has or asked for; asking takes a copy they may see, and one made private drops its requests
    ],
    "shows one named reader's books: app.can_see_reader or app.visible_readers decides, and private copies are left out": [
      "buddy_read_json", // the readers of one buddy read, to each other
      "cheers_fill",
      "profile_book_json", // only called by profile_space and public_page, after their checks
      "profile_bookcase",
      "profile_space",
      "reader_portrait_json", // only called by reader_portrait and public_page, after their checks
      "reader_quotes",
      "reports_fill", // a reply can be reported only under a review its reporter may see
      "review_replies_fill", // a reply goes under your own review, or one of your people's that isn't private
      "shelf_feed", // shelves their owners shared, with at least one book that isn't private
      "shelf_missing_books", // the books of a shelf the caller may open that they don't have; private copies are left out
      "shared_position",
    ],
    "news about one copy, told to its own reader and to those who may see that reader; a private copy tells nobody else": [
      "notify_cheers", // the book's title, to the reader who was cheered
      "notify_review_reply", // to the reviewer, and to earlier writers only while the copy isn't private
      "notify_shelf_suggestion", // to the friend whose suggestion went on the shelf: its number among the books that aren't private
    ],
    "one shelf, to whoever may open it (app.shelf_role: its owner, their people, or anyone once its owner made a link); private copies are left out for everyone but the owner": [
      "shelf_json", // only called by shelf_page and shelf_feed, after their checks
    ],
    "a reader's public page, which they switched on (app.has_public_page): anyone may ask, signed in or not, and private copies are left out": [
      "public_page",
    ],
    "club members who put their wishlists in: app.my_people() decides whose single wishes show, and private copies are left out": [
      "club_wishes",
    ],
    "answers with numbers that name no book (private copies count, as their reader's own numbers do)": [
      "achievement_values", // whether you have ever started a book
      "book_reader_stats",
      "club_leaderboard",
      "club_superlatives",
      "competition_pages",
      "duel_score",
      "reader_goals",
      "reader_summary",
      "reading_achievement_values",
      "refresh_club_goal",
      "refresh_club_quests",
      "social_achievement_values",
    ],
    "a reader's place in a book, for spoiler rules and notes; never handed to a screen as it is": ["position_of", "reader_position"],
    "one copy's days to finish, asked only by the functions that decide who may see it": ["finish_days"],
    "the rule's own helpers": ["hidden_books", "hidden_copies", "keeps_private"],
    "only the caller's own copies": [
      "answer_loan_request", // the caller's copy; adds the book to the library of the friend they lend it to
      "book_tags_tidy",
      "chat_place", // how far the caller may read messages about a book
      "conversation", // the books its reader can pick for a message
      "confirm_import_match",
      "create_duel",
      "import_book",
      "is_cover_upload_name",
      "my_book_positions",
      "my_known_keys",
      "my_lending", // and who has or waits for them; how far along only as app.lending_shows() allows
      "my_quickest_reads",
      "my_reading_speeds",
      "progress_events_fill",
      "reads_book",
      "respond_duel",
      "set_book_comic_kind",
      "set_lending",
      "set_my_book_cover",
      "set_reading_now",
      "shelf_suggestions_fill", // whether the suggested book is already on the shelf, said only about a copy that isn't private
      "share_book_file", // the caller's own book, in their own iCloud; never a private copy
      "start_pick_vote", // refuses a private copy; pick_vote leaves off one made private later
      "start_reading_timer",
      "undo_import",
      "undo_loan_not_now", // the caller's copy, locked while a request for it is put back
      "use_import_original",
      "viewer_position",
    ],
    "upkeep: triggers and background jobs that hand nothing to a reader": [
      "audio_chapters_batch",
      "better_entry",
      "claim_reader_picks",
      "collections_sharing", // a trigger: a shelf can be shared once it holds a book that isn't private
      "club_owner_cover",
      "cover_catch_up_batch",
      "find_book",
      "finish_goals_plan", // a trigger: reads the place in the copy the goal is for
      "genre_catch_up_batch",
      "is_catalog_cover",
      "join_books",
      "progress_events_apply",
      "progress_events_presence",
      "progress_events_unapply",
      "queue_finish_reminders", // the morning job: reminds only the reader who set the goal
      "reading_to_front",
      "books_series_found", // puts a copy in its own reader's stack
      "series_catch_up_batch",
      "series_stack", // only asked about the copy's own reader
      "trade_link_batch",
      "user_books_cover_to_clubs",
      "user_books_defaults",
      "user_books_finished", // a trigger: the day the copy was finished
      "user_books_join_series_stack", // puts a copy in its own reader's stack
      "user_books_left_read", // a trigger: the place in the copy that left Read
      "user_books_private_presence",
      "user_books_reading_to_front",
      "user_books_start_clock", // a trigger: the day the copy was started
      "user_books_stop_lending", // a copy made private leaves the lending shelf
      "user_books_stack_cleanup",
    ],
  };

  it("is accounted for", async () => {
    const rows = await db.admin<{ name: string }>(
      `select distinct p.proname as name
         from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname in ('public', 'app') and p.prokind = 'f' and p.prosecdef
          and pg_get_functiondef(p.oid) ~ 'user_books|shared_copies'
        order by 1`,
    );
    const listed = Object.values(GROUPS).flat();
    expect(new Set(listed).size).toBe(listed.length);
    expect(rows.map((r) => r.name)).toEqual([...listed].sort());
  });

  it("asks the shared helpers who your people are, and doesn't spell it out again", async () => {
    // "A friend or a clubmate" written out by hand is how the four copies of this rule
    // started. Only the two functions that define who may see a reader may say it.
    const rows = await db.admin<{ name: string }>(
      `select n.nspname || '.' || p.proname as name
         from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname in ('public', 'app') and p.prokind = 'f'
          and pg_get_functiondef(p.oid) ~ 'are_friends[(]' and pg_get_functiondef(p.oid) ~ 'shares_club[(]'
        order by 1`,
    );
    expect(rows.map((r) => r.name)).toEqual(["app.can_see_reader", "app.reader_visible_to"]);
  });
});

describe("no table shows a hidden book", () => {
  /** The catalog itself: a book's row says nothing about who has it. */
  const CATALOG = new Set(["books", "book_chapters"]);

  it("to a friend and clubmate reading every table they can", async () => {
    const tables = (
      await db.admin<{ name: string }>(
        `select c.relname as name from pg_class c join pg_namespace n on n.oid = c.relnamespace
          where n.nspname = 'public' and c.relkind in ('r', 'v', 'm') and has_table_privilege('authenticated', c.oid, 'select')
          order by 1`,
      )
    ).map((r) => r.name);
    expect(tables).toContain("user_books");
    const leaked: Record<string, string[]> = {};
    for (const table of tables) {
      if (CATALOG.has(table)) continue;
      const rows = await db.as(finn, (q) => q(`select to_jsonb(t) as row from public."${table}" t`));
      const found = leaks(rows);
      if (found.length) leaked[table] = found;
    }
    expect(leaked).toEqual({});
  });
});

describe("no read-only function shows a hidden book", () => {
  /** How to fill in an argument, by its name. More than one value means one call for each. */
  const values = (): Record<string, unknown[]> => ({
    p_user: [priv, hid],
    p_reader: [priv, hid],
    p_users: [[priv, hid]],
    p_username: [privName, hidName],
    p_book: Object.values(hiddenBooks),
    p_book_id: Object.values(hiddenBooks),
    p_user_book: hiddenCopies,
    p_club: [club],
    p_shelf: [privShelf, hidShelf],
    p_club_book: [clubBook],
    p_tz: ["UTC"],
    p_from: ["2000-01-01"],
    p_to: ["2100-01-01"],
    p_limit: [200],
    p_days: [60],
    p_year: [new Date().getUTCFullYear()],
    p_weeks_ago: [0],
    p_query: ["canary", MARK.toLowerCase()],
    p_code: [voteCode],
    p_browser: [null],
    p_conversation: [clubChat],
    p_before: [null],
    p_before_id: [null],
    p_search: [null],
  });

  /** Functions that are not called by argument name, and why that is all right. */
  const OTHERWISE: Record<string, string> = {
    // The book itself, whoever has it.
    book_link_preview: "the catalog's title, authors and cover for a link preview; says nothing about readers",
    match_books: "matches titles against the catalog",
    // Covered where they are used: as rows of tables read above, with the caller's own rights.
    shown_book: "runs with the caller's rights on rows the tables test already reads; see shown-book.test.ts",
    shown_cover: "runs with the caller's rights; shown-book.test.ts checks a hidden shelf gives the catalog's cover",
    // The caller's own things, or nothing about books.
    annotations_since: "the caller's own highlights",
    buddy_read: "one buddy read by id, members only; see friends-and-books.test.ts",
    round_results: "a vote's tally by round id; no reader's shelf",
    round_votes_in: "how many in a club have voted, by round id, members only; no reader's shelf",
    preview_club_invite: "a club's name and size by invite code",
    sign_in_method: "which sign-in an email uses",
    operator_feedback: "operators only",
    operator_reports: "operators only",
    operator_book_lending: "operators only",
    club_passages: "one club book's passages by id, members only: the club's own words about a book on its page; see passages.test.ts",
    passage_thread: "one passage by id, members only; see passages.test.ts",
    club_message_reports: "a club's admins only: reported chat messages; see chat.test.ts",
  };

  /**
   * The functions that show a friend's books when the friend shares them: the ones that have
   * to get the privacy rule right. Kept as a list so the control test below fails when a new
   * one joins them, which is the moment to look at how it decides who may see.
   */
  const SHOWS_SHARED_BOOKS = ["book_people", "book_quotes", "book_reviews", "club_book_files", "club_room", "club_vote_books", "club_wishlist_books", "cover_for", "finish_times", "friends_lending", "friends_loved", "people_signals", "pick_vote", "profile_shelf", "profile_space", "public_page", "reader_quotes", "review_feed", "review_thread", "shelf_feed", "shelf_page"];

  const call = async (viewer: string, name: string, args: { name: string; type: string }[], picked: unknown[]) => {
    const list = args.map((a, i) => `${a.name} => $${i + 1}::${a.type}`).join(", ");
    return db.as(viewer, (q) => q(`select to_jsonb(f) as result from public.${name}(${list}) f`, picked));
  };

  /** Calls every read-only function `viewer` can reach and reports which gave a hidden book away. */
  const sweep = async (viewer: string) => {
    const functions = await db.admin<{ name: string; args: string; names: string[] | null; types: string[] | null }>(
      `select p.proname as name, pg_get_function_identity_arguments(p.oid) as args,
              p.proargnames[1:p.pronargs] as names,
              (select array_agg(format_type(t, null) order by i) from unnest(p.proargtypes::oid[]) with ordinality as a(t, i)) as types
         from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public' and p.prorettype <> 'trigger'::regtype and p.provolatile <> 'v' and p.prokind = 'f'
          and has_function_privilege('authenticated', p.oid, 'execute')
        order by 1, 2`,
    );
    expect(functions.length).toBeGreaterThan(40);

    const known = values();
    const leaked: Record<string, string[]> = {};
    const unaccounted: string[] = [];
    let calls = 0;
    for (const fn of functions) {
      if (OTHERWISE[fn.name]) continue;
      const args = (fn.names ?? []).map((name, i) => ({ name, type: fn.types![i] }));
      if (args.some((a) => !known[a.name])) {
        unaccounted.push(`${fn.name}(${fn.args})`);
        continue;
      }
      // One call for each combination of the values its arguments can take.
      let combos: unknown[][] = [[]];
      for (const a of args) combos = combos.flatMap((c) => known[a.name].map((v) => [...c, v]));
      for (const picked of combos) {
        calls++;
        const aboutHiddenBook = args.some((a) => a.name === "p_book" || a.name === "p_book_id");
        const found = leaks(await call(viewer, fn.name, args, picked), aboutHiddenBook);
        if (found.length) leaked[`${fn.name}(${fn.args})`] = found;
      }
    }
    return { leaked, unaccounted, calls };
  };

  it("to a friend and clubmate calling every one they can", async () => {
    const { leaked, unaccounted, calls } = await sweep(finn);
    // A new function with an argument this test cannot fill in: add the value above, or say
    // in OTHERWISE why it cannot show anyone's books.
    expect(unaccounted).toEqual([]);
    expect(calls).toBeGreaterThan(60);
    expect(leaked).toEqual({});
  });

  it("on a public page, to a friend and to someone signed out", async () => {
    const page = (viewer: string | null, name: string) =>
      db.as(viewer, async (q) => (await q<{ p: { finished: { title: string }[] } | null }>("select public.public_page($1) as p", [name]))[0].p);
    for (const viewer of [finn, null]) {
      // Priv's page is open and shows their open book: the control that it answers at all.
      const theirs = await page(viewer, privName);
      expect(theirs?.finished.map((b) => b.title)).toEqual(["Open Canary"]);
      expect(leaks(theirs)).toEqual([]);
      // Hid shares their shelf with nobody, so the switch opens nothing.
      expect(await page(viewer, hidName)).toBeNull();
    }
  });

  it("on a shelf with a link, to a friend and to someone signed out", async () => {
    type Shelf = { viewer: string; count: number; books: { book: { title: string }; note: string | null }[] } | null;
    const shelfPage = (viewer: string | null, id: string) => db.as(viewer, async (q) => (await q<{ p: Shelf }>("select public.shelf_page($1) as p", [id]))[0].p);
    for (const viewer of [finn, null]) {
      // Priv's shelf opens and shows the open book alone, numbered 1 of 1: the control.
      const theirs = await shelfPage(viewer, privShelf);
      expect(theirs?.viewer).toBe(viewer ? "friend" : "guest");
      expect(theirs?.books.map((b) => [b.book.title, b.note])).toEqual([["Open Canary", "An open note"]]);
      expect(theirs?.count).toBe(1);
      expect(leaks(theirs)).toEqual([]);
      // Hid made no link, and shares their library with nobody.
      expect(await shelfPage(viewer, hidShelf)).toBeNull();
    }
    const feed = await db.as(finn, (q) => q("select to_jsonb(f) as row from public.shelf_feed($1, 60, 20) f", [[priv, hid]]));
    expect(feed).toHaveLength(1);
    expect(leaks(feed)).toEqual([]);
  });

  it("names nobody who has a hidden copy, and keeps their rating out", async () => {
    for (const [title, bookId] of Object.entries(hiddenBooks)) {
      const people = await db.as(finn, (q) => q("select user_id from public.book_people($1)", [bookId]));
      expect(people, title).toEqual([]);
      const [stats] = await db.as(finn, (q) =>
        q<{ ratings_count: number; average_rating: string | null; readers: number; moods: string[] }>(
          "select ratings_count, average_rating, readers, moods from public.book_reader_stats($1)",
          [bookId],
        ),
      );
      expect({ ratings: stats.ratings_count, average: stats.average_rating, moods: stats.moods }, title).toEqual({ ratings: 0, average: null, moods: [] });
      // As built (20270305000100): "N Book Worms readers" counts every copy that was started,
      // hidden ones too, without saying whose. Kept as it is here; whether a hidden copy
      // should count at all is a product call, not this test's.
      expect(stats.readers, title).toBe(title.endsWith("Wanted") ? 0 : 1);
    }
  });

  // Last, because it changes what is shared: the proof that the sweep above was looking in
  // the right places. Once the same readers share the same books, the same calls and tables
  // are full of them.
  it("would notice: once the books are shared, the same sweep finds them", async () => {
    await db.as(priv, (q) => q("update public.user_books set private = false where private"));
    await db.as(hid, (q) => q("update public.user_settings set shelf_visibility = 'friends' where user_id = auth.uid()"));
    // The club's room names a book once two members have read it.
    await db.as(hid, (q) => q("insert into public.user_books (book_id, status, progress_percent) values ($1, 'finished', 100)", [hiddenBooks["Private Finished"]]));
    const { leaked } = await sweep(finn);
    const names = [...new Set(Object.keys(leaked).map((k) => k.split("(")[0]))].sort();
    expect(names).toEqual(SHOWS_SHARED_BOOKS);
    const tables: string[] = [];
    for (const table of ["user_books", "progress_events", "quotes", "collection_books", "collections"]) {
      const rows = await db.as(finn, (q) => q(`select to_jsonb(t) as row from public."${table}" t`));
      if (leaks(rows).length) tables.push(table);
    }
    expect(tables).toEqual(["user_books", "progress_events", "quotes", "collection_books", "collections"]);
  });
});

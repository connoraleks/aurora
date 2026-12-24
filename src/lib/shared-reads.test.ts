import { describe, expect, it } from "vitest";
import * as reads from "./reads";
import { differences, oneSidedFunctions, readsOf, sameOrder } from "./shared-reads";

/**
 * The website and the iPhone app each write their own database queries, so the same screen is
 * described twice. This reads both and fails when they start asking for different things: a
 * column of a table that only one of them reads, or a database function only one of them
 * calls. That is how a feature ends up on one app and not the other, or how one app shows a
 * value the other never loads.
 *
 * And when both apps do ask for the same thing, the list is written once, in ./reads.ts
 * (the iPhone's copy, ios/Shared/Reads.swift, is made from it), not typed out in each.
 *
 * When this fails on your change:
 *   - if both apps now type the same list, move it to ./reads.ts and run `npm run reads`;
 *   - if the other app shows the same thing, read it there too (every feature ships on both);
 *   - if only one app needs it, add it to the list below under the reason that fits, or under a
 *     new reason, in plain words;
 *   - if a listed difference is gone, take it off the list.
 *
 * What it can't see: it compares each table across a whole app, not screen by screen. If the
 * iPhone's Library stops loading a column that its book page still loads, this stays green.
 * Only one shared definition per screen (a view or function both apps read) closes that.
 */

type Known = { why: string; website?: string[]; iPhone?: string[] };

/** Columns of a table both apps read, which only one of them asks for, and why that is fine. */
const KNOWN_COLUMNS: Known[] = [
  {
    why: "Catalog upkeep runs on the website's server: finding covers, details, where to get a book, and matching imports",
    website: [
      "books.apple_books_checked_at",
      "books.apple_books_id",
      "books.cover_checked_at",
      "books.description_source",
      "books.details_checked_at",
      "books.goodreads_id",
      "books.google_books_id",
      "books.gutenberg_id",
      "books.hardcover_id",
      "books.librivox_id",
      "books.merged_into",
      "books.publishers",
      "books.sources_checked_at",
      "books.standard_ebooks_id",
      "user_books.import_original",
    ],
  },
  {
    why: "The iPhone asks the website for these (/api/v1/books, /api/v1/stats, the cover picker), and the website reads them there",
    website: [
      "books.description",
      "books.open_library_id",
      "club_books.cover_chosen",
      "club_books.cover_url",
      "progress_events.minutes",
      "progress_events.source",
      "progress_events.user_book_id",
      "user_settings.daily_goal_minutes",
      "user_settings.daily_goal_pages",
      "user_settings.daily_goal_unit",
      "user_settings.week_days_goal",
    ],
  },
  {
    why: "The website reads these before it changes them, or to name and sort things on its server; the iPhone only writes them, sorts by them, or gets them inside a database function's answer",
    website: [
      "book_chapters.idx",
      "book_stacks.auto_name",
      "profile_pages.theme_book_id",
      "user_settings.bookcase_keepsakes",
      "user_settings.bookcase_shelf",
      "user_settings.pinned_achievements",
    ],
  },
  { why: "Share cards and usage stats, which the website's server puts together", website: ["profiles.created_at"] },
  {
    why: "The website reads your own quotes through a function; the iPhone reads the table, so it names these itself",
    iPhone: ["quotes.pinned_at", "quotes.source", "quotes.user_id", "quotes.visibility"],
  },
  {
    why: "Server jobs: weekly picks skip private books, and notifications are sent in your time zone",
    website: ["user_books.private", "user_settings.time_zone"],
  },
];

/** Database functions only one app calls, and why. */
const KNOWN_FUNCTIONS: Known[] = [
  {
    why: "Jobs, secrets and rate limits that only the website's server runs",
    website: [
      "app_store_connect_key",
      "audio_chapters_batch",
      "audio_chapters_due",
      "claim_notification_deliveries",
      "claim_reader_picks",
      "cover_catch_up_batch",
      "genre_catch_up_batch",
      "genre_catch_up_save",
      "is_catalog_cover",
      "is_job_secret",
      "prune_notifications",
      "queue_meeting_reminders",
      "retry_notification_deliveries",
      "save_found_audio_chapters",
      "save_store_updates_secrets",
      "save_store_updates_state",
      "store_updates_settings",
      "take_rate_limit",
      "trade_link_batch",
      "trade_link_due",
    ],
  },
  {
    why: "The operator's pages are on the website only",
    website: ["operator_feedback", "operator_mark_feedback", "operator_reports", "operator_resolve_report"],
  },
  {
    why: "The iPhone asks the website's API for these (imports, search, Discover, comics, stats, the cover picker), and the website calls the function",
    website: [
      "book_reader_stats",
      "confirm_import_match",
      "finish_import",
      "import_book",
      "mark_books_read",
      "match_books",
      "people_signals",
      "reading_days",
      "set_my_book_cover",
      "set_trade_collects",
      "start_import",
      "suggest_books",
      "undo_import",
      "upsert_comic",
      "use_import_original",
    ],
  },
  { why: "Link previews are pages only the website serves", website: ["book_link_preview"] },
  { why: "Friends vote on a Help me pick page of the website, from a link, signed in or not", website: ["cast_pick_vote"] },
  {
    why: "The reader and push notifications are on the iPhone only",
    iPhone: ["annotations_since", "register_push_device", "set_reading_now", "unregister_push_device"],
  },
];

/**
 * The iPhone's longer reads (five names or more) that are not one of the shared lists, by
 * file and table. Each is either different on purpose or still waiting to be made one with
 * the website's. A new long read on the iPhone belongs in ./reads.ts unless it has a reason here.
 */
const ROLLOUT = "asks for the newest columns first and falls back while a migration is still rolling out, as the website's own helper does";
const NOT_YET = "the website reads the same thing with a slightly different list; to be made one once the iPhone app can be built and tested with the change";
const IPHONE_OWN_READS: { file: string; table: string; reads: number; why: string }[] = [
  { file: "ios/Aurora/Services/AuroraAPI.swift", table: "user_books", reads: 3, why: "Your library: the row and the book's fields are the shared lists (MY_SHELF_COLUMNS, SHELF_BOOK_COLUMNS); only the book under the row differs, the catalog's (books) where the website asks shown_book, so the catalog's cover and your pick stay apart (see shown-book.test.ts)" },
  { file: "ios/Aurora/Services/ShelvesAPI.swift", table: "user_books", reads: 1, why: "A friend's bookcase read straight from the table, only for the moment before the profile_shelf function is live; both apps read it through that function" },
  { file: "ios/Aurora/Services/ShelvesAPI.swift", table: "progress_events", reads: 1, why: "A book's log history, with each entry's page, time and note; the website's book page reads the whole row" },
  { file: "ios/Aurora/Services/QuotesAPI.swift", table: "quotes", reads: 1, why: "Your own quotes: the website reads them through a database function" },
  { file: "ios/Aurora/Services/AccountAPI.swift", table: "profiles", reads: 1, why: "The profile editor: only the fields you can change" },
  { file: "ios/Aurora/Services/BookPageAPI.swift", table: "meetings", reads: 1, why: `The next meeting on a book's page: ${NOT_YET}` },
  { file: "ios/Aurora/Services/SocialAPI.swift", table: "club_books", reads: 1, why: `The book at the top of a club's discussion: ${NOT_YET}` },
  { file: "ios/Aurora/Services/SocialAPI.swift", table: "round_nominations", reads: 1, why: `A vote's nominations: ${NOT_YET}` },
  { file: "ios/Aurora/Services/ComicsAPI.swift", table: "books", reads: 2, why: `What a comic collects ${ROLLOUT}; a comic's series fields: ${NOT_YET}` },
  { file: "ios/Aurora/Shelf/BookSeries.swift", table: "books", reads: 1, why: `A book's series fields: ${NOT_YET}` },
  { file: "ios/Aurora/Services/ProfileSpaceAPI.swift", table: "guestbook_entries", reads: 1, why: `The guestbook ${ROLLOUT}` },
  { file: "ios/Aurora/Services/ProfileSpaceAPI.swift", table: "profile_pages", reads: 2, why: `Your page and your theme: each ${ROLLOUT}` },
];

/** The download of your data reads every column on purpose, so it says nothing about a screen. */
const NOT_A_SCREEN = [/^src\/app\/api\/v1\/me\/export\//];

const website = readsOf("src", [".ts", ".tsx"], NOT_A_SCREEN);
const iphone = readsOf("ios", [".swift"]);

function listed(known: Known[], only: "website" | "iPhone"): string[] {
  return known.flatMap((k) => k[only] ?? []).sort();
}

describe("the website and the iPhone ask the database for the same things", () => {
  it("follows every column list in both apps", () => {
    // A list built in a way the reader can't follow would hide its columns from the checks below.
    expect(website.unread).toEqual([]);
    expect(iphone.unread).toEqual([]);
    // Guards against the reader finding nothing at all (a moved folder, a changed call style).
    expect(website.tables.size).toBeGreaterThan(30);
    expect(iphone.tables.size).toBeGreaterThan(30);
    expect(website.functions.size).toBeGreaterThan(100);
    expect(iphone.functions.size).toBeGreaterThan(80);
  });

  it("reads the same columns of every table both apps read", () => {
    const found = differences(website, iphone);
    for (const only of ["website", "iPhone"] as const) {
      const now = found.filter((d) => d.only === only).map((d) => `${d.table}.${d.column}`);
      const where = Object.fromEntries(found.map((d) => [`${d.table}.${d.column}`, d.where]));
      const known = listed(KNOWN_COLUMNS, only);
      // New: only this app reads it. Read it in the other app too, or list it above with why.
      expect(now.filter((c) => !known.includes(c)).map((c) => `${c} (${where[c]})`), `only the ${only} reads these`).toEqual([]);
      // Gone: both apps read it now, or neither does. Take it off the list above.
      expect(known.filter((c) => !now.includes(c)), `listed as ${only}-only, but no longer so`).toEqual([]);
    }
  });

  it("calls the same database functions", () => {
    const found = oneSidedFunctions(website, iphone);
    for (const only of ["website", "iPhone"] as const) {
      const known = listed(KNOWN_FUNCTIONS, only);
      expect(found[only].filter((f) => !known.includes(f)), `only the ${only} calls these`).toEqual([]);
      expect(known.filter((f) => !found[only].includes(f)), `listed as ${only}-only, but no longer so`).toEqual([]);
    }
  });

  it("writes a list both apps read once, in reads.ts", () => {
    const shared = new Set((Object.values(reads) as string[]).map(sameOrder));
    const byName = (written: string) => /^(Reads\.\w+|[A-Z][A-Z0-9_]*)$/.test(written);
    const typedTwice: string[] = [];
    for (const mine of iphone.sites) {
      // Short lists ("id", "id, name") say too little to be worth a name.
      if ((mine.list.match(/[a-z_0-9]+/g) ?? []).length < 5) continue;
      const key = sameOrder(mine.list);
      for (const theirs of website.sites) {
        if (theirs.table !== mine.table || sameOrder(theirs.list) !== key) continue;
        if (!shared.has(key) || !byName(mine.written) || !byName(theirs.written)) typedTwice.push(`${mine.where} and ${theirs.where}`);
      }
    }
    expect(typedTwice, "the same list is typed in both apps: move it to src/lib/reads.ts").toEqual([]);
  });

  it("every longer read on the iPhone is a shared list, or says why it is its own", () => {
    const own: Record<string, number> = {};
    for (const site of iphone.sites) {
      if (/^Reads\.\w+$/.test(site.written) || (site.list.match(/[a-z_0-9]+/g) ?? []).length < 5) continue;
      const key = `${site.path} ${site.table}`;
      own[key] = (own[key] ?? 0) + 1;
    }
    expect(own).toEqual(Object.fromEntries(IPHONE_OWN_READS.map((r) => [`${r.file} ${r.table}`, r.reads])));
  });

  it("gives every listed difference one reason", () => {
    for (const known of [KNOWN_COLUMNS, KNOWN_FUNCTIONS]) {
      const all = known.flatMap((k) => [...(k.website ?? []), ...(k.iPhone ?? [])]);
      expect(all.filter((name, i) => all.indexOf(name) !== i)).toEqual([]);
      for (const k of known) expect(k.why.length).toBeGreaterThan(20);
    }
  });
});

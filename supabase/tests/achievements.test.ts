import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let listener: string;
let friend: string;
let stranger: string;

const daysAgo = (n: number, hourUtc = 15) => {
  const d = new Date(Date.now() - n * 86_400_000);
  d.setUTCHours(hourUtc, 0, 0, 0);
  return d.toISOString();
};

async function addBook(user: string, title: string, opts: { pages?: number; year?: number; status?: string; format?: string; seconds?: number } = {}) {
  return db.as(user, async (q) => {
    const [{ id: bookId }] = await q<{ id: string }>("select public.upsert_book($1, '{}', null, null, $2, $3) as id", [
      title,
      opts.year ?? null,
      opts.pages ?? null,
    ]);
    const [{ id }] = await q<{ id: string }>(
      "insert into public.user_books (book_id, status, format, total_seconds) values ($1, 'reading', $2, $3) returning id",
      [bookId, opts.format ?? "physical", opts.seconds ?? null],
    );
    return id;
  });
}

async function log(user: string, userBook: string, percent: number, at: string, format = "physical", source = "manual") {
  await db.as(user, (q) =>
    q("insert into public.progress_events (user_book_id, format, percent, created_at, source) values ($1, $2, $3, $4, $5)", [
      userBook,
      format,
      percent,
      at,
      source,
    ]),
  );
}

interface Unseen {
  key: string;
  level: number;
  backfilled: boolean;
}
interface BoardRow {
  key: string;
  value: string;
  levels: number[];
  hidden: boolean;
  pinned: boolean;
}

const sync = (user: string, tz = "UTC") => db.as(user, (q) => q<Unseen>("select * from public.sync_achievements($1)", [tz]));
const board = (viewer: string, user: string) =>
  db.as(viewer, (q) => q<BoardRow>("select * from public.achievement_board($1, 'UTC')", [user]));
const byKey = (rows: BoardRow[]) => Object.fromEntries(rows.map((r) => [r.key, r]));

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("ach-reader@example.com");
  listener = await db.createUser("ach-listener@example.com");
  friend = await db.createUser("ach-friend@example.com");
  stranger = await db.createUser("ach-stranger@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [reader, friend]);

  // Reader: a 700-page classic read over seven days in a row, finished yesterday.
  const classic = await addBook(reader, "War and Peace", { pages: 700, year: 1869 });
  for (let i = 0; i < 7; i++) await log(reader, classic, Math.round(((i + 1) / 7) * 100), daysAgo(7 - i));
  // A Goodreads import: counts as a book finished, not as a reading day.
  const imported = await addBook(reader, "Imported Book", { pages: 200 });
  await log(reader, imported, 100, daysAgo(400), "physical", "goodreads");
});

afterAll(async () => {
  await db?.close();
});

describe("achievements", () => {
  it("awards milestones and range achievements on the first sync, marked as backfill", async () => {
    const unseen = await sync(reader);
    const keys = unseen.map((u) => `${u.key}:${u.level}`);
    expect(keys).toContain("bookworm:1");
    expect(keys).toContain("on_a_roll:1"); // 7 days in a row
    expect(keys).toContain("doorstopper:1");
    expect(keys).toContain("time_traveller:1");
    expect(keys).not.toContain("on_a_roll:2");
    expect(unseen.every((u) => u.backfilled)).toBe(true);
  });

  it("counts pages read from the share of the book, imports included for lifetime totals", async () => {
    const rows = byKey(await board(reader, reader));
    expect(Number(rows.bookworm.value)).toBe(2);
    expect(Number(rows.page_turner.value)).toBe(900);
    expect(Number(rows.on_a_roll.value)).toBe(7); // the import 400 days ago doesn't extend it
  });

  it("scores an audiobook chapter the same as a paper one", async () => {
    // 10 hours of audio for a 300-page book; listening 10% = 30 pages read.
    const audio = await addBook(listener, "Project Hail Mary", { pages: 300, format: "audiobook", seconds: 36_000 });
    await log(listener, audio, 10, daysAgo(2), "audiobook");
    await log(listener, audio, 20, daysAgo(1), "physical");
    const rows = byKey(await board(listener, listener));
    expect(Number(rows.page_turner.value)).toBe(60);
    expect(Number(rows.read_and_listen.value)).toBe(1);
  });

  it("closes the daily ring by the pages listened, not by minutes", async () => {
    const ears = await db.createUser("ach-ears@example.com");
    // 10 hours for a 300-page book: 5% is 30 minutes but only 15 pages; 10% is 30 pages.
    const audio = await addBook(ears, "Long Listen", { pages: 300, format: "audiobook", seconds: 36_000 });
    await log(ears, audio, 5, daysAgo(2), "audiobook");
    await log(ears, audio, 15, daysAgo(1), "audiobook");
    const [{ v }] = await db.admin<{ v: string }>("select app.achievement_values($1, 'UTC') ->> 'ring_closer' as v", [ears]);
    expect(Number(v)).toBe(1); // 30 pages closes the 20-page ring; 15 pages (half an hour) doesn't
  });

  it("caps a single day's credit from one book and keeps hidden ones hidden until earned", async () => {
    const big = await addBook(listener, "Big Book", { pages: 1000 });
    await log(listener, big, 100, daysAgo(3, 2)); // 0 to 100% in one tap at 2 am UTC
    const rows = byKey(await board(listener, listener));
    expect(Number(rows.weekend_binge?.value ?? 0)).toBeLessThanOrEqual(400);
    expect(rows.night_owl).toBeDefined();
    expect(rows.early_bird).toBeUndefined();
  });

  it("returns only new unlocks after they're seen", async () => {
    await db.as(reader, (q) => q("select public.mark_achievements_seen()"));
    expect(await sync(reader)).toHaveLength(0);
    const finishedNow = await addBook(reader, "Short One", { pages: 120 });
    await log(reader, finishedNow, 100, daysAgo(0));
    await db.as(reader, (q) => q("update public.user_books set status = 'finished' where id = $1", [finishedNow]));
    const unseen = await sync(reader);
    expect(unseen.map((u) => u.key)).toContain("quick_read");
    expect(unseen.every((u) => !u.backfilled)).toBe(true);
  });

  it("shows the trophy case to friends but not to strangers", async () => {
    expect((await board(friend, reader)).length).toBeGreaterThan(0);
    expect(await board(stranger, reader)).toHaveLength(0);
    const visible = await db.as(stranger, (q) => q("select * from public.user_achievements where user_id = $1", [reader]));
    expect(visible).toHaveLength(0);
  });

  it("lets readers pin up to three earned achievements", async () => {
    await db.as(reader, (q) => q("select public.set_pinned_achievements($1)", [["doorstopper", "bookworm"]]));
    const rows = byKey(await board(friend, reader));
    expect(rows.doorstopper.pinned).toBe(true);
    await expect(db.as(reader, (q) => q("select public.set_pinned_achievements($1)", [["critic"]]))).rejects.toThrow(/earned/);
  });

  it("can't be written directly", async () => {
    await expect(
      db.as(stranger, (q) => q("insert into public.user_achievements (user_id, key, level) values ($1, 'bookworm', 5)", [stranger])),
    ).rejects.toThrow();
  });
});

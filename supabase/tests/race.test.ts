import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let ana: string;
let ben: string;
let outsider: string;
let clubId: string;
let clubBookId: string;
let bookId: string;
const shelf: Record<string, string> = {};

const daysAgo = (n: number) => new Date(Date.now() - n * 86_400_000).toISOString();

async function log(user: string, percent: number, at: string) {
  await db.as(user, (q) =>
    q("insert into public.progress_events (user_book_id, format, percent, created_at) values ($1, 'ebook', $2, $3)", [
      shelf[user],
      percent,
      at,
    ]),
  );
}

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("race-owner@example.com");
  ana = await db.createUser("race-ana@example.com");
  ben = await db.createUser("race-ben@example.com");
  outsider = await db.createUser("race-out@example.com");
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Racers') as id"))[0].id);
  const [{ code }] = await db.as(owner, (q) =>
    q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 10) returning code", [clubId]),
  );
  for (const u of [ana, ben]) await db.as(u, (q) => q("select public.redeem_club_invite($1)", [code]));
  bookId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.upsert_book('Piranesi') as id"))[0].id);
  clubBookId = await db.as(owner, async (q) =>
    (await q<{ id: string }>("insert into public.club_books (club_id, book_id, status) values ($1, $2, 'current') returning id", [clubId, bookId]))[0].id,
  );
  for (const u of [owner, ana, ben]) {
    shelf[u] = await db.as(u, async (q) =>
      (await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [bookId]))[0].id,
    );
  }
  // Ana: 10% ten days ago, 60% today. Ben: 40% yesterday. Owner: 50% today.
  await log(ana, 10, daysAgo(10));
  await log(ana, 60, daysAgo(0));
  await log(ben, 30, daysAgo(2));
  await log(ben, 40, daysAgo(1));
  await log(owner, 50, daysAgo(0));
});

afterAll(async () => {
  await db?.close();
});

interface RaceRow {
  user_id: string;
  progress_percent: string;
  week_ago_percent: string;
}
interface BoardRow {
  user_id: string;
  days_this_week: number;
  books_this_year: number;
  streak: number;
}

describe("club race", () => {
  it("shows every member's place and where they were a week ago", async () => {
    const rows = await db.as(owner, (q) => q<RaceRow>("select * from public.club_race($1)", [clubBookId]));
    const byUser = Object.fromEntries(rows.map((r) => [r.user_id, r]));
    expect(rows).toHaveLength(3);
    expect(Number(byUser[ana].progress_percent)).toBe(60);
    expect(Number(byUser[ana].week_ago_percent)).toBe(10);
    expect(Number(byUser[ben].week_ago_percent)).toBe(0);
  });

  it("shows nothing to outsiders and leaves out private readers", async () => {
    expect(await db.as(outsider, (q) => q("select * from public.club_race($1)", [clubBookId]))).toHaveLength(0);
    await db.as(ben, (q) => q("insert into public.user_settings (shelf_visibility) values ('only_me')"));
    const rows = await db.as(owner, (q) => q<RaceRow>("select * from public.club_race($1)", [clubBookId]));
    expect(rows.map((r) => r.user_id).sort()).toEqual([owner, ana].sort());
    const board = await db.as(owner, (q) => q<BoardRow>("select * from public.club_leaderboard($1)", [clubId]));
    expect(board.map((r) => r.user_id)).not.toContain(ben);
    await db.as(ben, (q) => q("update public.user_settings set shelf_visibility = 'friends_and_clubs'"));
  });
});

describe("club leaderboard", () => {
  it("counts days this week, books this year and streaks", async () => {
    await log(ana, 100, daysAgo(0)); // finished
    const board = await db.as(owner, (q) => q<BoardRow>("select * from public.club_leaderboard($1, 'UTC')", [clubId]));
    const byUser = Object.fromEntries(board.map((r) => [r.user_id, r]));
    expect(byUser[ana]).toMatchObject({ days_this_week: 1, books_this_year: 1, streak: 1 });
    expect(byUser[ben]).toMatchObject({ days_this_week: 2, books_this_year: 0, streak: 2 });
    expect(byUser[owner]).toMatchObject({ days_this_week: 1, streak: 1 });
    expect(await db.as(outsider, (q) => q("select * from public.club_leaderboard($1)", [clubId]))).toHaveLength(0);
  });

  it("drops a streak after a missed day", async () => {
    const [user] = [await db.createUser("race-late@example.com")];
    const [{ code }] = await db.as(owner, (q) =>
      q<{ code: string }>("insert into public.club_invites (club_id) values ($1) returning code", [clubId]),
    );
    await db.as(user, (q) => q("select public.redeem_club_invite($1)", [code]));
    shelf[user] = await db.as(user, async (q) =>
      (await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, 'reading') returning id", [bookId]))[0].id,
    );
    await log(user, 5, daysAgo(4));
    await log(user, 9, daysAgo(3));
    const board = await db.as(owner, (q) => q<BoardRow>("select * from public.club_leaderboard($1, 'UTC')", [clubId]));
    expect(board.find((r) => r.user_id === user)).toMatchObject({ days_this_week: 2, streak: 0 });
  });
});

interface SummaryRow {
  books_this_year: number;
  books_all_time: number;
  streak: number;
  days_this_week: number;
}

describe("reader summary", () => {
  it("shows a reader's year, streak and week to people who can see their library", async () => {
    // Ben read yesterday and the day before: a live two-day streak.
    const [ben2] = await db.as(owner, (q) => q<SummaryRow>("select * from public.reader_summary($1, 'UTC')", [ben]));
    expect(ben2).toMatchObject({ books_this_year: 0, streak: 2, days_this_week: 2 });
    // Ana finished the club book today.
    const [mine] = await db.as(ana, (q) => q<SummaryRow>("select * from public.reader_summary($1, 'UTC')", [ana]));
    expect(mine).toMatchObject({ books_this_year: 1, books_all_time: 1, streak: 1 });
  });

  it("returns nothing for strangers or private readers", async () => {
    expect(await db.as(outsider, (q) => q("select * from public.reader_summary($1)", [ana]))).toHaveLength(0);
    await db.as(ben, (q) => q("update public.user_settings set shelf_visibility = 'only_me'"));
    expect(await db.as(owner, (q) => q("select * from public.reader_summary($1)", [ben]))).toHaveLength(0);
    expect(await db.as(ben, (q) => q("select * from public.reader_summary($1)", [ben]))).toHaveLength(1);
    await db.as(ben, (q) => q("update public.user_settings set shelf_visibility = 'friends_and_clubs'"));
  });
});

import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
let stranger: string;

type Goal = { unit: string; target: number; done: number };
const goalAs = (viewer: string, year = 2026, tz = "UTC") =>
  db.as(viewer, (q) => q<Goal>("select unit, target, done from public.reader_goal($1, $2, $3)", [reader, year, tz]));
const setGoal = (user: string, year: number, unit: string | null, target: number | null) =>
  db.as(user, (q) => q("select public.set_reading_goal($1, $2, $3)", [year, unit, target]));
const stored = () =>
  db.admin<{ kind: string; year: number; target: number }>(
    `select 'books' as kind, year, books as target from public.reading_goals where user_id = $1
     union all
     select unit, year, target from public.reading_measure_goals where user_id = $1
     order by year, kind`,
    [reader],
  );
const stamps = async (key: string) => {
  const [{ v }] = await db.admin<{ v: number[] }>("select app.achievement_values($1, 'UTC') -> $2 as v", [reader, key]);
  return v;
};

async function addBook(
  user: string,
  title: string,
  opts: { pages?: number; format?: string; seconds?: number; finishedOn?: string; issue?: boolean } = {},
) {
  const id = await db.as(user, async (q) => {
    const [{ id: bookId }] = await q<{ id: string }>("select public.upsert_book($1, p_page_count => $2::int) as id", [title, opts.pages ?? null]);
    const [row] = await q<{ id: string; book_id: string }>(
      "insert into public.user_books (book_id, status, format, total_seconds, finished_on) values ($1, $2, $3, $4, $5) returning id, book_id",
      [bookId, opts.finishedOn ? "finished" : "reading", opts.format ?? "physical", opts.seconds ?? null, opts.finishedOn ?? null],
    );
    return row;
  });
  if (opts.issue) await db.admin("update public.books set comic_kind = 'issue' where id = $1", [id.book_id]);
  return id.id;
}

const log = (user: string, userBook: string, percent: number, at: string, format = "physical", source = "manual") =>
  db.as(user, (q) =>
    q("insert into public.progress_events (user_book_id, format, percent, created_at, source) values ($1, $2, $3, $4, $5)", [
      userBook,
      format,
      percent,
      at,
      source,
    ]),
  );

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("own-goals-reader@example.com");
  friend = await db.createUser("own-goals-friend@example.com");
  stranger = await db.createUser("own-goals-stranger@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [reader, friend]);

  // Three books finished in 2026 (one of them a single comic issue) and one in 2025.
  await addBook(reader, "Finished one", { pages: 300, finishedOn: "2026-02-01" });
  await addBook(reader, "Finished two", { pages: 300, finishedOn: "2026-12-31" });
  await addBook(reader, "An issue", { pages: 24, finishedOn: "2026-03-01", issue: true });
  await addBook(reader, "Last year's", { pages: 300, finishedOn: "2025-06-01" });

  // Paper: 400 pages. 25% on two days of 2026 (200 pages), 10% in 2025, 10% imported in 2026.
  const paper = await addBook(reader, "Paper book", { pages: 400 });
  await log(reader, paper, 10, "2025-12-30T15:00:00Z");
  await log(reader, paper, 35, "2026-01-05T15:00:00Z");
  await log(reader, paper, 60, "2026-06-05T15:00:00Z");
  await log(reader, paper, 70, "2026-06-06T15:00:00Z", "physical", "goodreads");
  // Audio: 10 hours for a 300-page book. 50% in 2026 is 5 hours and 150 pages heard.
  const audio = await addBook(reader, "Audio book", { pages: 300, format: "audiobook", seconds: 36_000 });
  await log(reader, audio, 20, "2026-03-01T15:00:00Z", "audiobook");
  await log(reader, audio, 50, "2026-03-02T15:00:00Z", "audiobook");
  // A second listen of 59 minutes: hours round down.
  const short = await addBook(reader, "Short listen", { pages: 100, format: "audiobook", seconds: 35_400 });
  await log(reader, short, 10, "2026-04-01T15:00:00Z", "audiobook");
});

afterAll(async () => {
  await db?.close();
});

describe("your own goals", () => {
  it("starts with no goal and a five-day week", async () => {
    expect(await goalAs(reader)).toEqual([]);
    const [row] = await db.as(reader, (q) =>
      q<{ week_days_goal: number }>(
        "insert into public.user_settings (theme) values ('system') on conflict (user_id) do update set theme = excluded.theme returning week_days_goal",
      ),
    );
    expect(row.week_days_goal).toBe(5);
  });

  it("counts a books goal as before: books finished that year, comic issues aside", async () => {
    await setGoal(reader, 2026, "books", 12);
    expect(await stored()).toEqual([{ kind: "books", year: 2026, target: 12 }]);
    expect(await goalAs(reader)).toEqual([{ unit: "books", target: 12, done: 2 }]);
    expect(await goalAs(reader, 2025)).toEqual([]);
  });

  it("counts a pages goal as pages read plus pages heard that year, without imports", async () => {
    await setGoal(reader, 2026, "pages", 1000);
    // The books goal for the year is gone: one goal a year.
    expect(await stored()).toEqual([{ kind: "pages", year: 2026, target: 1000 }]);
    // 200 read (2026 only, the import left out) + 150 heard + 10 heard in the short listen.
    expect(await goalAs(reader)).toEqual([{ unit: "pages", target: 1000, done: 360 }]);
    // The same days the stats add up.
    const [{ total }] = await db.as(reader, (q) =>
      q<{ total: number }>(
        "select sum(pages + listened_pages)::int as total from public.reading_days('UTC') where extract(year from day) = 2026",
      ),
    );
    expect(total).toBe(360);
  });

  it("puts a day in the year of the reader's time zone", async () => {
    // 2025-12-30 15:00 UTC is still 2025 everywhere; 2026-01-05 is 2026. Move one event to the edge.
    const edge = await addBook(reader, "New Year's Eve", { pages: 100 });
    await log(reader, edge, 10, "2026-01-01T03:00:00Z"); // Dec 31, 2025 in New York
    expect((await goalAs(reader, 2026, "UTC"))[0].done).toBe(370);
    expect((await goalAs(reader, 2026, "America/New_York"))[0].done).toBe(360);
  });

  it("counts an hours goal in whole hours listened, rounded down", async () => {
    await setGoal(reader, 2026, "hours", 6);
    expect(await stored()).toEqual([{ kind: "hours", year: 2026, target: 6 }]);
    // 5 hours + 59 minutes.
    expect(await goalAs(reader)).toEqual([{ unit: "hours", target: 6, done: 5 }]);
  });

  it("lets an app that only knows books goals replace it", async () => {
    await db.as(reader, (q) =>
      q("insert into public.reading_goals (year, books) values (2026, 30) on conflict (user_id, year) do update set books = excluded.books"),
    );
    expect(await stored()).toEqual([{ kind: "books", year: 2026, target: 30 }]);
    // A goal for another year is left alone.
    await setGoal(reader, 2027, "pages", 5000);
    expect(await stored()).toEqual([
      { kind: "books", year: 2026, target: 30 },
      { kind: "pages", year: 2027, target: 5000 },
    ]);
  });

  it("shows the goal to friends and not to strangers, and only the owner can change it", async () => {
    await setGoal(reader, 2026, "pages", 300);
    expect(await goalAs(friend)).toEqual([{ unit: "pages", target: 300, done: 370 }]);
    expect(await goalAs(stranger)).toEqual([]);
    expect(await db.as(friend, (q) => q("select target from public.reading_measure_goals where user_id = $1 and year = 2026", [reader]))).toEqual([
      { target: 300 },
    ]);
    expect(await db.as(stranger, (q) => q("select target from public.reading_measure_goals where user_id = $1", [reader]))).toEqual([]);
    await expect(
      db.as(friend, (q) => q("insert into public.reading_measure_goals (user_id, year, unit, target) values ($1, 2030, 'pages', 5)", [reader])),
    ).rejects.toThrow();
    expect(
      await db.as(friend, (q) => q("update public.reading_measure_goals set target = 1 where user_id = $1 returning target", [reader])),
    ).toEqual([]);
    expect(await db.as(friend, (q) => q("delete from public.reading_measure_goals where user_id = $1 returning year", [reader]))).toEqual([]);
    // Setting a goal is always for yourself.
    await setGoal(friend, 2026, "hours", 10);
    expect(await goalAs(friend)).toEqual([{ unit: "pages", target: 300, done: 370 }]);
  });

  it("gives the Goal getter and Overachiever stamps in the goal's own unit", async () => {
    // 370 pages against 300: reached, not yet half again (450).
    expect(await stamps("goal_getter")).toEqual([2026]);
    expect(await stamps("overachiever")).toEqual([]);
    await setGoal(reader, 2026, "pages", 240);
    expect(await stamps("overachiever")).toEqual([2026]);
    await setGoal(reader, 2026, "hours", 6);
    expect(await stamps("goal_getter")).toEqual([]);
    await setGoal(reader, 2026, "hours", 5);
    expect(await stamps("goal_getter")).toEqual([2026]);
    await setGoal(reader, 2026, "books", 2);
    expect(await stamps("goal_getter")).toEqual([2026]);
    expect(await stamps("overachiever")).toEqual([]);
  });

  it("refuses an unknown unit and targets out of range", async () => {
    await expect(setGoal(reader, 2026, "chapters", 10)).rejects.toThrow(/unknown goal unit/);
    await expect(setGoal(reader, 2026, "pages", 0)).rejects.toThrow();
    await expect(setGoal(reader, 2026, "pages", 500_001)).rejects.toThrow();
    await expect(setGoal(reader, 2026, "hours", 5_001)).rejects.toThrow();
    await expect(setGoal(reader, 2026, "books", 1_001)).rejects.toThrow();
    await expect(setGoal(reader, 1999, "pages", 10)).rejects.toThrow();
    await setGoal(reader, 2026, "pages", 500_000);
    await setGoal(reader, 2026, "hours", 5_000);
  });

  it("removes the goal, whichever kind it is", async () => {
    await setGoal(reader, 2026, null, null);
    await setGoal(reader, 2027, null, null);
    expect(await stored()).toEqual([]);
    expect(await goalAs(reader)).toEqual([]);
  });

  it("keeps the week ring's target between one and seven days", async () => {
    const set = (n: number) => db.as(reader, (q) => q("update public.user_settings set week_days_goal = $1 where user_id = $2 returning week_days_goal", [n, reader]));
    expect(await set(3)).toEqual([{ week_days_goal: 3 }]);
    expect(await set(7)).toEqual([{ week_days_goal: 7 }]);
    await expect(set(0)).rejects.toThrow();
    await expect(set(8)).rejects.toThrow();
  });
});

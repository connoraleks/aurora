import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// The reading timer: one per reader, only theirs, changed through the functions; minutes on a
// log count as time read (reading_days) and toward an hours goal.

let db: TestDb;
let reader: string;
let other: string;
let readerBook: string;
let otherBook: string;

type Timer = { user_book_id: string; started_at: Date; paused_at: Date | null; paused_seconds: number };

async function shelve(user: string, title: string, pages = 300) {
  return db.as(user, async (q) => {
    const [{ id: bookId }] = await q<{ id: string }>("select public.upsert_book($1, p_page_count => $2::int) as id", [title, pages]);
    const [{ id }] = await q<{ id: string }>("insert into public.user_books (book_id, status, format) values ($1, 'reading', 'physical') returning id", [
      bookId,
    ]);
    return id;
  });
}

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("timer-reader@example.com");
  other = await db.createUser("timer-other@example.com");
  readerBook = await shelve(reader, "Timed book");
  otherBook = await shelve(other, "Someone else's book");
});

afterAll(async () => {
  await db?.close();
});

describe("reading timer", () => {
  it("starts on your own book, and only yours", async () => {
    const [row] = await db.as(reader, (q) => q<Timer>("select * from public.start_reading_timer($1)", [readerBook]));
    expect(row.user_book_id).toBe(readerBook);
    expect(row.paused_at).toBeNull();
    await expect(db.as(reader, (q) => q("select public.start_reading_timer($1)", [otherBook]))).rejects.toThrow(/not your library entry/);
    await expect(db.as(null, (q) => q("select public.start_reading_timer($1)", [readerBook]))).rejects.toThrow();
  });

  it("is seen and removed only by its reader, and can't be written directly", async () => {
    expect(await db.as(other, (q) => q("select * from public.reading_timers"))).toHaveLength(0);
    expect(await db.as(reader, (q) => q("select * from public.reading_timers"))).toHaveLength(1);
    await db.as(other, (q) => q("delete from public.reading_timers"));
    expect(await db.admin("select * from public.reading_timers where user_id = $1", [reader])).toHaveLength(1);
    await expect(
      db.as(other, (q) => q("insert into public.reading_timers (user_id, user_book_id) values ($1, $2)", [other, readerBook])),
    ).rejects.toThrow();
    await expect(db.as(reader, (q) => q("update public.reading_timers set paused_seconds = 0"))).rejects.toThrow();
  });

  it("pauses and resumes, adding the pause to paused_seconds", async () => {
    // Started ten minutes ago, paused five minutes ago.
    await db.admin(
      "update public.reading_timers set started_at = now() - interval '10 minutes', paused_at = null, paused_seconds = 0 where user_id = $1",
      [reader],
    );
    const [paused] = await db.as(reader, (q) => q<Timer>("select * from public.pause_reading_timer()"));
    expect(paused.paused_at).not.toBeNull();
    // Pausing twice keeps the first pause.
    const [again] = await db.as(reader, (q) => q<Timer>("select * from public.pause_reading_timer()"));
    expect(again.paused_at?.getTime()).toBe(paused.paused_at?.getTime());
    await db.admin("update public.reading_timers set paused_at = now() - interval '5 minutes' where user_id = $1", [reader]);
    const [resumed] = await db.as(reader, (q) => q<Timer>("select * from public.resume_reading_timer()"));
    expect(resumed.paused_at).toBeNull();
    expect(resumed.paused_seconds).toBeGreaterThanOrEqual(299);
    expect(resumed.paused_seconds).toBeLessThanOrEqual(301);
    // Nobody else's timer moves.
    expect(await db.as(other, (q) => q("select * from public.pause_reading_timer()"))).toEqual([{ user_id: null, user_book_id: null, started_at: null, paused_at: null, paused_seconds: null }]);
  });

  it("starting again replaces the running timer", async () => {
    const second = await shelve(reader, "Another timed book");
    await db.as(reader, (q) => q("select public.start_reading_timer($1)", [second]));
    const rows = await db.admin<Timer>("select * from public.reading_timers where user_id = $1", [reader]);
    expect(rows).toHaveLength(1);
    expect(rows[0].user_book_id).toBe(second);
    expect(rows[0].paused_seconds).toBe(0);
  });

  it("goes away with the book it was timing", async () => {
    const doomed = await shelve(reader, "Removed while timing");
    await db.as(reader, (q) => q("select public.start_reading_timer($1)", [doomed]));
    await db.as(reader, (q) => q("delete from public.user_books where id = $1", [doomed]));
    expect(await db.admin("select * from public.reading_timers where user_id = $1", [reader])).toHaveLength(0);
  });
});

describe("minutes on a log", () => {
  it("keeps to a day at most", async () => {
    const insert = (minutes: number) =>
      db.as(reader, (q) =>
        q("insert into public.progress_events (user_book_id, format, percent, minutes) values ($1, 'physical', 5, $2)", [readerBook, minutes]),
      );
    await expect(insert(0)).rejects.toThrow();
    await expect(insert(1441)).rejects.toThrow();
  });

  it("counts as time read, also when the place didn't move, and toward an hours goal", async () => {
    const book = await shelve(reader, "Minutes book", 200);
    const log = (percent: number, at: string, minutes: number | null) =>
      db.as(reader, (q) =>
        q("insert into public.progress_events (user_book_id, format, percent, created_at, minutes) values ($1, 'physical', $2, $3, $4)", [
          book,
          percent,
          at,
          minutes,
        ]),
      );
    await log(10, "2026-03-01T10:00:00Z", 45);
    await log(5, "2026-03-02T10:00:00Z", 30); // went back: time still counts
    await log(20, "2026-03-03T10:00:00Z", null); // no timer: pages only
    const days = await db.as(reader, (q) =>
      q<{ day: string; pages: number; minutes: number }>(
        "select to_char(day, 'YYYY-MM-DD') as day, pages, minutes from public.reading_days('UTC') where day between '2026-03-01' and '2026-03-03'",
      ),
    );
    expect(days).toEqual([
      { day: "2026-03-01", pages: 20, minutes: 45 },
      { day: "2026-03-02", pages: 0, minutes: 30 },
      { day: "2026-03-03", pages: 20, minutes: 0 },
    ]);

    // 45 + 30 minutes this year, plus 55 more: two whole hours, rounded down.
    await log(30, "2026-03-04T10:00:00Z", 50);
    await db.as(reader, (q) => q("select public.set_reading_goal(2026, 'hours', 10)"));
    const [goal] = await db.as(reader, (q) => q<{ unit: string; done: number }>("select unit, done from public.reader_goal($1, 2026, 'UTC')", [reader]));
    expect(goal).toEqual({ unit: "hours", done: 2 });
  });

  it("lets the Today ring count minutes", async () => {
    await db.as(reader, (q) =>
      q("insert into public.user_settings (user_id, daily_goal_unit, daily_goal_minutes) values ($1, 'minutes', 45)", [reader]),
    );
    await expect(db.as(reader, (q) => q("update public.user_settings set daily_goal_unit = 'hours'"))).rejects.toThrow();
    await expect(db.as(reader, (q) => q("update public.user_settings set daily_goal_minutes = 0"))).rejects.toThrow();
    const [row] = await db.admin("select daily_goal_unit, daily_goal_minutes, daily_goal_pages from public.user_settings where user_id = $1", [reader]);
    expect(row).toEqual({ daily_goal_unit: "minutes", daily_goal_minutes: 45, daily_goal_pages: 20 });
  });
});

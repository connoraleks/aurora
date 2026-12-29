import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// Finish times and reading speed: when a read starts, who is ranked and who sees it, and pages an
// hour from measured time, timed minutes or a screenshot's speed, for its reader only.

let db: TestDb;
let connor: string;
let priya: string;
let stranger: string;

const DAY = 86_400_000;
const date = (daysAgo: number) => new Date(Date.now() - daysAgo * DAY).toISOString().slice(0, 10);

let books = 0;
async function book(pages: number | null = 300, more: { audio?: number; comic?: string } = {}): Promise<string> {
  const [row] = await db.admin<{ id: string }>(
    "insert into public.books (title, authors, page_count, audio_seconds, comic_kind) values ($1, '{Finn Author}', $2, $3, $4) returning id",
    [`Finish book ${(books += 1)}`, pages, more.audio ?? null, more.comic ?? null],
  );
  return row.id;
}

async function add(user: string, bookId: string, status = "reading", extra: Record<string, unknown> = {}): Promise<string> {
  const keys = Object.keys(extra);
  const [row] = await db.as(user, (q) =>
    q<{ id: string }>(
      `insert into public.user_books (book_id, status${keys.map((k) => `, ${k}`).join("")}) values ($1, $2${keys.map((_, i) => `, $${i + 3}`).join("")}) returning id`,
      [bookId, status, ...Object.values(extra)],
    ),
  );
  return row.id;
}

type Log = { percent: number; format?: string; minutes?: number; measured?: unknown; readAlong?: boolean; source?: string };
const log = (user: string, copy: string, l: Log) =>
  db.as(user, async (q) => {
    const [row] = await q<{ id: string; measured: unknown }>(
      `insert into public.progress_events (user_book_id, format, percent, minutes, measured, read_along, source)
       values ($1, $2, $3, $4, $5, $6, $7) returning id, measured`,
      [copy, l.format ?? "ebook", l.percent, l.minutes ?? null, l.measured === undefined ? null : JSON.stringify(l.measured), l.readAlong ?? false, l.source ?? "manual"],
    );
    return row;
  });

/** A read that happened `started` to `finished` days ago, with its logs moved to those days. */
async function read(user: string, bookId: string, started: number, finished: number, logs: { ago: number; percent: number }[], format = "ebook"): Promise<string> {
  const copy = await add(user, bookId, "reading", { format });
  for (const l of [...logs, { ago: finished, percent: 100 }]) {
    const { id } = await log(user, copy, { percent: l.percent, format });
    await db.admin("update public.progress_events set created_at = now() - $2 * interval '1 day', recorded_at = now() - $2 * interval '1 day' where id = $1", [id, l.ago]);
  }
  await db.admin("update public.user_books set created_at = now() - $2 * interval '1 day', started_on = $3, finished_on = $4 where id = $1", [
    copy,
    started,
    date(started),
    date(finished),
  ]);
  return copy;
}

const dates = async (copy: string) =>
  (
    await db.admin<{ started_on: string | null; finished_on: string | null; status: string }>(
      "select started_on::text, finished_on::text, status from public.user_books where id = $1",
      [copy],
    )
  )[0];

type Row = { user_id: string; place: number | null; days: number | null; day: number | null; progress_percent: string | null };
const times = (viewer: string, bookId: string) => db.as(viewer, (q) => q<Row>("select * from public.finish_times($1)", [bookId]));
type Speed = { book_id: string; listening: boolean; pages: string; seconds: number; speed: string | null; estimated: boolean };
const speeds = (viewer: string, bookId: string | null = null) => db.as(viewer, (q) => q<Speed>("select * from public.my_reading_speeds($1)", [bookId]));

beforeAll(async () => {
  db = await createTestDb();
  connor = await db.createUser("finish-connor@example.com", { display_name: "Connor" });
  priya = await db.createUser("finish-priya@example.com", { display_name: "Priya" });
  stranger = await db.createUser("finish-stranger@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [connor, priya]);
});

afterAll(async () => {
  await db?.close();
});

describe("when a read starts", () => {
  it("is the day it moves to Reading now, and a later log doesn't change it", async () => {
    const copy = await add(connor, await book(), "want_to_read");
    expect((await dates(copy)).started_on).toBeNull();
    await db.as(connor, (q) => q("update public.user_books set status = 'reading' where id = $1", [copy]));
    expect((await dates(copy)).started_on).toBe(date(0));
    await db.admin("update public.user_books set started_on = $2 where id = $1", [copy, date(3)]);
    await log(connor, copy, { percent: 20 });
    expect((await dates(copy)).started_on).toBe(date(3));
  });

  it("is today for a book added as being read, but not one an import brought", async () => {
    expect((await dates(await add(connor, await book()))).started_on).toBe(date(0));
    expect((await dates(await add(connor, await book(), "reading", { source: "goodreads" }))).started_on).toBeNull();
  });

  it("is the reader's own day, not UTC's", async () => {
    const far = await db.createUser("finish-far@example.com");
    await db.admin("insert into public.user_settings (user_id, time_zone) values ($1, 'Pacific/Kiritimati') on conflict (user_id) do update set time_zone = excluded.time_zone", [far]);
    const copy = await add(far, await book());
    const [{ day }] = await db.admin<{ day: string }>("select (now() at time zone 'Pacific/Kiritimati')::date::text as day");
    expect((await dates(copy)).started_on).toBe(day);
    // Finishing the same day never lands before the start.
    await db.as(far, (q) => q("update public.user_books set status = 'finished' where id = $1", [copy]));
    expect(await dates(copy)).toMatchObject({ started_on: day, finished_on: day });
  });

  it("starts over when a book is read again, whichever way that's said", async () => {
    const moved = await read(connor, await book(), 60, 50, [{ ago: 55, percent: 40 }]);
    await db.as(connor, (q) => q("update public.user_books set status = 'reading' where id = $1", [moved]));
    expect(await dates(moved)).toMatchObject({ started_on: date(0), finished_on: null });

    const logged = await read(connor, await book(), 60, 50, [{ ago: 55, percent: 40 }]);
    await log(connor, logged, { percent: 4 });
    expect(await dates(logged)).toMatchObject({ status: "reading", started_on: date(0), finished_on: null });
  });

  it("stays when a finish is taken back, or a book put down is picked up again", async () => {
    const slip = await read(connor, await book(), 9, 1, [{ ago: 5, percent: 80 }]);
    await db.as(connor, (q) => q("update public.user_books set status = 'reading' where id = $1", [slip]));
    expect((await dates(slip)).started_on).toBe(date(9));

    const stopped = await add(connor, await book());
    await log(connor, stopped, { percent: 30 });
    await db.admin("update public.user_books set started_on = $2 where id = $1", [stopped, date(40)]);
    await db.as(connor, (q) => q("update public.user_books set status = 'did_not_finish' where id = $1", [stopped]));
    await db.as(connor, (q) => q("update public.user_books set status = 'reading' where id = $1", [stopped]));
    expect((await dates(stopped)).started_on).toBe(date(40));
  });

  it("comes back with Undo", async () => {
    const copy = await read(connor, await book(), 60, 50, [{ ago: 55, percent: 40 }]);
    const [{ point }] = await db.as(connor, (q) => q<{ point: unknown }>("select public.shelf_undo_point($1) as point", [copy]));
    await db.as(connor, (q) => q("update public.user_books set status = 'reading' where id = $1", [copy]));
    await db.as(connor, (q) => q("select public.undo_shelf_move($1, $2)", [copy, JSON.stringify(point)]));
    expect(await dates(copy)).toEqual({ status: "finished", started_on: date(60), finished_on: date(50) });
  });

  it("gives way to a finish date from before it", async () => {
    const copy = await add(connor, await book());
    await db.as(connor, (q) => q("select public.finish_book_earlier($1, $2)", [copy, date(200)]));
    expect(await dates(copy)).toEqual({ status: "finished", started_on: null, finished_on: date(200) });
  });
});

describe("finish times", () => {
  it("rank you and your people by days, with ties sharing a place, for the same book in any edition", async () => {
    const it = await book();
    const sam = await db.createUser("finish-sam@example.com");
    const leo = await db.createUser("finish-leo@example.com");
    for (const friend of [sam, leo]) await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [connor, friend]);
    await read(connor, it, 20, 12, [{ ago: 15, percent: 50 }]);
    const [{ title }] = await db.admin<{ title: string }>("select title from public.books where id = $1", [it]);
    const [other] = await db.admin<{ id: string }>("insert into public.books (title, authors, page_count) values ($1, '{Finn Author}', 310) returning id", [title]);
    await read(priya, other.id, 30, 24, [{ ago: 28, percent: 40 }], "audiobook");
    await read(sam, it, 30, 24, [{ ago: 28, percent: 40 }]);
    await read(stranger, it, 5, 4, [{ ago: 5, percent: 20 }]);
    const reading = await add(leo, it);
    await log(leo, reading, { percent: 71 });
    await db.admin("update public.user_books set started_on = $2 where id = $1", [reading, date(3)]);

    const rows = await times(connor, it);
    expect(rows.map((r) => [r.user_id, r.place, r.days, r.day])).toEqual([
      ...[priya, sam].map((id) => [id, 1, 7, null]).sort((a, b) => rows.findIndex((r) => r.user_id === a[0]) - rows.findIndex((r) => r.user_id === b[0])),
      [connor, 3, 9, null],
      [leo, null, null, 4],
    ]);
    expect(Number(rows[3].progress_percent)).toBe(71);
    await expect(db.as(null, (q) => q("select * from public.finish_times($1)", [it]))).rejects.toThrow(/permission denied/);
  });

  it("leave out private copies and readers who hide their dates, except your own", async () => {
    const it = await book();
    const mine = await read(connor, it, 20, 12, [{ ago: 15, percent: 50 }]);
    const theirs = await read(priya, it, 20, 14, [{ ago: 15, percent: 50 }]);
    expect(await times(connor, it)).toHaveLength(2);
    await db.admin("update public.user_books set private = true where id = any($1)", [[mine, theirs]]);
    expect((await times(connor, it)).map((r) => r.user_id)).toEqual([connor]);
    await db.admin("update public.user_books set private = false where id = any($1)", [[mine, theirs]]);
    await db.admin("insert into public.user_settings (user_id, bookcase_show_dates) values ($1, false), ($2, false) on conflict (user_id) do update set bookcase_show_dates = false", [connor, priya]);
    expect((await times(connor, it)).map((r) => r.user_id)).toEqual([connor]);
    await db.admin("update public.user_settings set bookcase_show_dates = true where user_id = any($1)", [[connor, priya]]);
  });

  it("count only a read the app saw: its start, a log along the way and its finish", async () => {
    const days = async (copy: string) => (await db.admin<{ d: number | null }>("select app.finish_days($1) as d", [copy]))[0].d;
    const good = await read(connor, await book(), 20, 12, [{ ago: 15, percent: 50 }]);
    expect(await days(good)).toBe(9);
    // Nothing in between.
    expect(await days(await read(connor, await book(), 20, 12, []))).toBeNull();
    // Most of the way through on day one: started before the app knew.
    expect(await days(await read(connor, await book(), 20, 12, [{ ago: 20, percent: 60 }]))).toBeNull();
    // On the shelf only after its first day.
    const late = await read(connor, await book(), 20, 12, [{ ago: 15, percent: 50 }]);
    await db.admin("update public.user_books set created_at = now() - interval '15 days' where id = $1", [late]);
    expect(await days(late)).toBeNull();
    // Finish date changed by hand.
    const moved = await read(connor, await book(), 20, 12, [{ ago: 15, percent: 50 }]);
    await db.admin("update public.user_books set finished_on = $2 where id = $1", [moved, date(17)]);
    expect(await days(moved)).toBeNull();
    // Progress brought in from elsewhere.
    const imported = await read(connor, await book(), 20, 12, [{ ago: 15, percent: 50 }]);
    await db.admin("update public.progress_events set source = 'goodreads' where user_book_id = $1 and percent < 100", [imported]);
    expect(await days(imported)).toBeNull();
    // A single comic issue.
    expect(await days(await read(connor, await book(22, { comic: "issue" }), 20, 12, [{ ago: 15, percent: 50 }]))).toBeNull();
  });
});

describe("a club's finish times", () => {
  it("show to its members once it has met", async () => {
    const it = await book();
    const [club] = await db.as(connor, (q) => q<{ id: string }>("select public.create_club('Finishers') as id"));
    await db.admin("insert into public.club_memberships (club_id, user_id) values ($1, $2)", [club.id, priya]);
    const [pick] = await db.admin<{ id: string }>(
      "insert into public.club_books (club_id, book_id, status, created_at) values ($1, $2, 'current', now() - interval '30 days') returning id",
      [club.id, it],
    );
    await read(connor, it, 20, 17, [{ ago: 19, percent: 50 }]);
    await read(priya, it, 20, 15, [{ ago: 19, percent: 50 }]);
    const list = (who: string) => db.as(who, (q) => q<Row>("select * from public.club_finish_times($1)", [pick.id]));
    expect(await list(connor)).toEqual([]);
    await db.admin("insert into public.meetings (club_id, club_book_id, title, starts_at, timezone) values ($1, $2, 'Book talk', now() - interval '1 day', 'UTC')", [club.id, pick.id]);
    expect((await list(priya)).map((r) => [r.user_id, r.place, r.days])).toEqual([
      [connor, 1, 4],
      [priya, 2, 6],
    ]);
    expect(await list(stranger)).toEqual([]);
    // Read long before the club picked it.
    await db.admin("update public.club_books set created_at = now() - interval '15 days' where id = $1", [pick.id]);
    expect((await list(priya)).map((r) => r.user_id)).toEqual([priya]);
  });
});

describe("time measured while reading", () => {
  it("leaves the log, which friends can read, for a table only its reader can", async () => {
    const copy = await add(connor, await book());
    const { id, measured } = await log(connor, copy, { percent: 10, measured: { percent: 10, seconds: 1800, listening: false } });
    expect(measured).toBeNull();
    const rows = (who: string) => db.as(who, (q) => q("select * from public.reading_measures where event_id = $1", [id]));
    expect(await rows(connor)).toMatchObject([{ user_id: connor, listening: false, percent: "10.000", seconds: 1800, speed: null }]);
    expect(await db.as(priya, (q) => q("select id from public.progress_events where id = $1", [id]))).toHaveLength(1);
    expect(await rows(priya)).toEqual([]);
    await expect(db.as(connor, (q) => q("insert into public.reading_measures (event_id, user_id, listening, speed) values ($1, $2, true, 2)", [id, connor]))).rejects.toThrow(/permission denied/);
    await expect(db.as(connor, (q) => q("update public.progress_events set measured = '{}' where id = $1", [id]))).rejects.toThrow();
    await db.as(connor, (q) => q("delete from public.progress_events where id = $1", [id]));
    expect(await rows(connor)).toEqual([]);
  });

  it("never stops a log from saving", async () => {
    const copy = await add(connor, await book());
    for (const measured of [{}, "x", { percent: 400, seconds: 20 }, { percent: 1 }, { seconds: 60 }, { speed: 40 }, { percent: "no", seconds: 1 }, { listening: "maybe", speed: 1 }]) {
      const { id } = await log(connor, copy, { percent: 5, measured });
      expect(await db.admin("select 1 from public.reading_measures where event_id = $1", [id]), JSON.stringify(measured)).toEqual([]);
    }
  });
});

describe("pages an hour", () => {
  it("adds up what the app measured, by eye and by ear apart", async () => {
    const it = await book(400, { audio: 36_000 });
    const copy = await add(connor, it, "reading", { format: "ebook" });
    await log(connor, copy, { percent: 5, measured: { percent: 5, seconds: 1800 } });
    await log(connor, copy, { percent: 10, measured: { percent: 5, seconds: 1800 } });
    // A tenth of ten hours heard in half an hour is 2×.
    await log(connor, copy, { percent: 20, readAlong: true, measured: { percent: 10, seconds: 1800 } });
    const rows = await speeds(connor, it);
    expect(rows.map((r) => [r.listening, Number(r.pages), r.seconds, r.speed && Number(r.speed), r.estimated])).toEqual([
      [true, 40, 1800, 2, false],
      [false, 40, 3600, null, false],
    ].sort((a, b) => rows.findIndex((r) => r.listening === a[0]) - rows.findIndex((r) => r.listening === b[0])));
    expect(await speeds(priya, it)).toEqual([]);
  });

  it("uses timed minutes with the place they moved, but not on a first log that wasn't the start", async () => {
    const it = await book(300);
    const copy = await add(connor, it);
    await log(connor, copy, { percent: 10, format: "physical", minutes: 60 });
    await log(connor, copy, { percent: 20, format: "physical" });
    await log(connor, copy, { percent: 30, format: "physical", minutes: 30 });
    expect(await speeds(connor, it)).toMatchObject([{ listening: false, pages: "60.0", seconds: 5400 }]);
    await db.admin("update public.user_books set started_on = $2 where id = $1", [copy, date(4)]);
    expect(await speeds(connor, it)).toMatchObject([{ pages: "30.0", seconds: 1800 }]);
  });

  it("leaves out what can't be reading, a few minutes in all, comics and books of unknown length", async () => {
    const jump = await book(300);
    await log(connor, await add(connor, jump), { percent: 90, minutes: 10 });
    const short = await book(300);
    await log(connor, await add(connor, short), { percent: 1, measured: { percent: 1, seconds: 200 } });
    const comic = await book(200, { comic: "manga" });
    await log(connor, await add(connor, comic), { percent: 20, minutes: 30 });
    const unknown = await book(null);
    await log(connor, await add(connor, unknown), { percent: 10, minutes: 60 });
    for (const id of [jump, short, comic, unknown]) expect(await speeds(connor, id)).toEqual([]);
  });

  it("is an estimate from a screenshot's speed, the latest one, until there's measured time", async () => {
    const it = await book(310, { audio: 36_000 });
    const copy = await add(connor, it, "reading", { format: "audiobook" });
    await log(connor, copy, { percent: 10, format: "audiobook", measured: { speed: 1.2 } });
    await log(connor, copy, { percent: 20, format: "audiobook", measured: { speed: 2 } });
    expect(await speeds(connor, it)).toMatchObject([{ listening: true, pages: "310.0", seconds: 18_000, speed: "2.00", estimated: true }]);
    await log(connor, copy, { percent: 25, format: "audiobook", minutes: 20 });
    expect(await speeds(connor, it)).toMatchObject([{ listening: true, pages: "15.5", seconds: 1200, speed: "1.50", estimated: false }]);

    const noLength = await book(310);
    await log(connor, await add(connor, noLength), { percent: 10, format: "audiobook", measured: { speed: 2 } });
    expect(await speeds(connor, noLength)).toEqual([]);
  });
});

describe("quickest reads", () => {
  it("are your own finished books by pages a day", async () => {
    const reader = await db.createUser("finish-quick@example.com");
    const long = await book(900);
    const short = await book(200);
    await read(reader, long, 20, 11, [{ ago: 15, percent: 50 }]);
    await read(reader, short, 20, 16, [{ ago: 18, percent: 50 }]);
    await read(reader, await book(300), 20, 16, []);
    const rows = await db.as(reader, (q) => q<{ book_id: string; pages: number; days: number }>("select * from public.my_quickest_reads()"));
    expect(rows).toMatchObject([
      { book_id: long, pages: 900, days: 10 },
      { book_id: short, pages: 200, days: 5 },
    ]);
  });
});

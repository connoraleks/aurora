import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
let n = 0;

type Shelf = {
  status: string;
  percent: string;
  started_on: string | null;
  finished_on: string | null;
  library_position: number;
  stack_id: string | null;
};
const shelf = async (id: string) =>
  (
    await db.admin<Shelf>(
      `select status, progress_percent::text as percent, started_on::text, finished_on::text, library_position, stack_id
       from public.user_books where id = $1`,
      [id],
    )
  )[0];
const log = async (id: string) =>
  (await db.admin<{ percent: string }>("select percent::float::text as percent from public.progress_events where user_book_id = $1 order by created_at, id", [id])).map((e) => Number(e.percent));
/** The Reading now row, front to back. */
const row = async () =>
  (
    await db.admin<{ id: string }>(
      "select id from public.user_books where user_id = $1 and status = 'reading' order by library_position, updated_at desc",
      [reader],
    )
  ).map((r) => r.id);
const mine = (sql: string, params: unknown[]) => db.as(reader, (q) => q(sql, params));
const move = (id: string, status: string) => mine("update public.user_books set status = $2 where id = $1", [id, status]);
const entry = (id: string, percent: number, ago = "0 seconds", note: string | null = null, minutes: number | null = null) =>
  mine(
    "insert into public.progress_events (user_book_id, format, percent, created_at, note, minutes) values ($1, 'physical', $2, now() - $3::interval, $4, $5)",
    [id, percent, ago, note, minutes],
  );
const point = async (id: string, who = reader) =>
  (await db.as(who, (q) => q<{ p: unknown }>("select public.shelf_undo_point($1) as p", [id])))[0].p;
const undo = (id: string, p: unknown, who = reader) =>
  db.as(who, (q) => q("select public.undo_shelf_move($1, $2::jsonb)", [id, JSON.stringify(p)]));

/** A book in the reader's library, with what was logged in it (percent, how long ago). */
async function book(status = "reading", ...logged: [number, string][]) {
  const id = await db.as(reader, async (q) => {
    const [{ id: catalog }] = await q<{ id: string }>("select public.upsert_book($1, p_page_count => 300) as id", [`Book ${++n}`]);
    const [made] = await q<{ id: string }>("insert into public.user_books (book_id, status) values ($1, $2) returning id", [catalog, status]);
    return made.id;
  });
  for (const [percent, ago] of logged) await entry(id, percent, ago);
  return id;
}

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("undo-reader@example.com");
  friend = await db.createUser("undo-friend@example.com");
});
afterAll(() => db.close());

describe("a book that leaves Read", () => {
  it("goes back to the last place after a slip, and the slip leaves the log", async () => {
    const id = await book("reading", [20, "3 days"], [44, "1 day"]);
    await entry(id, 100);
    expect(await shelf(id)).toMatchObject({ status: "finished", percent: "100.00" });
    await move(id, "reading");
    expect(await shelf(id)).toMatchObject({ status: "reading", percent: "44.00", finished_on: null });
    expect(await log(id)).toEqual([20, 44]);
  });

  it("keeps a finish that holds a note or minutes, at the place before it", async () => {
    const id = await book("reading", [44, "1 day"]);
    await entry(id, 100, "0 seconds", "What an ending", 30);
    await move(id, "did_not_finish");
    expect(await shelf(id)).toMatchObject({ status: "did_not_finish", percent: "44.00" });
    expect(await log(id)).toEqual([44, 44]);
  });

  it("starts at the beginning when nothing was logged before the finish", async () => {
    const id = await book("reading");
    await entry(id, 100);
    await move(id, "want_to_read");
    expect(await shelf(id)).toMatchObject({ status: "want_to_read", percent: "0.00", finished_on: null });
    expect(await log(id)).toEqual([]);
  });

  it("starts at the beginning when it was read long ago, and keeps that finish in the log", async () => {
    const id = await book("reading", [60, "40 days"], [100, "30 days"]);
    await move(id, "reading");
    expect(await shelf(id)).toMatchObject({ status: "reading", percent: "0.00" });
    expect(await log(id)).toEqual([60, 100]);
  });

  it("goes back to the start of a second read, not into the first", async () => {
    const id = await book("reading", [100, "30 days"]);
    await move(id, "reading");
    await entry(id, 100);
    await move(id, "reading");
    expect(await shelf(id)).toMatchObject({ status: "reading", percent: "0.00" });
    expect(await log(id)).toEqual([100]);
  });

  it("starts at the beginning for a past read with no log", async () => {
    const id = await book("want_to_read");
    await mine("select public.finish_book_earlier($1, '2020-05-01')", [id]);
    await move(id, "reading");
    expect(await shelf(id)).toMatchObject({ status: "reading", percent: "0.00" });
  });

  it("leaves a book alone that a new log took out of Read", async () => {
    const id = await book("reading", [100, "1 day"]);
    await entry(id, 5);
    expect(await shelf(id)).toMatchObject({ status: "reading", percent: "5.00" });
    expect(await log(id)).toEqual([100, 5]);
  });
});

describe("undo", () => {
  it("takes back a finish whole: place, dates, plan, stack and spot in the row", async () => {
    const [a, b, c, d] = [await book("reading", [10, "4 days"]), await book(), await book(), await book()];
    await mine("select public.stack_books($1)", [[a, b, c]]);
    await mine("insert into public.finish_goals (user_book_id, finish_by, remind) values ($1, current_date + 9, false)", [a]);
    const before = await shelf(a);
    const order = await row();
    expect(order.indexOf(a)).toBeGreaterThan(0);

    const p = await point(a);
    await entry(a, 100);
    expect(await shelf(a)).toMatchObject({ status: "finished", stack_id: null });
    await undo(a, p);

    expect(await shelf(a)).toMatchObject({ status: "reading", percent: "10.00", stack_id: before.stack_id, finished_on: null, started_on: before.started_on });
    expect(await log(a)).toEqual([10]);
    expect(await row()).toEqual(order);
    expect(await db.admin("select remind from public.finish_goals where user_book_id = $1 and finish_by = current_date + 9", [a])).toEqual([{ remind: false }]);
    expect(order).toContain(d);
  });

  it("takes back a finish from Want to read, with no start date left behind", async () => {
    const id = await book("want_to_read");
    const p = await point(id);
    await entry(id, 100);
    await undo(id, p);
    expect(await shelf(id)).toMatchObject({ status: "want_to_read", percent: "0.00", started_on: null, finished_on: null });
    expect(await log(id)).toEqual([]);
  });

  it("puts a finish back after the book was moved out of Read", async () => {
    const id = await book("reading", [44, "2 days"]);
    await entry(id, 100, "1 day", null);
    const before = await shelf(id);
    const p = await point(id);
    await move(id, "reading");
    expect(await log(id)).toEqual([44]);
    await undo(id, p);
    expect(await shelf(id)).toEqual(before);
    expect(await log(id)).toEqual([44, 100]);
  });

  it("puts back a finish with a note as it was", async () => {
    const id = await book("reading", [44, "2 days"]);
    await entry(id, 100, "1 day", "Loved it");
    const p = await point(id);
    await move(id, "reading");
    await undo(id, p);
    expect(await log(id)).toEqual([44, 100]);
    expect(await db.admin("select note from public.progress_events where user_book_id = $1 and percent = 100", [id])).toEqual([{ note: "Loved it" }]);
  });

  it("keeps the note written with a finish that is taken back", async () => {
    const id = await book("reading", [44, "2 days"]);
    const p = await point(id);
    await entry(id, 100, "0 seconds", "That ending!", 25);
    await undo(id, p);
    expect(await shelf(id)).toMatchObject({ status: "reading", percent: "44.00", finished_on: null });
    expect(await log(id)).toEqual([44, 44]);
    expect(await db.admin("select note, minutes from public.progress_events where user_book_id = $1 and note is not null", [id])).toEqual([
      { note: "That ending!", minutes: 25 },
    ]);
  });

  it("takes back a past read marked by mistake", async () => {
    const id = await book("reading", [30, "2 days"]);
    const p = await point(id);
    await mine("select public.finish_book_earlier($1, '2020-05-01')", [id]);
    await undo(id, p);
    expect(await shelf(id)).toMatchObject({ status: "reading", percent: "30.00", finished_on: null });
  });

  it("leaves a stack gone that broke up when the book left it", async () => {
    const [a, b] = [await book(), await book()];
    await mine("select public.stack_books($1)", [[a, b]]);
    const p = await point(a);
    await move(a, "did_not_finish");
    await undo(a, p);
    expect(await shelf(a)).toMatchObject({ status: "reading", stack_id: null });
  });

  it("is for your own books only", async () => {
    const id = await book("reading", [44, "1 day"]);
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [reader, friend]);
    expect(await point(id, friend)).toBeNull();
    const p = await point(id);
    await expect(undo(id, p, friend)).rejects.toThrow(/not your shelf entry/);
    await expect(undo(id, {})).rejects.toThrow(/not your shelf entry/);
    await expect(db.as(null, (q) => q("select public.shelf_undo_point($1)", [id]))).rejects.toThrow(/permission denied/);
    expect(await shelf(id)).toMatchObject({ status: "reading", percent: "44.00" });
  });
});

type Moves = { id: string; point: unknown }[];
const moveAll = async (ids: string[], status: string, day: string | null = null, who = reader) =>
  (await db.as(who, (q) => q<{ m: Moves }>("select public.move_books($1, $2, $3) as m", [ids, status, day])))[0].m;
const undoAll = (moves: Moves, who = reader) => db.as(who, (q) => q("select public.undo_move_books($1::jsonb)", [JSON.stringify(moves)]));

describe("several books at once", () => {
  it("move together, and one Undo puts every one back, in the same row", async () => {
    const ids = [await book("reading", [10, "4 days"]), await book("reading", [20, "3 days"]), await book("reading", [30, "2 days"]), await book()];
    const [a, b, c] = ids;
    const [order, before] = [await row(), await Promise.all(ids.map(shelf))];

    const moves = await moveAll([b, a, c], "want_to_read");
    expect(moves.map((m) => m.id)).toEqual([b, a, c]);
    for (const id of [a, b, c]) expect(await shelf(id)).toMatchObject({ status: "want_to_read" });
    expect(await shelf(ids[3])).toMatchObject({ status: "reading" });

    await undoAll(moves);
    expect(await row()).toEqual(order);
    expect((await Promise.all(ids.map(shelf))).map((s) => [s.status, s.percent])).toEqual(before.map((s) => [s.status, s.percent]));
  });

  it("move to Read on a day or on none, and come back from different places", async () => {
    const [read, wanted] = [await book("reading", [44, "2 days"]), await book("want_to_read")];
    const moves = await moveAll([read, wanted], "finished", "2024-05-01");
    for (const id of [read, wanted]) expect(await shelf(id)).toMatchObject({ status: "finished", finished_on: "2024-05-01" });

    // Dropped on "date unknown" after that: Undo brings the day back.
    const dateless = await moveAll([read], "finished");
    expect(await shelf(read)).toMatchObject({ status: "finished", finished_on: null });
    await undoAll(dateless);
    expect(await shelf(read)).toMatchObject({ status: "finished", finished_on: "2024-05-01" });

    await undoAll(moves);
    expect(await shelf(read)).toMatchObject({ status: "reading", percent: "44.00", finished_on: null });
    expect(await shelf(wanted)).toMatchObject({ status: "want_to_read", percent: "0.00", finished_on: null });
  });

  it("bring a finish back that leaving Read dropped", async () => {
    const id = await book("reading", [44, "2 days"], [100, "1 day"]);
    const moves = await moveAll([id], "did_not_finish");
    expect(await log(id)).toEqual([44]);
    await undoAll(moves);
    expect(await shelf(id)).toMatchObject({ status: "finished", percent: "100.00" });
    expect(await log(id)).toEqual([44, 100]);
  });

  it("are your own only, and no more than 500", async () => {
    const id = await book("reading", [44, "1 day"]);
    expect(await moveAll([id], "want_to_read", null, friend)).toEqual([]);
    expect(await shelf(id)).toMatchObject({ status: "reading" });
    const moves = await moveAll([id], "want_to_read");
    await expect(undoAll(moves, friend)).rejects.toThrow(/not your shelf entry/);
    await expect(moveAll(Array(501).fill(id), "reading")).rejects.toThrow(/too many books/);
    await expect(db.as(null, (q) => q("select public.move_books($1, 'reading')", [[id]]))).rejects.toThrow(/permission denied/);
    await expect(db.as(null, (q) => q("select public.undo_move_books('[]')"))).rejects.toThrow(/permission denied/);
  });

  it("the most the apps send at once, 100, go and come back well inside the database's 8 seconds", async () => {
    const ids: string[] = [];
    for (let i = 0; i < 100; i++) ids.push(await book("want_to_read"));
    const started = Date.now();
    const moves = await moveAll(ids, "reading");
    const moved = Date.now();
    await undoAll(moves);
    const took = { move: moved - started, undo: Date.now() - moved };
    expect(moves).toHaveLength(100);
    expect(took.move, JSON.stringify(took)).toBeLessThan(6000);
    expect(took.undo, JSON.stringify(took)).toBeLessThan(6000);
  }, 120_000);
});

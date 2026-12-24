import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
let entry: string;
let audio: string;

type Goal = { finish_by: string; remind: boolean; set_on: string; from_percent: string };
const goals = (viewer: string) =>
  db.as(viewer, (q) => q<Goal>("select finish_by::text, remind, set_on::text, from_percent::text from public.finish_goals order by finish_by"));
const setGoal = (user: string, book: string, days: number) =>
  db.as(user, (q) =>
    q(
      `insert into public.finish_goals (user_book_id, finish_by) values ($1, current_date + $2::int)
       on conflict (user_book_id) do update set finish_by = excluded.finish_by`,
      [book, days],
    ),
  );
const remind = async () => (await db.admin<{ n: number }>("select public.queue_finish_reminders() as n"))[0].n;
const told = () =>
  db.admin<{ data: Record<string, unknown> }>("select data from public.notifications where user_id = $1 and kind = 'finish_behind'", [reader]);
/** As if the plan had been made `days` ago (the triggers are for people, not for this). */
const backdate = (book: string, days: number) =>
  db.admin(
    `do $$ begin
       set local session_replication_role = replica;
       update public.finish_goals set set_on = current_date - ${days}, reminded_at = null where user_book_id = '${book}';
     end $$`,
  );

async function addBook(title: string, pages: number, format = "physical", seconds: number | null = null) {
  return db.as(reader, async (q) => {
    const [{ id }] = await q<{ id: string }>("select public.upsert_book($1, p_page_count => $2::int) as id", [title, pages]);
    const [row] = await q<{ id: string }>(
      "insert into public.user_books (book_id, status, format, total_seconds, progress_percent) values ($1, 'reading', $2, $3, 20) returning id",
      [id, format, seconds],
    );
    return row.id;
  });
}

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("finish-reader@example.com");
  friend = await db.createUser("finish-friend@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [reader, friend]);
  entry = await addBook("The Salt Road", 400);
  audio = await addBook("The Long Listen", 300, "audiobook", 36_000);
});
afterAll(() => db.close());

describe("finish a book by a date", () => {
  it("starts the plan from today and from where the reader is", async () => {
    await setGoal(reader, entry, 19);
    const [goal] = await goals(reader);
    const [{ today }] = await db.admin<{ today: string }>("select current_date::text as today");
    expect(goal).toMatchObject({ remind: true, set_on: today, from_percent: "20.00" });
  });

  it("is the reader's alone: a friend can't see it, and can't set one on someone else's book", async () => {
    expect(await goals(friend)).toEqual([]);
    await expect(setGoal(friend, audio, 10)).rejects.toThrow(/row-level security/);
    await db.as(friend, (q) => q("delete from public.finish_goals"));
    await db.as(friend, (q) => q("update public.finish_goals set remind = false"));
    expect(await goals(reader)).toMatchObject([{ remind: true }]);
    await expect(db.as(null, (q) => q("select 1 from public.finish_goals"))).rejects.toThrow(/permission denied/);
  });

  it("doesn't let the start of the plan be written by hand", async () => {
    await expect(db.as(reader, (q) => q("update public.finish_goals set from_percent = 90"))).rejects.toThrow(/permission denied/);
  });

  it("reminds only once the reader is more than a day behind, and not again for three days", async () => {
    expect(await remind()).toBe(0);
    await backdate(entry, 1);
    expect(await remind()).toBe(0);
    await backdate(entry, 5);
    expect(await remind()).toBe(1);
    // 80% of 400 pages over the 20 days left, today included.
    expect(await told()).toMatchObject([{ data: { book_title: "The Salt Road", per_day: 16, per_day_unit: "pages" } }]);
    expect(await remind()).toBe(0);
  });

  it("stays quiet when reminders are off or the reader has caught up", async () => {
    await backdate(entry, 5);
    await db.as(reader, (q) => q("update public.finish_goals set remind = false where user_book_id = $1", [entry]));
    expect(await remind()).toBe(0);
    await db.as(reader, (q) => q("update public.finish_goals set remind = true where user_book_id = $1", [entry]));
    await db.as(reader, (q) => q("update public.user_books set progress_percent = 60 where id = $1", [entry]));
    expect(await remind()).toBe(0);
    await db.as(reader, (q) => q("update public.user_books set progress_percent = 20 where id = $1", [entry]));
    expect(await remind()).toBe(1);
  });

  it("counts an audiobook in minutes", async () => {
    await setGoal(reader, audio, 9);
    await backdate(audio, 5);
    expect(await remind()).toBe(1);
    // 80% of 10 hours over 10 days.
    expect((await told()).map((n) => n.data)).toContainEqual(expect.objectContaining({ per_day: 48, per_day_unit: "minutes" }));
  });

  it("says a book hasn't been started, so the apps don't call it behind", async () => {
    const unstarted = await db.as(reader, async (q) => {
      const [{ id }] = await q<{ id: string }>("select public.upsert_book($1, p_page_count => $2::int) as id", ["Kite Season", 280]);
      const [row] = await q<{ id: string }>("insert into public.user_books (book_id, status, format) values ($1, 'want_to_read', 'physical') returning id", [id]);
      return row.id;
    });
    await setGoal(reader, unstarted, 13);
    await backdate(unstarted, 3);
    await backdate(entry, 5);
    expect(await remind()).toBe(2);
    const data = (await told()).map((n) => n.data);
    // 280 pages over the 14 days left, today included.
    expect(data).toContainEqual(expect.objectContaining({ book_title: "Kite Season", started: false, per_day: 20, per_day_unit: "pages" }));
    expect(data).toContainEqual(expect.objectContaining({ book_title: "The Salt Road", started: true }));
    await db.as(reader, (q) => q("delete from public.finish_goals where user_book_id = $1", [unstarted]));
  });

  it("a plan whose day has passed is left alone, whatever order the checks run in", async () => {
    await db.admin(
      `do $$ begin
         set local session_replication_role = replica;
         update public.finish_goals set set_on = current_date - 3, finish_by = current_date - 4, reminded_at = null where user_book_id = '${audio}';
       end $$`,
    );
    expect(await remind()).toBe(0);
    await setGoal(reader, audio, 9);
  });

  it("a new date starts a new plan; turning reminders off doesn't", async () => {
    await backdate(entry, 5);
    await db.as(reader, (q) => q("update public.finish_goals set remind = false where user_book_id = $1", [entry]));
    const [{ days }] = await db.admin<{ days: number }>("select current_date - set_on as days from public.finish_goals where user_book_id = $1", [entry]);
    expect(days).toBe(5);
    await setGoal(reader, entry, 30);
    const [after] = await db.admin<{ days: number }>("select current_date - set_on as days from public.finish_goals where user_book_id = $1", [entry]);
    expect(after.days).toBe(0);
  });

  it("goes away when the book is finished", async () => {
    await db.as(reader, (q) => q("update public.user_books set status = 'finished' where id = $1", [entry]));
    expect(await goals(reader)).toHaveLength(1);
  });

  it("only the server can queue reminders", async () => {
    await expect(db.as(reader, (q) => q("select public.queue_finish_reminders()"))).rejects.toThrow(/permission denied/);
  });
});

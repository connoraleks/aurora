import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let host: string;
let co: string; // the host's friend, made co-host
let reader: string; // the host's friend
let late: string; // the host's friend, removed later
let outsider: string;
let book: string;
let id: string;

interface Read {
  starts_on: string | null;
  ends_on: string | null;
  my_role: string;
  weeks: { idx: number; label: string; to_percent: number; starts_on: string; ends_on: string }[];
  members: { id: string; role: string; status: string; percent: number | null; rated: boolean; rating: number | null }[];
}

const read = async (viewer: string) => (await db.as(viewer, (q) => q<{ r: Read | null }>("select public.buddy_read($1) as r", [id])))[0].r;
const member = (r: Read | null, who: string) => r?.members.find((m) => m.id === who);
const day = (offset: number) => {
  const d = new Date();
  d.setUTCDate(d.getUTCDate() + offset);
  return d.toISOString().slice(0, 10);
};
const setProgress = (user: string, percent: number, status = "reading", rating: number | null = null) =>
  db.as(user, (q) =>
    q(
      `insert into public.user_books (book_id, status, progress_percent, rating) values ($1, $2, $3, $4)
       on conflict (user_id, book_id) do update set status = excluded.status, progress_percent = excluded.progress_percent, rating = excluded.rating`,
      [book, status, percent, rating],
    ),
  );
const schedule = (who: string, start: string | null, end: string | null, weeks: unknown[] = []) =>
  db.as(who, (q) => q("select public.set_buddy_read_schedule($1, $2, $3, $4)", [id, start, end, JSON.stringify(weeks)]));
const weekNotes = async (user: string) =>
  db.admin<{ data: { label: string; week: number; weeks: number } }>("select data from public.notifications where user_id = $1 and kind = 'buddy_week'", [user]);

beforeAll(async () => {
  db = await createTestDb();
  // These tests are about today, here and in the database: don't start in the last seconds of
  // a day (UTC), or it's tomorrow halfway through (seen on GitHub, 2026-12-30 00:00:00).
  const left = 86_400_000 - (Date.now() % 86_400_000);
  if (left < 5_000) await new Promise((done) => setTimeout(done, left + 100));
  host = await db.createUser("brs-host@example.com");
  co = await db.createUser("brs-co@example.com");
  reader = await db.createUser("brs-reader@example.com");
  late = await db.createUser("brs-late@example.com");
  outsider = await db.createUser("brs-out@example.com");
  for (const f of [co, reader, late]) {
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [host, f]);
  }
  [book] = (await db.admin<{ id: string }>("insert into public.books (title) values ('The Hobbit') returning id")).map((r) => r.id);
});

afterAll(async () => {
  await db?.close();
});

describe("a scheduled buddy read", () => {
  it("starts with dates and makes its starter the host", async () => {
    await expect(db.as(host, (q) => q("select public.start_buddy_read($1, $2, $3, $4)", [book, [co], day(10), day(1)]))).rejects.toThrow(/buddy_read_dates/);
    id = (await db.as(host, (q) => q<{ id: string }>("select public.start_buddy_read($1, $2, $3, $4) as id", [book, [co, reader, late], day(0), day(13)])))[0].id;
    for (const who of [co, reader, late]) await db.as(who, (q) => q("select public.answer_buddy_read($1, true)", [id]));
    const r = await read(host);
    expect(r?.starts_on).toBe(day(0));
    expect(r?.ends_on).toBe(day(13));
    expect(r?.my_role).toBe("host");
    expect(member(r, co)?.role).toBe("reader");
  });

  it("lets only hosts set the weeks, which must stay in order and inside the dates", async () => {
    const weeks = [
      { label: "Chapters 1-9", to_percent: 50, starts_on: day(0), ends_on: day(6) },
      { label: "Chapters 10-19", to_percent: 100, starts_on: day(7), ends_on: day(13) },
    ];
    await expect(schedule(reader, day(0), day(13), weeks)).rejects.toThrow(/not_host/);
    await expect(schedule(outsider, day(0), day(13), weeks)).rejects.toThrow(/not_host/);
    await expect(schedule(host, day(0), day(13), [weeks[1], weeks[0]])).rejects.toThrow(/buddy_schedule_invalid/);
    await expect(schedule(host, day(0), day(5), weeks)).rejects.toThrow(/buddy_schedule_invalid/);
    await expect(schedule(host, null, null, weeks)).rejects.toThrow(/buddy_schedule_invalid/);
    await expect(schedule(host, day(0), day(13), [{ ...weeks[0], label: "" }])).rejects.toThrow(/buddy_schedule_invalid/);
    await schedule(host, day(0), day(13), weeks);
    const r = await read(reader);
    expect(r?.weeks.map((w) => [w.label, Number(w.to_percent)])).toEqual([
      ["Chapters 1-9", 50],
      ["Chapters 10-19", 100],
    ]);
  });

  it("keeps the weeks to the people in the read", async () => {
    expect(await db.as(outsider, (q) => q("select * from public.buddy_read_weeks"))).toHaveLength(0);
    expect(await db.as(reader, (q) => q("select * from public.buddy_read_weeks"))).toHaveLength(2);
    await expect(db.as(host, (q) => q("delete from public.buddy_read_weeks"))).rejects.toThrow(/permission denied/);
  });

  it("reminds readers on the day a week starts, once, unless they're already past it", async () => {
    await setProgress(co, 60);
    const sent = (await db.asServer((q) => q<{ n: number }>("select public.queue_buddy_read_reminders() as n")))[0].n;
    expect(sent).toBe(3); // host, reader, late; co is past 50%
    expect(await weekNotes(co)).toHaveLength(0);
    const [note] = await weekNotes(reader);
    expect(note.data).toMatchObject({ label: "Chapters 1-9", week: 1, weeks: 2 });
    expect((await db.asServer((q) => q<{ n: number }>("select public.queue_buddy_read_reminders() as n")))[0].n).toBe(0);
    // Saving the same schedule again doesn't send it twice.
    const r = await read(host);
    await schedule(host, day(0), day(13), r!.weeks);
    expect((await db.asServer((q) => q<{ n: number }>("select public.queue_buddy_read_reminders() as n")))[0].n).toBe(0);
    await expect(db.as(host, (q) => q("select public.queue_buddy_read_reminders()"))).rejects.toThrow(/permission denied/);
  });

  it("doesn't remind for weeks that began before the schedule was saved", async () => {
    await schedule(host, day(-7), day(6), [
      { label: "Part one", to_percent: 50, starts_on: day(-7), ends_on: day(-1) },
      { label: "Part two", to_percent: 100, starts_on: day(0), ends_on: day(6) },
    ]);
    await db.asServer((q) => q("select public.queue_buddy_read_reminders()"));
    const labels = (await weekNotes(reader)).map((n) => n.data.label);
    expect(labels).not.toContain("Part one");
    expect(labels).toContain("Part two");
  });

  it("lets hosts name co-hosts, who can then edit the schedule", async () => {
    await expect(db.as(reader, (q) => q("select public.set_buddy_cohost($1, $2, true)", [id, co]))).rejects.toThrow(/not_host/);
    await db.as(host, (q) => q("select public.set_buddy_cohost($1, $2, true)", [id, co]));
    expect(member(await read(reader), co)?.role).toBe("cohost");
    await schedule(co, day(0), day(20));
    expect((await read(reader))?.ends_on).toBe(day(20));
    expect((await read(reader))?.weeks).toEqual([]);
    // The host stays the host.
    await expect(db.as(co, (q) => q("select public.set_buddy_cohost($1, $2, false)", [id, host]))).rejects.toThrow(/not in that buddy read/);
  });

  it("lets hosts take someone out for good", async () => {
    await expect(db.as(reader, (q) => q("select public.remove_from_buddy_read($1, $2)", [id, late]))).rejects.toThrow(/not_host/);
    await expect(db.as(co, (q) => q("select public.remove_from_buddy_read($1, $2)", [id, host]))).rejects.toThrow(/not in that buddy read/);
    await db.as(co, (q) => q("select public.remove_from_buddy_read($1, $2)", [id, late]));
    expect(await read(late)).toBeNull();
    expect(member(await read(host), late)).toBeUndefined();
    await db.as(host, (q) => q("select public.invite_to_buddy_read($1, $2)", [id, [late]]));
    expect(await read(late)).toBeNull();
  });

  it("hides a buddy's rating until you finish too", async () => {
    await setProgress(reader, 100, "finished", 9);
    await setProgress(host, 40);
    const before = member(await read(host), reader);
    expect(before?.rated).toBe(true);
    expect(before?.rating).toBeNull();
    expect(member(await read(reader), reader)?.rating).toBe(9);
    // The book page hides it as well while the read is running.
    const people = await db.as(host, (q) => q<{ user_id: string; rating: number | null }>("select user_id, rating from public.book_people($1)", [book]));
    expect(people.find((p) => p.user_id === reader)?.rating).toBeNull();
    await setProgress(host, 100, "finished");
    expect(member(await read(host), reader)?.rating).toBe(9);
    const after = await db.as(host, (q) => q<{ user_id: string; rating: number | null }>("select user_id, rating from public.book_people($1)", [book]));
    expect(after.find((p) => p.user_id === reader)?.rating).toBe(9);
  });

  it("hands hosting to a co-host when the host leaves", async () => {
    await db.as(host, (q) => q("select public.leave_buddy_read($1)", [id]));
    expect(member(await read(reader), co)?.role).toBe("host");
    await db.as(co, (q) => q("select public.leave_buddy_read($1)", [id]));
    expect((await read(reader))?.my_role).toBe("host");
  });
});

describe("a big buddy read", () => {
  it("holds 20 readers", async () => {
    const starter = await db.createUser("brs-big@example.com");
    const friends: string[] = [];
    for (let i = 0; i < 20; i++) {
      const f = await db.createUser(`brs-big-${i}@example.com`);
      await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [starter, f]);
      friends.push(f);
    }
    await expect(db.as(starter, (q) => q("select public.start_buddy_read($1, $2)", [book, friends]))).rejects.toThrow(/buddy_read_full/);
    const big = (await db.as(starter, (q) => q<{ id: string }>("select public.start_buddy_read($1, $2) as id", [book, friends.slice(0, 19)])))[0].id;
    const n = await db.admin<{ n: string }>("select count(*) as n from public.buddy_read_members where buddy_read_id = $1", [big]);
    expect(Number(n[0].n)).toBe(20);
  });
});

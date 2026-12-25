import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let owner: string;
let admin: string;
let member: string;
let hidden: string;
let outsider: string;
let clubId: string;
const books: Record<string, string> = {};
const shelf: Record<string, Record<string, string>> = {};

interface GoalRow {
  year: number;
  kind: string | null;
  target: number | null;
  progress: number;
  members: number;
  contributors: number;
  my_amount: number | null;
  completed_at: string | null;
  can_edit: boolean;
  leaders: { user_id: string; amount: number }[];
}

const thisYear = new Date().getUTCFullYear();
const goal = async (user: string, year: number | null = thisYear) =>
  (await db.as(user, (q) => q<GoalRow>("select * from public.club_goal($1, $2)", [clubId, year])))[0];
const setGoal = (user: string, year: number, kind: string, target: number | null) =>
  db.as(user, (q) => q("select public.set_club_goal($1, $2, $3, $4)", [clubId, year, kind, target]));
const recount = () => db.admin("update public.club_goals set checked_at = null where club_id = $1", [clubId]);

async function finish(user: string, book: string, on: string) {
  await db.admin("update public.user_books set status = 'finished', finished_on = $2 where id = $1", [shelf[user][book], on]);
}
async function log(user: string, book: string, percent: number) {
  const [{ id }] = await db.as(user, (q) =>
    q<{ id: string }>(
      "insert into public.progress_events (user_book_id, format, percent) values ($1, 'ebook', $2) returning id",
      [shelf[user][book], percent],
    ),
  );
  return id;
}

beforeAll(async () => {
  db = await createTestDb();
  owner = await db.createUser("goal-owner@example.com");
  admin = await db.createUser("goal-admin@example.com");
  member = await db.createUser("goal-member@example.com");
  hidden = await db.createUser("goal-hidden@example.com");
  outsider = await db.createUser("goal-outsider@example.com");
  for (const [key, title, pages] of [
    ["one", "Book One", 300],
    ["two", "Book Two", 200],
    ["three", "Book Three", 500],
  ] as const) {
    books[key] = await db.as(owner, async (q) =>
      (await q<{ id: string }>("select public.upsert_book($1, '{}', null, null, 2020, $2) as id", [title, pages]))[0].id,
    );
  }
  for (const u of [owner, admin, member, hidden, outsider]) {
    shelf[u] = {};
    for (const key of Object.keys(books)) {
      shelf[u][key] = await db.as(u, async (q) =>
        (await q<{ id: string }>("insert into public.user_books (book_id, status, format) values ($1, 'reading', 'ebook') returning id", [books[key]]))[0].id,
      );
    }
  }
  clubId = await db.as(owner, async (q) => (await q<{ id: string }>("select public.create_club('Goal Getters') as id"))[0].id);
  const [{ code }] = await db.as(owner, (q) =>
    q<{ code: string }>("insert into public.club_invites (club_id, max_uses) values ($1, 10) returning code", [clubId]),
  );
  for (const u of [admin, member, hidden]) await db.as(u, (q) => q("select public.redeem_club_invite($1)", [code]));
  await db.admin("update public.club_memberships set role = 'admin' where club_id = $1 and user_id = $2", [clubId, admin]);
  // Hidden keeps their reading to themselves: not counted, not shown.
  await db.as(hidden, (q) => q("insert into public.user_settings (user_id, shelf_visibility) values (auth.uid(), 'only_me')"));
});

afterAll(async () => {
  await db?.close();
});

describe("club reading goals", () => {
  it("gives members an empty goal to set, and outsiders nothing", async () => {
    const row = await goal(member);
    expect(row.target).toBeNull();
    expect(row.year).toBe(thisYear);
    expect(row.can_edit).toBe(false);
    expect((await goal(owner)).can_edit).toBe(true);
    expect(await db.as(outsider, (q) => q("select * from public.club_goal($1)", [clubId]))).toHaveLength(0);
    // The table itself is closed to clients.
    await expect(db.as(member, (q) => q("select * from public.club_goals"))).rejects.toThrow(/permission denied/);
  });

  it("lets only the owner and admins set it, for this year or next", async () => {
    await expect(setGoal(member, thisYear, "books", 10)).rejects.toThrow(/owner or an admin/);
    await expect(setGoal(outsider, thisYear, "books", 10)).rejects.toThrow(/owner or an admin/);
    await expect(setGoal(owner, thisYear + 2, "books", 10)).rejects.toThrow(/this year or next/);
    await expect(setGoal(owner, thisYear, "books", 0)).rejects.toThrow(/out of range/);
    await expect(setGoal(owner, thisYear, "pages", 50)).rejects.toThrow(/out of range/);
    await expect(setGoal(owner, thisYear, "minutes", 50)).rejects.toThrow(/books or pages/);
    await setGoal(admin, thisYear, "books", 3);
    const row = await goal(member);
    expect(row).toMatchObject({ kind: "books", target: 3, progress: 0, members: 3, my_amount: 0 });
  });

  it("tells the other members once when a year's goal is set", async () => {
    const notes = await db.admin<{ user_id: string; data: { goal_event: string; target: number; club_name: string } }>(
      "select user_id, data from public.notifications where kind = 'club_goal' and club_id = $1",
      [clubId],
    );
    expect(notes.map((n) => n.user_id).sort()).toEqual([owner, member, hidden].sort());
    expect(notes[0].data).toMatchObject({ goal_event: "set", target: 3, club_name: "Goal Getters" });
    await setGoal(owner, thisYear, "books", 4);
    const again = await db.admin("select 1 from public.notifications where kind = 'club_goal' and club_id = $1", [clubId]);
    expect(again).toHaveLength(3);
  });

  it("counts books finished this year by members who share their reading", async () => {
    await finish(owner, "one", `${thisYear}-01-15`);
    await finish(member, "one", `${thisYear}-02-01`);
    await finish(member, "two", `${thisYear - 1}-12-31`); // last year: not counted
    await finish(hidden, "one", `${thisYear}-03-01`); // "Only me": not counted
    await finish(outsider, "one", `${thisYear}-03-01`); // not in the club
    await recount();
    const row = await goal(member);
    expect(row.progress).toBe(2);
    expect(row.contributors).toBe(2);
    expect(row.my_amount).toBe(1);
    expect(row.completed_at).toBeNull();
    expect(row.leaders.map((l) => l.user_id).sort()).toEqual([owner, member].sort());
    // Hidden isn't counted, so has no share of their own to see.
    expect((await goal(hidden)).my_amount).toBeNull();
  });

  it("is reached when the club gets there, and says so once", async () => {
    await finish(admin, "one", `${thisYear}-04-01`);
    await finish(admin, "two", `${thisYear}-04-02`);
    await recount();
    const row = await goal(owner);
    expect(row.progress).toBe(4);
    expect(row.completed_at).not.toBeNull();
    const reached = () =>
      db.admin<{ user_id: string }>(
        "select user_id from public.notifications where kind = 'club_goal' and club_id = $1 and data ->> 'goal_event' = 'reached'",
        [clubId],
      );
    expect((await reached()).map((n) => n.user_id).sort()).toEqual([owner, admin, member, hidden].sort());
    // Raising the target reopens it; reaching it again doesn't notify twice.
    await setGoal(owner, thisYear, "books", 6);
    expect((await goal(owner)).completed_at).toBeNull();
    await finish(owner, "two", `${thisYear}-05-01`);
    await finish(owner, "three", `${thisYear}-05-02`);
    await recount();
    expect((await goal(owner)).completed_at).not.toBeNull();
    expect(await reached()).toHaveLength(4);
  });

  it("counts pages read this year when the goal is pages", async () => {
    await setGoal(owner, thisYear, "pages", 1000);
    await log(member, "three", 40); // 200 pages
    await log(admin, "three", 20); // 100 pages
    await log(hidden, "three", 50); // not counted
    await recount();
    const row = await goal(member);
    expect(row.kind).toBe("pages");
    expect(row.progress).toBe(300);
    expect(row.my_amount).toBe(200);
    expect(row.leaders[0]).toMatchObject({ user_id: member, amount: 200 });
  });

  it("counts only members who share their reading with the club", async () => {
    // Admin limits their reading to friends: out of the count, like quests.
    await db.as(admin, (q) => q("insert into public.user_settings (user_id, shelf_visibility) values (auth.uid(), 'friends') on conflict (user_id) do update set shelf_visibility = 'friends'"));
    await recount();
    const row = await goal(member);
    expect(row.progress).toBe(200);
    expect(row.members).toBe(2);
    expect(row.leaders.map((l) => l.user_id)).toEqual([member]);
    expect((await goal(admin)).my_amount).toBeNull();
  });

  it("leaves people across a block out of each other's leaders", async () => {
    await db.as(admin, (q) => q("update public.user_settings set shelf_visibility = 'friends_and_clubs'"));
    await recount();
    expect((await goal(member)).leaders.map((l) => l.user_id).sort()).toEqual([admin, member].sort());
    await db.as(owner, (q) => q("insert into public.blocks (blocker_id, blocked_id) values (auth.uid(), $1)", [member]));
    await recount();
    // A block inside the club takes both people out of the count, as with quests.
    const row = await goal(admin);
    expect(row.leaders.map((l) => l.user_id)).toEqual([admin]);
    expect(row.progress).toBe(100);
    await db.as(owner, (q) => q("delete from public.blocks where blocked_id = $1", [member]));
  });

  it("plans next year's goal before it starts, and can take a goal down", async () => {
    await setGoal(owner, thisYear + 1, "books", 24);
    const next = await goal(member, thisYear + 1);
    expect(next).toMatchObject({ year: thisYear + 1, target: 24, progress: 0, contributors: 0 });
    await setGoal(owner, thisYear + 1, "books", null);
    expect((await goal(member, thisYear + 1)).target).toBeNull();
  });

  it("points the screen at next year in December only when this year has no goal", async () => {
    const yearAt = (at: string) =>
      db.admin<{ y: number }>("select app.club_goal_year($1, $2::timestamptz) as y", [clubId, at]).then((r) => r[0].y);
    await db.admin("delete from public.club_goals where club_id = $1", [clubId]);
    expect(await yearAt(`${thisYear}-06-01T00:00:00Z`)).toBe(thisYear);
    expect(await yearAt(`${thisYear}-12-05T00:00:00Z`)).toBe(thisYear + 1);
    await db.admin("insert into public.club_goals (club_id, year, kind, target) values ($1, $2, 'books', 50)", [clubId, thisYear]);
    expect(await yearAt(`${thisYear}-12-05T00:00:00Z`)).toBe(thisYear);
    // Reached: it stays up until the year is over, whether or not next year's is set.
    await db.admin("update public.club_goals set completed_at = now() where club_id = $1", [clubId]);
    expect(await yearAt(`${thisYear}-12-31T23:59:00Z`)).toBe(thisYear);
    await db.admin("insert into public.club_goals (club_id, year, kind, target) values ($1, $2, 'books', 60)", [clubId, thisYear + 1]);
    expect(await yearAt(`${thisYear}-12-31T23:59:00Z`)).toBe(thisYear);
    expect(await yearAt(`${thisYear + 1}-01-01T00:00:00Z`)).toBe(thisYear + 1);
  });
});

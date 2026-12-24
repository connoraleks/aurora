import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;

const set = (user: string, unit: string, from: number, target: number) =>
  db.as(user, (q) =>
    q(
      `insert into public.pace_goals (unit, from_amount, target, ends_on) values ($1, $2, $3, '2027-01-31')
       on conflict (user_id) do update set unit = excluded.unit, from_amount = excluded.from_amount, target = excluded.target`,
      [unit, from, target],
    ),
  );
const goals = (viewer: string) => db.as(viewer, (q) => q("select unit, from_amount, target from public.pace_goals"));

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("pace-reader@example.com");
  friend = await db.createUser("pace-friend@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [reader, friend]);
});
afterAll(() => db.close());

describe("read a little more", () => {
  it("keeps one goal at a time", async () => {
    await set(reader, "pages", 18, 22);
    await set(reader, "minutes", 25, 30);
    expect(await goals(reader)).toEqual([{ unit: "minutes", from_amount: 25, target: 30 }]);
  });

  it("only goes up, and stays within a day", async () => {
    await expect(set(reader, "pages", 18, 18)).rejects.toThrow(/pace_goals_target/);
    await expect(set(reader, "pages", 18, 501)).rejects.toThrow(/pace_goals_target/);
    await expect(set(reader, "minutes", 18, 1441)).rejects.toThrow(/pace_goals_target/);
    await expect(set(reader, "hours", 1, 2)).rejects.toThrow(/pace_goals_unit/);
  });

  it("is the reader's alone, friends included", async () => {
    expect(await goals(friend)).toEqual([]);
    await db.as(friend, (q) => q("update public.pace_goals set target = 400 where user_id = $1", [reader]));
    await db.as(friend, (q) => q("delete from public.pace_goals where user_id = $1", [reader]));
    expect(await goals(reader)).toEqual([{ unit: "minutes", from_amount: 25, target: 30 }]);
    await expect(
      db.as(friend, (q) => q("insert into public.pace_goals (user_id, from_amount, target, ends_on) values ($1, 1, 2, '2027-01-31')", [reader])),
    ).rejects.toThrow(/row-level security/);
  });
});

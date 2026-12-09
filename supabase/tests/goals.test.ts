import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
let stranger: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("goal-reader@example.com");
  friend = await db.createUser("goal-friend@example.com");
  stranger = await db.createUser("goal-stranger@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [
    reader,
    friend,
  ]);
});

afterAll(async () => {
  await db?.close();
});

describe("reading goals", () => {
  it("lets a reader set and change their own goal", async () => {
    await db.as(reader, (q) => q("insert into public.reading_goals (year, books) values (2027, 24)"));
    await db.as(reader, (q) =>
      q(
        "insert into public.reading_goals (year, books) values (2027, 30) on conflict (user_id, year) do update set books = excluded.books",
      ),
    );
    const rows = await db.as(reader, (q) => q("select books from public.reading_goals where user_id = $1", [reader]));
    expect(rows).toEqual([{ books: 30 }]);
  });

  it("shows goals to friends but not strangers, and only the owner can write", async () => {
    expect(
      await db.as(friend, (q) => q("select books from public.reading_goals where user_id = $1", [reader])),
    ).toHaveLength(1);
    expect(
      await db.as(stranger, (q) => q("select books from public.reading_goals where user_id = $1", [reader])),
    ).toHaveLength(0);
    await expect(
      db.as(friend, (q) => q("insert into public.reading_goals (user_id, year, books) values ($1, 2028, 5)", [reader])),
    ).rejects.toThrow();
    const updated = await db.as(friend, (q) =>
      q("update public.reading_goals set books = 1 where user_id = $1 returning books", [reader]),
    );
    expect(updated).toHaveLength(0);
  });

  it("rejects silly targets", async () => {
    await expect(
      db.as(reader, (q) => q("insert into public.reading_goals (year, books) values (2029, 0)")),
    ).rejects.toThrow();
  });
});

import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
let one: string;
let two: string;
let wanted: string;

const place = async (id: string) =>
  (await db.admin<{ read_position: number; library_position: number; updated_at: Date }>(
    "select read_position, library_position, updated_at from public.user_books where id = $1",
    [id],
  ))[0];

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("read-order-reader@example.com");
  friend = await db.createUser("read-order-friend@example.com");
  const rows = await db.admin<{ id: string }>(
    "insert into public.books (title) values ('Read One'), ('Read Two'), ('Wanted') returning id",
  );
  const add = async (book: string, status: string, finished: string | null) =>
    (
      await db.as(reader, (q) =>
        q<{ id: string }>("insert into public.user_books (book_id, status, finished_on) values ($1, $2, $3) returning id", [book, status, finished]),
      )
    )[0].id;
  one = await add(rows[0].id, "finished", "2026-03-01");
  two = await add(rows[1].id, "finished", "2025-03-01");
  wanted = await add(rows[2].id, "want_to_read", null);
});

afterAll(async () => {
  await db.close();
});

describe("your own order of the Read shelf", () => {
  it("saves a place for Read books only, without touching the book or its place within a year", async () => {
    await db.as(reader, (q) => q("select public.reorder_library($1)", [[one]]));
    const before = await place(two);
    await db.as(reader, (q) => q("select public.reorder_read_shelf($1)", [[two, wanted, one]]));
    expect((await place(two)).read_position).toBe(1);
    expect((await place(one)).read_position).toBe(3);
    expect((await place(wanted)).read_position).toBe(0);
    expect((await place(one)).library_position).toBe(1);
    expect((await place(two)).updated_at.getTime()).toBe(before.updated_at.getTime());
  });

  it("ignores someone else's reorder", async () => {
    await db.as(friend, (q) => q("select public.reorder_read_shelf($1)", [[one, two]]));
    expect((await place(two)).read_position).toBe(1);
  });

  it("keeps the place when the finish date moves to another year, and drops it when the book stops being Read", async () => {
    await db.as(reader, (q) => q("update public.user_books set finished_on = '2024-06-01' where id = $1", [one]));
    expect(await place(one)).toMatchObject({ read_position: 3, library_position: 0 });
    await db.as(reader, (q) => q("update public.user_books set status = 'reading' where id = $1", [one]));
    expect((await place(one)).read_position).toBe(0);
  });

  it("is refused to people who aren't signed in", async () => {
    await expect(db.as(null, (q) => q("select public.reorder_read_shelf($1)", [[one]]))).rejects.toThrow();
  });
});

import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string; // owns the bookcase
let friend: string;
let stranger: string;

const settings = (values: Record<string, unknown>) => {
  const cols = Object.keys(values);
  return db.as(reader, (q) =>
    q(
      `insert into public.user_settings (${cols.join(", ")}) values (${cols.map((_, i) => `$${i + 1}`).join(", ")})
       on conflict (user_id) do update set ${cols.map((c) => `${c} = excluded.${c}`).join(", ")}`,
      Object.values(values),
    ),
  );
};

type ShelfRow = { status: string; finished_on: string | null; started_on: string | null };
const shelfAs = (viewer: string) =>
  db.as(viewer, (q) =>
    q<ShelfRow>(
      "select status, finished_on::text as finished_on, started_on::text as started_on from public.profile_shelf($1) order by status::text",
      [reader],
    ),
  );

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("bookcase-reader@example.com");
  friend = await db.createUser("bookcase-friend@example.com");
  stranger = await db.createUser("bookcase-stranger@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [reader, friend]);
  const books = await db.admin<{ id: string }>("insert into public.books (title) values ('One'), ('Two') returning id");
  await db.as(reader, (q) =>
    q(
      "insert into public.user_books (book_id, status, started_on, finished_on) values ($1, 'finished', '2025-03-01', '2025-04-01'), ($2, 'reading', '2026-01-05', null)",
      [books[0].id, books[1].id],
    ),
  );
});

afterAll(async () => {
  await db?.close();
});

describe("how others see your bookcase", () => {
  it("gives people who can see the reader the defaults until the reader chooses", async () => {
    const defaults = { arrange: "status", stack_series: false, show_dates: true, pinned: [], shelf: "none", keepsakes: [], keepsake_spots: {}, back: "blur", edge: "labels" };
    expect(await db.as(friend, (q) => q("select * from public.profile_bookcase($1)", [reader]))).toEqual([defaults]);
    expect(await db.as(reader, (q) => q("select * from public.profile_bookcase($1)", [reader]))).toEqual([defaults]);
    expect(await db.as(stranger, (q) => q("select * from public.profile_bookcase($1)", [reader]))).toEqual([]);
  });

  it("shows the reader's choices to friends, and nothing to strangers", async () => {
    await settings({ bookcase_arrange: "series", bookcase_stack_series: true, bookcase_pinned: ["series-dune"] });
    expect(await db.as(friend, (q) => q("select * from public.profile_bookcase($1)", [reader]))).toEqual([
      { arrange: "series", stack_series: true, show_dates: true, pinned: ["series-dune"], shelf: "none", keepsakes: [], keepsake_spots: {}, back: "blur", edge: "labels" },
    ]);
    expect(await db.as(stranger, (q) => q("select * from public.profile_bookcase($1)", [reader]))).toEqual([]);
    // The settings row itself stays the owner's.
    expect(await db.as(friend, (q) => q("select user_id from public.user_settings where user_id = $1", [reader]))).toEqual([]);
  });

  it("rejects an arrangement that doesn't exist, and too many pins", async () => {
    await expect(settings({ bookcase_arrange: "colour" })).rejects.toThrow();
    await expect(settings({ bookcase_pinned: Array.from({ length: 25 }, (_, i) => `series-${i}`) })).rejects.toThrow();
  });

  it("serves the shelf with dates while the reader shows them", async () => {
    expect(await shelfAs(friend)).toEqual([
      { status: "finished", finished_on: "2025-04-01", started_on: "2025-03-01" },
      { status: "reading", finished_on: null, started_on: "2026-01-05" },
    ]);
    expect(await shelfAs(stranger)).toEqual([]);
  });

  it("blanks the dates for others once the reader hides them, and never for the reader", async () => {
    await settings({ bookcase_show_dates: false });
    expect(await shelfAs(friend)).toEqual([
      { status: "finished", finished_on: null, started_on: null },
      { status: "reading", finished_on: null, started_on: null },
    ]);
    expect(await shelfAs(reader)).toEqual([
      { status: "finished", finished_on: "2025-04-01", started_on: "2025-03-01" },
      { status: "reading", finished_on: null, started_on: "2026-01-05" },
    ]);
    expect(await shelfAs(stranger)).toEqual([]);
    expect(await db.as(friend, (q) => q("select show_dates from public.profile_bookcase($1)", [reader]))).toEqual([{ show_dates: false }]);
  });

  it("follows the shelf's privacy setting", async () => {
    await settings({ shelf_visibility: "only_me" });
    expect(await shelfAs(friend)).toEqual([]);
    expect(await db.as(friend, (q) => q("select * from public.profile_bookcase($1)", [reader]))).toEqual([]);
    await settings({ shelf_visibility: "friends" });
    expect(await shelfAs(friend)).toHaveLength(2);
  });

  it("shows the reader's stacks to friends, read-only, and not to strangers", async () => {
    const [stack] = await db.as(reader, (q) => q<{ id: string }>("insert into public.book_stacks (name) values ('Cozy') returning id"));
    expect(await db.as(friend, (q) => q("select name from public.book_stacks where user_id = $1", [reader]))).toEqual([{ name: "Cozy" }]);
    expect(await db.as(stranger, (q) => q("select name from public.book_stacks where user_id = $1", [reader]))).toEqual([]);
    expect(await db.as(friend, (q) => q("update public.book_stacks set name = 'Mine' where id = $1 returning id", [stack.id]))).toEqual([]);
    expect(await db.as(friend, (q) => q("delete from public.book_stacks where id = $1 returning id", [stack.id]))).toEqual([]);
  });
});

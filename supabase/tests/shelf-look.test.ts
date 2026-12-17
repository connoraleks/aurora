import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string; // owns the bookcase
let friend: string;
let stranger: string;

const settings = (user: string, values: Record<string, unknown>) => {
  const cols = Object.keys(values);
  return db.as(user, (q) =>
    q(
      `insert into public.user_settings (${cols.join(", ")}) values (${cols.map((_, i) => `$${i + 1}`).join(", ")})
       on conflict (user_id) do update set ${cols.map((c) => `${c} = excluded.${c}`).join(", ")}`,
      Object.values(values),
    ),
  );
};

type Look = { shelf: string; keepsakes: string[] };
const lookAs = (viewer: string) => db.as(viewer, (q) => q<Look>("select shelf, keepsakes from public.profile_bookcase($1)", [reader]));
const earn = (key: string) => db.admin("insert into public.user_achievements (user_id, key, level) values ($1, $2, 1)", [reader, key]);

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("shelf-reader@example.com");
  friend = await db.createUser("shelf-friend@example.com");
  stranger = await db.createUser("shelf-stranger@example.com");
  await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [reader, friend]);
});

afterAll(async () => {
  await db?.close();
});

describe("shelf look and keepsakes", () => {
  it("starts with no shelf and no keepsakes", async () => {
    expect(await lookAs(friend)).toEqual([{ shelf: "none", keepsakes: [] }]);
    expect(await lookAs(reader)).toEqual([{ shelf: "none", keepsakes: [] }]);
    expect(await lookAs(stranger)).toEqual([]);
  });

  it("gives every keepsake a stamp of its own", async () => {
    const rows = await db.admin<{ keepsake: string; stamp: string | null }>(
      `select k as keepsake, app.keepsake_stamp(k) as stamp
       from unnest(array['bookends','plant','candle','mug','hourglass','globe','inkwell','trophy','cat','tome']) as k`,
    );
    expect(rows).toHaveLength(10);
    expect(rows.filter((r) => !r.stamp)).toEqual([]);
    expect(new Set(rows.map((r) => r.stamp)).size).toBe(10);
    expect(await db.admin("select app.keepsake_stamp('sword') as stamp")).toEqual([{ stamp: null }]);
  });

  it("shows the shelf to friends, and only the keepsakes whose stamp is held, in the order set out", async () => {
    await settings(reader, { bookcase_shelf: "walnut", bookcase_keepsakes: ["plant", "bookends", "candle"] });
    expect(await lookAs(friend)).toEqual([{ shelf: "walnut", keepsakes: [] }]);

    await earn("bookworm");
    await earn("page_turner");
    expect(await lookAs(friend)).toEqual([{ shelf: "walnut", keepsakes: ["bookends", "candle"] }]);

    await earn("on_a_roll");
    expect(await lookAs(friend)).toEqual([{ shelf: "walnut", keepsakes: ["plant", "bookends", "candle"] }]);
    expect(await lookAs(reader)).toEqual([{ shelf: "walnut", keepsakes: ["plant", "bookends", "candle"] }]);
    expect(await lookAs(stranger)).toEqual([]);
  });

  it("keeps the other bookcase choices in the same row", async () => {
    await settings(reader, { bookcase_arrange: "series" });
    expect(await db.as(friend, (q) => q("select * from public.profile_bookcase($1)", [reader]))).toEqual([
      { arrange: "series", stack_series: false, show_dates: true, pinned: [], shelf: "walnut", keepsakes: ["plant", "bookends", "candle"] },
    ]);
  });

  it("refuses a shelf it doesn't know", async () => {
    await expect(settings(reader, { bookcase_shelf: "marble" })).rejects.toThrow(/user_settings_bookcase_shelf/);
  });

  it("refuses an unknown keepsake, a repeat, and more than six", async () => {
    await expect(settings(reader, { bookcase_keepsakes: ["sword"] })).rejects.toThrow(/user_settings_bookcase_keepsakes/);
    await expect(settings(reader, { bookcase_keepsakes: ["plant", "plant"] })).rejects.toThrow(/user_settings_bookcase_keepsakes/);
    await expect(
      settings(reader, { bookcase_keepsakes: ["bookends", "plant", "candle", "mug", "hourglass", "globe", "inkwell"] }),
    ).rejects.toThrow(/user_settings_bookcase_keepsakes/);
    await settings(reader, { bookcase_keepsakes: ["bookends", "plant", "candle", "mug", "hourglass", "globe"] });
    await settings(reader, { bookcase_keepsakes: [] });
    expect(await lookAs(friend)).toEqual([{ shelf: "walnut", keepsakes: [] }]);
  });

  it("is the reader's alone to change", async () => {
    await expect(
      db.as(friend, (q) => q("update public.user_settings set bookcase_shelf = 'oak' where user_id = $1 returning user_id", [reader])),
    ).resolves.toEqual([]);
    expect(await lookAs(friend)).toEqual([{ shelf: "walnut", keepsakes: [] }]);
  });
});

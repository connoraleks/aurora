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

  const spotsAs = (viewer: string) => db.as(viewer, (q) => q<{ keepsake_spots: unknown }>("select keepsake_spots from public.profile_bookcase($1)", [reader]));

  it("keeps the other bookcase choices in the same row", async () => {
    await settings(reader, { bookcase_arrange: "series" });
    expect(await db.as(friend, (q) => q("select * from public.profile_bookcase($1)", [reader]))).toEqual([
      {
        arrange: "series",
        stack_series: false,
        show_dates: true,
        pinned: [],
        shelf: "walnut",
        keepsakes: ["plant", "bookends", "candle"],
        keepsake_spots: {},
        back: "blur",
      },
    ]);
  });

  it("starts every shelf with the Blur back, and shows the one picked to whoever sees the bookcase", async () => {
    const backAs = (viewer: string) => db.as(viewer, (q) => q<{ back: string }>("select back from public.profile_bookcase($1)", [reader]));
    expect(await db.admin("select bookcase_back from public.user_settings where user_id = $1", [reader])).toEqual([{ bookcase_back: "blur" }]);
    for (const back of ["none", "wood", "color", "blur"]) {
      await settings(reader, { bookcase_back: back });
      expect(await backAs(friend)).toEqual([{ back }]);
      expect(await backAs(reader)).toEqual([{ back }]);
    }
    expect(await backAs(stranger)).toEqual([]);
    await expect(settings(reader, { bookcase_back: "brick" })).rejects.toThrow(/user_settings_bookcase_back/);
    expect(await backAs(friend)).toEqual([{ back: "blur" }]);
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

  it("remembers where a keepsake stands, and shows only the spots of keepsakes set out", async () => {
    const plant = { section: "finished-2025", before: "some-book", order: 1.5 };
    await settings(reader, {
      bookcase_keepsakes: ["plant", "bookends"],
      bookcase_keepsake_spots: JSON.stringify({ plant, candle: { section: "reading" } }),
    });
    // The candle is put away: where it stood stays private (and is kept for when it comes back).
    expect(await spotsAs(friend)).toEqual([{ keepsake_spots: { plant } }]);
    expect(await spotsAs(reader)).toEqual([{ keepsake_spots: { plant } }]);
    expect(await spotsAs(stranger)).toEqual([]);
    await settings(reader, { bookcase_keepsakes: ["plant", "candle"] });
    expect(await spotsAs(friend)).toEqual([{ keepsake_spots: { plant, candle: { section: "reading" } } }]);
  });

  it("doesn't name a private book a keepsake stands before to anyone else", async () => {
    const [{ id: book }] = await db.admin<{ id: string }>("insert into public.books (title) values ('Hush') returning id");
    const [{ id: copy }] = await db.admin<{ id: string }>("insert into public.user_books (user_id, book_id, status) values ($1, $2, 'reading') returning id", [reader, book]);
    const plant = { section: "reading", before: copy, order: 0 };
    await settings(reader, { bookcase_keepsakes: ["plant"], bookcase_keepsake_spots: JSON.stringify({ plant }) });
    expect(await spotsAs(friend)).toEqual([{ keepsake_spots: { plant } }]);
    await db.admin("update public.user_books set private = true where id = $1", [copy]);
    expect(await spotsAs(friend)).toEqual([{ keepsake_spots: { plant: { section: "reading", order: 0 } } }]);
    expect(await spotsAs(reader)).toEqual([{ keepsake_spots: { plant } }]);
  });

  it("refuses spots for unknown keepsakes, and spots it can't read", async () => {
    const ok = { section: "reading" };
    for (const bad of [
      { sword: ok },
      { plant: "reading" },
      { plant: 3 },
      { plant: null },
      { plant: [] },
      { plant: {} },
      { plant: { section: "" } },
      { plant: { section: 3 } },
      { plant: { section: "x".repeat(201) } },
      { plant: { ...ok, before: "" } },
      { plant: { ...ok, before: null } },
      { plant: { ...ok, before: "x".repeat(65) } },
      { plant: { ...ok, order: "1" } },
      { plant: { ...ok, order: 1001 } },
      { plant: { ...ok, note: "hi" } },
      { plant: ok, cat: "reading" },
      ["plant"],
      "plant",
    ]) {
      await expect(settings(reader, { bookcase_keepsake_spots: JSON.stringify(bad) }), JSON.stringify(bad)).rejects.toThrow(/user_settings_bookcase_keepsake_spots/);
    }
    await settings(reader, { bookcase_keepsake_spots: JSON.stringify({}) });
    await settings(reader, { bookcase_keepsakes: [] });
  });

  it("is the reader's alone to change", async () => {
    await expect(
      db.as(friend, (q) => q("update public.user_settings set bookcase_shelf = 'oak' where user_id = $1 returning user_id", [reader])),
    ).resolves.toEqual([]);
    expect(await lookAs(friend)).toEqual([{ shelf: "walnut", keepsakes: [] }]);
  });
});

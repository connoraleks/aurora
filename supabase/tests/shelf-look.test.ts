import { readFileSync } from "node:fs";
import { join } from "node:path";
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
       from unnest(array['bookend_left','bookends','plant','candle','mug','hourglass','globe','inkwell','trophy','cat','tome']) as k`,
    );
    expect(rows).toHaveLength(11);
    expect(rows.filter((r) => !r.stamp)).toEqual([]);
    expect(new Set(rows.map((r) => r.stamp)).size).toBe(11);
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
        edge: "labels",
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

  it("starts every shelf with labels on its edge, and shows the thin one to whoever sees the bookcase", async () => {
    const edgeAs = (viewer: string) => db.as(viewer, (q) => q<{ edge: string }>("select edge from public.profile_bookcase($1)", [reader]));
    expect(await edgeAs(friend)).toEqual([{ edge: "labels" }]);
    for (const edge of ["thin", "names", "labels"]) {
      await settings(reader, { bookcase_edge: edge });
      expect(await edgeAs(friend)).toEqual([{ edge }]);
      expect(await edgeAs(reader)).toEqual([{ edge }]);
    }
    expect(await edgeAs(stranger)).toEqual([]);
    await expect(settings(reader, { bookcase_edge: "round" })).rejects.toThrow(/user_settings_bookcase_edge/);
  });

  it("refuses a shelf it doesn't know", async () => {
    await expect(settings(reader, { bookcase_shelf: "marble" })).rejects.toThrow(/user_settings_bookcase_shelf/);
  });

  it("refuses an unknown keepsake, a repeat, and more than seven", async () => {
    await expect(settings(reader, { bookcase_keepsakes: ["sword"] })).rejects.toThrow(/user_settings_bookcase_keepsakes/);
    await expect(settings(reader, { bookcase_keepsakes: ["plant", "plant"] })).rejects.toThrow(/user_settings_bookcase_keepsakes/);
    await expect(
      settings(reader, { bookcase_keepsakes: ["bookends", "plant", "candle", "mug", "hourglass", "globe", "inkwell", "cat"] }),
    ).rejects.toThrow(/user_settings_bookcase_keepsakes/);
    await settings(reader, { bookcase_keepsakes: ["bookends", "plant", "candle", "mug", "hourglass", "globe", "bookend_left"] });
    await settings(reader, { bookcase_keepsakes: [] });
    expect(await lookAs(friend)).toEqual([{ shelf: "walnut", keepsakes: [] }]);
  });

  // The migration's own statements, run again on shelves as they were before it.
  const split = async () => {
    const sql = readFileSync(join(__dirname, "../migrations/20270321000900_bookend_pair.sql"), "utf8");
    await db.admin(sql.slice(sql.indexOf("insert into public.user_achievements")).split(";\n")[0]);
    await db.admin(sql.slice(sql.indexOf("update public.user_settings s")).split(";\n")[0]);
  };
  const stored = async () =>
    (await db.admin<{ k: string[]; s: Record<string, unknown> }>("select bookcase_keepsakes as k, bookcase_keepsake_spots as s from public.user_settings where user_id = $1", [reader]))[0];

  it("splits bookends already set out into a pair in the same place, putting nothing away", async () => {
    const six = ["plant", "bookends", "candle", "mug", "hourglass", "globe"];
    await settings(reader, { bookcase_keepsakes: six, bookcase_keepsake_spots: "{}" });
    await split();
    expect(await stored()).toEqual({ k: [...six, "bookend_left"], s: {} });

    const spot = { section: "reading", before: "a-book" };
    await settings(reader, { bookcase_keepsakes: six, bookcase_keepsake_spots: JSON.stringify({ bookends: { ...spot, order: 1.5 }, plant: spot }) });
    await split();
    expect((await stored()).s).toEqual({ bookends: { ...spot, order: 1.5 }, bookend_left: { ...spot, order: 1.499 }, plant: spot });

    // Put away, but remembered where it stood: so is the left one.
    await settings(reader, { bookcase_keepsakes: ["plant"], bookcase_keepsake_spots: JSON.stringify({ bookends: spot }) });
    await split();
    expect(await stored()).toEqual({ k: ["plant"], s: { bookends: spot, bookend_left: spot } });

    // Shelves without bookends are left alone.
    await settings(reader, { bookcase_keepsakes: ["plant"], bookcase_keepsake_spots: "{}" });
    await split();
    expect(await stored()).toEqual({ k: ["plant"], s: {} });
  });

  it("gives the left bookend's stamp to whoever has started a book, without announcing it", async () => {
    const started = await db.createUser("shelf-started@example.com");
    const wishing = await db.createUser("shelf-wishing@example.com");
    const [{ id: book }] = await db.admin<{ id: string }>("insert into public.books (title) values ('First') returning id");
    for (const user of [started, wishing]) await db.as(user, (q) => q("select * from public.sync_achievements('UTC')"));
    await db.admin("insert into public.user_books (user_id, book_id, status) values ($1, $3, 'did_not_finish'), ($2, $3, 'want_to_read')", [started, wishing, book]);
    await split();
    const held = await db.admin("select user_id, level, backfilled, seen_at is not null as seen from public.user_achievements where key = 'beginnings' and user_id = any ($1)", [[started, wishing]]);
    expect(held).toEqual([{ user_id: started, level: 1, backfilled: true, seen: true }]);

    // From then on it comes with starting a first book.
    await db.admin("update public.user_books set status = 'reading' where user_id = $1", [wishing]);
    const unseen = await db.as(wishing, (q) => q<{ key: string }>("select key from public.sync_achievements('UTC')"));
    expect(unseen.map((u) => u.key)).toContain("beginnings");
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

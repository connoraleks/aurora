import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;
let friend: string;
let stranger: string;
let blocked: string;
let newcomer: string;

interface Portrait {
  books: number;
  genres: { slug: string; books: number }[];
  genre_books: number;
  formats: { physical: number; ebook: number; audiobook: number };
  format_parts: { physical: number; ebook: number; audiobook: number };
  length: { median_pages: number; books: number } | null;
  series: { started: number; continued: number; completed: number; books: number };
  pace: { median_days: number | null; dated_books: number; last_year: number } | null;
  hours: { morning: number; afternoon: number; evening: number; night: number; days: number; weekend_days: number } | null;
  dates_hidden: boolean;
}

const portrait = async (viewer: string, of: string = reader, tz = "UTC") =>
  (await db.as(viewer, (q) => q<{ p: Portrait | null }>("select public.reader_portrait($1, $2) as p", [of, tz])))[0].p;

const settings = (values: Record<string, unknown>) =>
  db.admin(
    `insert into public.user_settings (user_id, ${Object.keys(values).join(", ")}) values ($1, ${Object.keys(values).map((_, i) => `$${i + 2}`).join(", ")})
     on conflict (user_id) do update set ${Object.keys(values).map((k) => `${k} = excluded.${k}`).join(", ")}`,
    [reader, ...Object.values(values)],
  );

interface Copy {
  title: string;
  subjects?: string[];
  pages?: number | null;
  comic?: "issue" | "collected";
  series?: [name: string, position: number, count: number | null];
  // The reader's copy.
  status?: string;
  format?: "physical" | "ebook" | "audiobook" | null;
  started?: string | null;
  finished?: string | null;
  ownGenre?: string;
  ownSeries?: string;
  totalPages?: number;
}

async function shelve(c: Copy): Promise<string> {
  const [book] = await db.admin<{ id: string }>(
    `insert into public.books (title, subjects, page_count, comic_kind, series_name, series_position, series_count)
     values ($1, $2, $3, $4, $5, $6, $7) returning id`,
    [c.title, c.subjects ?? [], c.pages ?? null, c.comic ?? null, c.series?.[0] ?? null, c.series?.[1] ?? null, c.series?.[2] ?? null],
  );
  const [copy] = await db.admin<{ id: string }>(
    `insert into public.user_books (user_id, book_id, status, format, started_on, finished_on, own_genre, own_series_name, total_pages)
     values ($1, $2, $3, $4, $5, $6, $7, $8, $9) returning id`,
    [reader, book.id, c.status ?? "finished", c.format ?? null, c.started ?? null, c.finished ?? null, c.ownGenre ?? null, c.ownSeries ?? null, c.totalPages ?? null],
  );
  return copy.id;
}

/** A progress entry at a moment (UTC). */
const log = (copy: string, at: string, source = "manual") =>
  db.admin("insert into public.progress_events (user_id, user_book_id, format, percent, source, created_at) values ($1, $2, 'physical', 50, $3, $4)", [reader, copy, source, at]);

const daysAgo = (n: number, hour: number) => {
  const d = new Date(Date.now() - n * 86_400_000);
  d.setUTCHours(hour, 0, 0, 0);
  return d.toISOString();
};
const dateAgo = (n: number) => new Date(Date.now() - n * 86_400_000).toISOString().slice(0, 10);

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("portrait-reader@example.com");
  friend = await db.createUser("portrait-friend@example.com");
  stranger = await db.createUser("portrait-stranger@example.com");
  blocked = await db.createUser("portrait-blocked@example.com");
  newcomer = await db.createUser("portrait-newcomer@example.com");
  for (const other of [friend, blocked]) {
    await db.admin("insert into public.friendships (requester_id, addressee_id, status) values ($1, $2, 'accepted')", [reader, other]);
  }
  await settings({ shelf_visibility: "friends" });

  // Six finished books: three fantasy (one by the reader's own pick), one mystery, a comic
  // volume with no genre of its own, and one the catalog knows nothing about.
  await shelve({ title: "Dune One", subjects: ["fantasy", "adventure"], pages: 400, format: "physical", started: dateAgo(40), finished: dateAgo(31), series: ["Dune Saga", 1, 2] });
  await shelve({ title: "Dune Two", subjects: ["fantasy"], pages: 500, format: "physical", started: dateAgo(30), finished: dateAgo(26), series: ["Dune Saga", 2, 2] });
  await shelve({ title: "Own Pick", subjects: ["romance"], ownGenre: "fantasy", pages: 300, totalPages: 320, format: "audiobook", started: dateAgo(500), finished: dateAgo(480), series: ["Long Run", 1, 9] });
  await shelve({ title: "Whodunit", subjects: ["mystery"], pages: 200, format: "ebook", finished: dateAgo(400), series: ["Catalog Series", 3, null], ownSeries: "" });
  await shelve({ title: "Comic Volume", comic: "collected", pages: 120, format: "physical", started: dateAgo(3), finished: dateAgo(3) });
  await shelve({ title: "Mystery Meat", pages: null, format: null, started: dateAgo(700), finished: dateAgo(20) }); // shelved for years: not a reading span
  // None of these count: an issue, a book still being read, one given up on.
  await shelve({ title: "Issue 1", comic: "issue", subjects: ["horror"], pages: 30, format: "physical", finished: dateAgo(2) });
  const current = await shelve({ title: "Reading", subjects: ["horror"], pages: 900, status: "reading", format: "physical" });
  await shelve({ title: "Dropped", subjects: ["horror"], pages: 900, status: "did_not_finish", format: "physical", finished: dateAgo(5) });

  // Reading days: late on four days (twice on one of them), a morning and an evening on a
  // fifth, plus an import and an old entry that don't count.
  for (const n of [1, 2, 3, 4]) await log(current, daysAgo(n, 23));
  await log(current, daysAgo(1, 2));
  await log(current, daysAgo(5, 8));
  await log(current, daysAgo(5, 19));
  await log(current, daysAgo(6, 23), "goodreads");
  await log(current, daysAgo(400, 14));
});

afterAll(async () => {
  await db?.close();
});

describe("reader_portrait", () => {
  it("adds up the reader's finished books", async () => {
    const p = (await portrait(reader))!;
    expect(p.books).toBe(6);
    expect(p.genres).toEqual([
      { slug: "fantasy", books: 3 },
      { slug: "graphic-novels", books: 1 },
      { slug: "mystery", books: 1 },
    ]);
    expect(p.genre_books).toBe(5);
    expect(p.formats).toEqual({ physical: 3, ebook: 1, audiobook: 1 });
    // Nothing was followed with its audiobook: the same, in thousandths of a book.
    expect(p.format_parts).toEqual({ physical: 3000, ebook: 1000, audiobook: 1000 });
    // The reader's own page count wins (320), the comic is left out: 200, 320, 400, 500.
    expect(p.length).toEqual({ median_pages: 360, books: 4 });
    // Dune Saga (read start to finish) and Long Run; the copy marked "not in a series" is in none.
    expect(p.series).toEqual({ started: 2, continued: 1, completed: 1, books: 3 });
    // 10, 5, 21 and 1 days; the book that sat started for almost two years is left out.
    expect(p.pace).toEqual({ median_days: 8, dated_books: 4, last_year: 4 });
    expect(p.dates_hidden).toBe(false);
  });

  it("counts each part of a day once, without imports or entries over a year old", async () => {
    const p = (await portrait(reader))!;
    // Two late entries on the same day are one night.
    expect(p.hours).toMatchObject({ morning: 1, afternoon: 0, evening: 1, night: 4, days: 5 });
    // The five reading days are 1 to 5 days ago (UTC), so how many fall on a weekend depends
    // on today: none when the suite runs on a Saturday.
    const weekend = [1, 2, 3, 4, 5].filter((n) => [0, 6].includes(new Date(Date.now() - n * 86_400_000).getUTCDay())).length;
    expect(p.hours!.weekend_days).toBe(weekend);
  });

  it("uses the reader's own time zone when the app knows it, else the viewer's", async () => {
    // 23:00 UTC is 08:00 in Tokyo: the four nights become mornings. 08:00 UTC is 17:00 there, 19:00 is 04:00.
    const tokyo = (await portrait(friend, reader, "Asia/Tokyo"))!;
    expect(tokyo.hours).toMatchObject({ morning: 4, evening: 1, night: 1 });
    await settings({ time_zone: "UTC" });
    const own = (await portrait(friend, reader, "Asia/Tokyo"))!;
    expect(own.hours).toMatchObject({ morning: 1, evening: 1, night: 4 });
    await settings({ time_zone: null });
    // A zone Postgres doesn't know falls back to UTC rather than failing.
    expect((await portrait(friend, reader, "Mars/Olympus"))!.hours).toMatchObject({ night: 4 });
  });

  it("is for the people who can see the reader's library", async () => {
    expect(await portrait(friend)).not.toBeNull();
    expect(await portrait(stranger)).toBeNull();
    await db.admin("insert into public.blocks (blocker_id, blocked_id) values ($1, $2)", [reader, blocked]);
    expect(await portrait(blocked)).toBeNull();
    await settings({ shelf_visibility: "only_me" });
    expect(await portrait(friend)).toBeNull();
    expect(await portrait(reader)).not.toBeNull();
    await settings({ shelf_visibility: "everyone" });
    expect((await portrait(stranger))!.books).toBe(6);
    expect(await portrait(blocked)).toBeNull();
    await settings({ shelf_visibility: "friends" });
    await expect(db.as(null, (q) => q("select public.reader_portrait($1)", [reader]))).rejects.toThrow(/permission denied/);
  });

  it("keeps pace and time of day from others when the reader hides their reading dates", async () => {
    await settings({ bookcase_show_dates: false });
    const theirs = (await portrait(friend))!;
    expect(theirs.pace).toBeNull();
    expect(theirs.hours).toBeNull();
    expect(theirs.dates_hidden).toBe(false);
    expect(theirs.books).toBe(6);
    expect(theirs.genres[0]).toEqual({ slug: "fantasy", books: 3 });
    const mine = (await portrait(reader))!;
    expect(mine.pace).toMatchObject({ median_days: 8 });
    expect(mine.hours).toMatchObject({ night: 4 });
    expect(mine.dates_hidden).toBe(true);
    await settings({ bookcase_show_dates: true });
  });

  it("says little about someone who hasn't finished anything", async () => {
    expect(await portrait(newcomer, newcomer)).toEqual({
      books: 0,
      genres: [],
      genre_books: 0,
      formats: { physical: 0, ebook: 0, audiobook: 0 },
      format_parts: { physical: 0, ebook: 0, audiobook: 0 },
      length: null,
      series: { started: 0, continued: 0, completed: 0, books: 0 },
      pace: { median_days: null, dated_books: 0, last_year: 0 },
      hours: { morning: 0, afternoon: 0, evening: 0, night: 0, days: 0, weekend_days: 0 },
      dates_hidden: false,
    });
  });
});

describe("books followed with their audiobook", () => {
  let listener: string;
  const read = async (title: string, format: string | null, entries: [percent: number, readAlong: boolean, source?: string][]) => {
    const [book] = await db.admin<{ id: string }>("insert into public.books (title) values ($1) returning id", [title]);
    const [copy] = await db.admin<{ id: string }>("insert into public.user_books (user_id, book_id, status) values ($1, $2, 'reading') returning id", [listener, book.id]);
    for (const [i, [percent, readAlong, source]] of entries.entries()) {
      await db.admin(
        `insert into public.progress_events (user_id, user_book_id, format, percent, source, read_along, created_at)
         values ($1, $2, 'ebook', $3, $4, $5, now() - interval '1 day' + make_interval(mins => $6))`,
        [listener, copy.id, percent, source ?? "in_app", readAlong, i],
      );
    }
    await db.admin("update public.user_books set format = $2 where id = $1", [copy.id, format]);
  };

  it("are half ebook and half audiobook for the part that was", async () => {
    listener = await db.createUser("portrait-listener@example.com");
    // All of it, half of it, none of it, and a book marked as nothing with a quarter followed.
    await read("All Along", "ebook", [[50, true], [100, true]]);
    await read("Half Along", "ebook", [[50, true], [100, false]]);
    await read("By Eye", "ebook", [[40, false], [100, false]]);
    await read("Unsaid", null, [[75, false], [100, true]]);
    const p = (await portrait(listener, listener))!;
    expect(p.formats).toEqual({ physical: 0, ebook: 3, audiobook: 0 });
    expect(p.format_parts).toEqual({ physical: 0, ebook: 500 + 750 + 1000 + 125, audiobook: 500 + 250 + 125 });
  });

  it("count what the reading gained, not where an import or a step back left it", async () => {
    listener = await db.createUser("portrait-listener-2@example.com");
    // Imported at 60%, back to 20%, then followed to the end: only the 80 since count.
    await read("Came From Elsewhere", "ebook", [[60, false, "storygraph"], [20, false], [100, true]]);
    const p = (await portrait(listener, listener))!;
    expect(p.format_parts).toEqual({ physical: 0, ebook: 500, audiobook: 500 });
  });
});

describe("the portrait panel", () => {
  it("can be placed and hidden like any other panel", async () => {
    await db.as(reader, (q) =>
      q("insert into public.profile_pages (user_id, panel_order, panels_hidden) values ($1, $2, $3) on conflict (user_id) do update set panel_order = excluded.panel_order, panels_hidden = excluded.panels_hidden", [
        reader,
        ["portrait", "reading"],
        ["portrait"],
      ]),
    );
    const [row] = await db.as(friend, (q) => q<{ s: { panels: { order: string[]; hidden: string[] } } }>("select public.profile_space($1) as s", [reader]));
    expect(row.s.panels).toEqual({ order: ["portrait", "reading"], hidden: ["portrait"] });
    await expect(
      db.as(reader, (q) => q("update public.profile_pages set panel_order = $2 where user_id = $1", [reader, ["portrait", "playlist"]])),
    ).rejects.toThrow(/profile_pages_panel_order/);
  });
});

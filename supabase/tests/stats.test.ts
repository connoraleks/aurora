import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { dailyActivity, type StatCopy, type StatEvent } from "@/domain/stats";
import { createTestDb, type TestDb } from "./harness";

// reading_days (SQL) must add up a day exactly as dailyActivity (TypeScript) does: the web
// falls back to the TypeScript version, and both feed the same Stats screens.

let db: TestDb;
let reader: string;
let other: string;

// A small deterministic random generator, so a failure reproduces.
function rng(seed: number) {
  return () => {
    seed = (seed * 1_103_515_245 + 12_345) % 2_147_483_648;
    return seed / 2_147_483_648;
  };
}

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("stats-reader@example.com");
  other = await db.createUser("stats-other@example.com");
});

afterAll(async () => {
  await db?.close();
});

async function seedReader(user: string, seed: number) {
  const rand = rng(seed);
  const formats = ["physical", "ebook", "audiobook"] as const;
  const sources = ["manual", "in_app", "manual", "in_app", "goodreads", "hardcover"] as const;
  const start = Date.parse("2026-01-01T00:00:00Z");
  let clock = start;
  for (let b = 0; b < 12; b++) {
    const format = formats[b % 3];
    const pageCount = b % 4 === 0 ? null : 150 + Math.floor(rand() * 500);
    await db.as(user, async (q) => {
      const [{ id: bookId }] = await q<{ id: string }>("select public.upsert_book($1, p_page_count => $2::int) as id", [
        `Stats book ${seed}-${b}`,
        pageCount,
      ]);
      const [{ id: entryId }] = await q<{ id: string }>(
        "insert into public.user_books (book_id, format, total_pages, total_seconds) values ($1, $2, $3, $4) returning id",
        [bookId, format, b % 5 === 1 ? 320 : null, format === "audiobook" && b % 2 === 0 ? 36_000 + b * 1_000 : null],
      );
      // A walk through the book with back-steps, re-reads, a finish-first book and imports.
      let percent = b === 3 ? 100 : 0;
      const steps = 15 + Math.floor(rand() * 30);
      for (let i = 0; i < steps; i++) {
        const r = rand();
        if (r < 0.65) percent = Math.min(100, percent + Math.round(rand() * 1200) / 100);
        else if (r < 0.8) percent = Math.max(0, percent - Math.round(rand() * 2000) / 100);
        else if (r < 0.85) percent = 100;
        else if (r < 0.9) percent = Math.round(rand() * 5000) / 100;
        clock += Math.floor(rand() * 20 * 3_600_000) + 60_000;
        // Some sittings were timed (the reading timer, or a typed time).
        const minutes = rand() < 0.3 ? 1 + Math.floor(rand() * 120) : null;
        await q(
          "insert into public.progress_events (user_book_id, format, percent, source, created_at, minutes) values ($1, $2, $3, $4, $5, $6)",
          [entryId, format, percent, sources[Math.floor(rand() * sources.length)], new Date(clock).toISOString(), minutes],
        );
      }
    });
  }
}

async function compare(user: string, timeZone: string) {
  return db.as(user, async (q) => {
    const sqlRows = await q<{ day: Date | string; pages: number; seconds: number; listened_pages: number; percent: number; minutes: number }>(
      "select to_char(day, 'YYYY-MM-DD') as day, pages, seconds, listened_pages, percent, minutes from public.reading_days($1)",
      [timeZone],
    );
    const events = await q<{
      user_book_id: string;
      format: StatEvent["format"];
      percent: string;
      source: StatEvent["source"];
      created_at: Date;
      minutes: number | null;
    }>(
      "select user_book_id, format, percent, source, created_at, minutes from public.progress_events where user_id = auth.uid() order by created_at, id",
    );
    const copies = await q<{ id: string; pages: number | null; seconds: number | null }>(
      `select ub.id, coalesce(ub.total_pages, b.page_count) as pages, ub.total_seconds as seconds
       from public.user_books ub join public.books b on b.id = ub.book_id where ub.user_id = auth.uid()`,
    );
    const ts = dailyActivity(
      events.map((e) => ({
        userBookId: e.user_book_id,
        format: e.format,
        percent: Number(e.percent),
        source: e.source,
        createdAt: e.created_at.toISOString(),
        minutes: e.minutes,
      })),
      new Map<string, StatCopy>(copies.map((c) => [c.id, { pages: c.pages, seconds: c.seconds }])),
      timeZone,
    );
    return { sql: sqlRows.map((r) => ({ ...r, percent: Number(r.percent) })), ts: [...ts.values()].sort((a, b) => a.date.localeCompare(b.date)), events: events.length };
  });
}

describe("reading_days", () => {
  it("adds up each day exactly as dailyActivity does", async () => {
    await seedReader(reader, 7);
    for (const tz of ["UTC", "America/New_York", "Pacific/Auckland"]) {
      const { sql, ts, events } = await compare(reader, tz);
      expect(events).toBeGreaterThan(150);
      expect(sql.length).toBe(ts.length);
      expect(sql.length).toBeGreaterThan(20);
      sql.forEach((row, i) => {
        const day = ts[i];
        expect(row.day, tz).toBe(day.date);
        // Float sums can land either side of .5 in a different order: allow one unit.
        expect(Math.abs(row.pages - day.pages), `${tz} ${day.date} pages`).toBeLessThanOrEqual(1);
        expect(Math.abs(row.seconds - day.seconds), `${tz} ${day.date} seconds`).toBeLessThanOrEqual(1);
        expect(Math.abs(row.listened_pages - day.listenedPages), `${tz} ${day.date} listened pages`).toBeLessThanOrEqual(1);
        expect(Math.abs(row.percent - day.percent), `${tz} ${day.date} percent`).toBeLessThanOrEqual(0.011);
        expect(Math.abs(row.minutes - (day.minutes ?? 0)), `${tz} ${day.date} minutes`).toBeLessThanOrEqual(1);
      });
    }
  });

  it("only ever counts the signed-in reader's own reading", async () => {
    await seedReader(other, 11);
    const mine = await db.as(reader, (q) => q("select * from public.reading_days('UTC')"));
    const theirs = await db.as(other, (q) => q("select * from public.reading_days('UTC')"));
    expect(mine.length).toBeGreaterThan(0);
    expect(theirs.length).toBeGreaterThan(0);
    const { sql } = await compare(reader, "UTC");
    expect(mine.length).toBe(sql.length);
  });

  it("can't be called signed out", async () => {
    await expect(db.as(null, (q) => q("select * from public.reading_days('UTC')"))).rejects.toThrow();
  });
});

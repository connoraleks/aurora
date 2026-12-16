import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

// Performance audit 2026-12-16 (20270131000500_speed.sql): time zone names are looked up in a
// copy instead of pg_timezone_names, and policies call auth.uid() once per query.

let db: TestDb;
let reader: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("speed-reader@example.com");
});

afterAll(async () => {
  await db.close();
});

describe("time zone check", () => {
  it("knows the same names as pg_timezone_names", async () => {
    const [row] = await db.admin<{ missing: number }>(
      "select count(*)::int as missing from pg_catalog.pg_timezone_names z where not app.is_time_zone(z.name)",
    );
    expect(row.missing).toBe(0);
  });

  it("falls back to UTC for names Postgres doesn't know", async () => {
    const rows = await db.admin<{ tz: string }>(
      "select app.valid_tz(x) as tz from unnest(array['America/New_York', 'Europe/London', 'Not/A_Zone', '', null]) with ordinality t(x, i) order by i",
    );
    expect(rows.map((r) => r.tz)).toEqual(["America/New_York", "Europe/London", "UTC", "UTC", "UTC"]);
  });

  it("still accepts a zone added after the copy was made", async () => {
    await db.admin("delete from app.time_zone_names where name = 'Asia/Tokyo'");
    const [row] = await db.admin<{ tz: string }>("select app.valid_tz('Asia/Tokyo') as tz");
    expect(row.tz).toBe("Asia/Tokyo");
  });

  it("works for a signed-in reader (achievement board, league)", async () => {
    const board = await db.as(reader, (q) =>
      q("select * from public.achievement_board($1, 'America/Chicago')", [reader]),
    );
    expect(board.length).toBeGreaterThan(0);
    await db.as(reader, (q) => q("select * from public.friend_league('Not/A_Zone', 0)"));
  });
});

describe("row level security", () => {
  it("never calls auth.uid() once per row in a public policy", async () => {
    // Write (select auth.uid()) in policies, so Postgres works it out once per query.
    const rows = await db.admin<{ policy: string }>(
      `select tablename || '.' || policyname as policy from pg_policies
       where schemaname = 'public' and (coalesce(qual, '') || ' ' || coalesce(with_check, '')) ~ '(?<!SELECT )auth\\.uid\\(\\)'`,
    );
    expect(rows.map((r) => r.policy)).toEqual([]);
  });

  it("doesn't use pg_timezone_names outside the time zone check", async () => {
    const rows = await db.admin<{ fn: string }>(
      `select n.nspname || '.' || p.proname as fn from pg_proc p join pg_namespace n on n.oid = p.pronamespace
       where n.nspname in ('public', 'app') and p.prosrc ilike '%pg_timezone_names%' and p.proname <> 'is_time_zone'`,
    );
    expect(rows.map((r) => r.fn)).toEqual([]);
  });
});

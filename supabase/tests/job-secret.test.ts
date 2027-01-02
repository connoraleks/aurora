import { readFileSync } from "node:fs";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("job-reader@example.com");
});

afterAll(async () => {
  await db?.close();
});

const secret = async () => (await db.admin<{ value: string }>("select value from app.config where key = 'job_secret'"))[0].value;
const isSecret = (q: Parameters<Parameters<TestDb["asServer"]>[0]>[0], text: string | null) =>
  q<{ ok: boolean }>("select public.is_job_secret($1) as ok", [text]).then((rows) => rows[0].ok);

describe("the background jobs' secret", () => {
  it("is made by the database: long, random, different in every database", async () => {
    const value = await secret();
    expect(value).toMatch(/^[0-9a-f]{64}$/);
    const other = await createTestDb();
    try {
      const [row] = await other.admin<{ value: string }>("select value from app.config where key = 'job_secret'");
      expect(row.value).not.toBe(value);
    } finally {
      await other.close();
    }
  });

  it("tells the server whether a caller's secret is the right one", async () => {
    const value = await secret();
    expect(await db.asServer((q) => isSecret(q, value))).toBe(true);
    expect(await db.asServer((q) => isSecret(q, value.slice(0, -1)))).toBe(false);
    expect(await db.asServer((q) => isSecret(q, `${value}0`))).toBe(false);
    expect(await db.asServer((q) => isSecret(q, ""))).toBe(false);
    expect(await db.asServer((q) => isSecret(q, null))).toBe(false);
  });

  it("answers no when the secret is missing or too short to be one", async () => {
    const value = await secret();
    try {
      await db.admin("update app.config set value = 'short' where key = 'job_secret'");
      expect(await db.asServer((q) => isSecret(q, "short"))).toBe(false);
      await db.admin("delete from app.config where key = 'job_secret'");
      expect(await db.asServer((q) => isSecret(q, ""))).toBe(false);
    } finally {
      await db.admin(
        "insert into app.config (key, value) values ('job_secret', $1) on conflict (key) do update set value = excluded.value",
        [value],
      );
    }
  });

  it("is out of readers' reach: they can't ask, read it, or call a job themselves", async () => {
    const value = await secret();
    for (const who of [reader, null]) {
      await expect(db.as(who, (q) => q("select public.is_job_secret($1)", [value]))).rejects.toThrow();
      await expect(db.as(who, (q) => q("select value from app.config"))).rejects.toThrow();
      await expect(db.as(who, (q) => q("select app.call_site_job('deliver_url', '{}'::jsonb)"))).rejects.toThrow();
    }
  });

  it("has nowhere to call in a copy made on a computer, and a database in use keeps its addresses", async () => {
    const seed = readFileSync("supabase/seed.sql", "utf8");
    const addresses = async (of: TestDb) => (await of.admin("select key from app.config where value like 'http%'")).length;
    const copy = await createTestDb();
    try {
      const before = await addresses(copy);
      expect(before).toBeGreaterThan(5);
      await copy.createUser("already-here@example.com");
      await copy.admin(seed);
      expect(await addresses(copy)).toBe(before);
      await copy.admin("delete from auth.users");
      await copy.admin(seed);
      expect(await addresses(copy)).toBe(0);
      expect(await copy.admin("select 1 from app.config where key = 'job_secret'")).toHaveLength(1);
    } finally {
      await copy.close();
    }
  });

  it("does nothing, quietly, where the database can't make web requests", async () => {
    // Plain Postgres has no pg_net: writing a notification must still work.
    await db.admin("select app.call_site_job('deliver_url', '{}'::jsonb)");
    await db.admin("select app.call_site_job('no_such_job', '{}'::jsonb)");
  });

  it("sends the secret with every wake-up when the database can make web requests", async () => {
    // A stand-in for pg_net's net.http_post that writes down what it was asked to send.
    await db.admin(`
      create schema net;
      create table net.sent (url text, body jsonb, headers jsonb, timeout_milliseconds int);
      create function net.http_post(
        url text,
        body jsonb default '{}',
        params jsonb default '{}',
        headers jsonb default '{"Content-Type": "application/json"}',
        timeout_milliseconds integer default 5000
      ) returns bigint language sql as $$
        insert into net.sent values (url, body, headers, timeout_milliseconds) returning 1::bigint;
      $$;
    `);
    const value = await secret();

    // The wake-up after a notification is written.
    await db.admin("insert into public.notifications (user_id, kind) values ($1, 'friend_request')", [reader]);
    // The daily sweep and the hourly genre catch-up, as pg_cron runs them.
    await db.admin(`select app.call_site_job('deliver_url', '{"source":"db","sweep":true}'::jsonb, 60000)`);
    await db.admin(`select app.call_site_job('genre_catch_up_url', '{"source":"db"}'::jsonb, 60000)`);

    const sent = await db.admin<{ url: string; body: { sweep?: boolean }; headers: Record<string, string>; timeout_milliseconds: number }>(
      "select * from net.sent",
    );
    expect(sent.map((s) => s.url)).toEqual([
      "https://bookworms.live/api/v1/notifications/deliver",
      "https://bookworms.live/api/v1/notifications/deliver",
      "https://bookworms.live/api/v1/books/genres/catch-up",
    ]);
    for (const s of sent) expect(s.headers).toEqual({ "Content-Type": "application/json", Authorization: `Bearer ${value}` });
    expect(sent.map((s) => s.body.sweep ?? false)).toEqual([false, true, false]);
    expect(sent.map((s) => s.timeout_milliseconds)).toEqual([10000, 60000, 60000]);
  });
});

import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { createTestDb, type TestDb } from "./harness";

let db: TestDb;
let reader: string;

beforeAll(async () => {
  db = await createTestDb();
  reader = await db.createUser("store-updates-reader@example.com");
});

afterAll(async () => {
  await db?.close();
});

type Settings = {
  webhook: string | null;
  ascKeyId: string | null;
  ascIssuerId: string | null;
  ascPrivateKey: string | null;
  events: string | null;
  state: Record<string, unknown>;
};
const settings = () => db.asServer((q) => q<{ s: Settings }>("select public.store_updates_settings() as s").then((r) => r[0].s));
const saveSecrets = (args: (string | null)[]) =>
  db.asServer((q) => q<{ set: string[] }>("select public.save_store_updates_secrets($1, $2, $3, $4) as set", args).then((r) => r[0].set));

const WEBHOOK = "https://discord.com/api/webhooks/123/abc-DEF_1";

describe("App Store updates to Discord", () => {
  it("starts with build 13 as the last one announced, so build 14 is posted once", async () => {
    const s = await settings();
    expect(s.state).toEqual({ release: "1.0.0", testflight: 13 });
    expect(s.webhook).toBeNull();
    expect(s.ascPrivateKey).toBeNull();
  });

  it("saves the keys the website is handed, leaves out ones not sent, and names only what is set", async () => {
    expect(await saveSecrets([WEBHOOK, null, null, null])).toEqual(["store_updates_discord_webhook"]);
    expect(await saveSecrets([null, "ABCDEFGH12", "deade9e5-fd9f-49d3-9df2-35494fd4b14b", "-----BEGIN PRIVATE KEY-----\nx\n-----END PRIVATE KEY-----"])).toEqual([
      "store_updates_asc_issuer_id",
      "store_updates_asc_key_id",
      "store_updates_asc_private_key",
      "store_updates_discord_webhook",
    ]);
    // Blank values don't wipe what's there.
    await saveSecrets(["  ", "", null, null]);
    const s = await settings();
    expect(s.webhook).toBe(WEBHOOK);
    expect(s.ascKeyId).toBe("ABCDEFGH12");
    expect(s.ascPrivateKey).toContain("BEGIN PRIVATE KEY");
  });

  it("remembers what was announced, and only as a JSON object", async () => {
    await db.asServer((q) => q("select public.save_store_updates_state($1::jsonb)", [JSON.stringify({ release: "1.0.0", testflight: 14 })]));
    expect((await settings()).state).toEqual({ release: "1.0.0", testflight: 14 });
    await expect(db.asServer((q) => q("select public.save_store_updates_state('[1]'::jsonb)"))).rejects.toThrow(/JSON object/);
    await expect(db.asServer((q) => q("select public.save_store_updates_state(null)"))).rejects.toThrow(/JSON object/);
  });

  it("is out of readers' reach: they can't read the webhook or key, save any, or change the state", async () => {
    for (const who of [reader, null]) {
      await expect(db.as(who, (q) => q("select public.store_updates_settings()"))).rejects.toThrow();
      await expect(db.as(who, (q) => q("select public.save_store_updates_secrets($1, null, null, null)", [WEBHOOK]))).rejects.toThrow();
      await expect(db.as(who, (q) => q(`select public.save_store_updates_state('{"testflight":0}'::jsonb)`))).rejects.toThrow();
    }
  });

  it("is woken with the jobs' secret where the database can make web requests", async () => {
    await db.admin(`
      create schema if not exists net;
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
    // As pg_cron runs it.
    await db.admin(`select app.call_site_job('store_updates_url', '{"source":"db"}'::jsonb, 30000)`);
    const [secret] = await db.admin<{ value: string }>("select value from app.config where key = 'job_secret'");
    const sent = await db.admin<{ url: string; headers: Record<string, string>; timeout_milliseconds: number }>("select * from net.sent");
    expect(sent).toHaveLength(1);
    expect(sent[0].url).toBe("https://bookworms.live/api/v1/store-updates");
    expect(sent[0].headers.Authorization).toBe(`Bearer ${secret.value}`);
    expect(sent[0].timeout_milliseconds).toBe(30000);
  });
});

describe("TestFlight feedback copy", () => {
  it("gets the App Store Connect key the Discord posts use, server only", async () => {
    await saveSecrets([null, "KEYFORFB12", "deade9e5-fd9f-49d3-9df2-35494fd4b14b", "-----BEGIN PRIVATE KEY-----\ny\n-----END PRIVATE KEY-----"]);
    const key = await db.asServer((q) => q<{ k: Record<string, string> }>("select public.app_store_connect_key() as k").then((r) => r[0].k));
    expect(key.keyId).toBe("KEYFORFB12");
    expect(key.privateKey).toContain("BEGIN PRIVATE KEY");
    for (const who of [reader, null]) {
      await expect(db.as(who, (q) => q("select public.app_store_connect_key()"))).rejects.toThrow();
    }
  });

  it("is woken daily with the jobs' secret", async () => {
    await db.admin("delete from net.sent");
    await db.admin(`select app.call_site_job('testflight_feedback_url', '{"source":"db"}'::jsonb, 60000)`);
    const sent = await db.admin<{ url: string; headers: Record<string, string> }>("select * from net.sent");
    expect(sent.map((s) => s.url)).toEqual(["https://bookworms.live/api/v1/testflight-feedback"]);
    expect(sent[0].headers.Authorization).toMatch(/^Bearer [0-9a-f]{64}$/);
  });
});

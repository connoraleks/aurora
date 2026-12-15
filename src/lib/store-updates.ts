import "server-only";

import { createSign } from "node:crypto";
import { APP_STORE_ID, parseEvents, plan, testMessage } from "@/domain/app-store-updates.mjs";
import { createAdminClient } from "@/lib/supabase/admin";

/**
 * Tells the club's Discord channel when Book Worms changes on the App Store: a new version is
 * live, or a new TestFlight build is ready for outside testers. Woken every 10 minutes by the
 * database (pg_cron → /api/v1/store-updates). See docs/app-store-updates.md.
 *
 * Settings and memory live in the database (app.config, server only), read and written through
 * public.store_updates_settings() / public.save_store_updates_state() with the server key:
 *   store_updates_discord_webhook   the channel's webhook (anyone holding it can post there)
 *   store_updates_asc_key_id, _asc_issuer_id, _asc_private_key   App Store Connect API key
 *   store_updates_events            what to post, e.g. "release,testflight"
 *   store_updates_state             what was already announced (see the domain module)
 * The secrets arrive once from GitHub's repository secrets (src/lib/github-oidc.ts).
 */

const ASC = "https://api.appstoreconnect.apple.com";

export type StoreUpdatesMode = "check" | "dry-run" | "test";

export interface StoreUpdatesReport {
  configured: boolean;
  mode: StoreUpdatesMode;
  live?: string;
  posted: string[];
  wouldPost: string[];
  problems: string[];
}

interface Settings {
  webhook: string | null;
  ascKeyId: string | null;
  ascIssuerId: string | null;
  ascPrivateKey: string | null;
  events: string | null;
  state: Record<string, unknown>;
}

type Snapshot = Parameters<typeof plan>[1];

// ---------------------------------------------------------------------------
// Discord
// ---------------------------------------------------------------------------

async function post(webhook: string, payload: unknown) {
  for (let attempt = 1; attempt <= 3; attempt += 1) {
    const res = await fetch(`${webhook}?wait=true`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
      signal: AbortSignal.timeout(10_000),
    });
    if (res.ok) return;
    if (res.status !== 429 && res.status < 500) throw new Error(`Discord said HTTP ${res.status}`);
    if (attempt === 3) throw new Error(`Discord said HTTP ${res.status} three times`);
    const wait = Number(((await res.json().catch(() => ({}))) as { retry_after?: number }).retry_after) || 2;
    await new Promise((done) => setTimeout(done, Math.min(wait, 10) * 1000));
  }
}

// ---------------------------------------------------------------------------
// What's live: Apple's public lookup (no key needed, and it's what readers actually see)
// ---------------------------------------------------------------------------

async function liveRelease(): Promise<NonNullable<Snapshot["release"]>> {
  // The extra parameter sidesteps Apple's cache, which can lag a release by hours.
  const res = await fetch(`https://itunes.apple.com/lookup?id=${APP_STORE_ID}&country=us&t=${Date.now()}`, {
    cache: "no-store",
    signal: AbortSignal.timeout(10_000),
  });
  if (!res.ok) throw new Error(`App Store lookup: HTTP ${res.status}`);
  const app = ((await res.json()) as { results?: Record<string, string>[] }).results?.[0];
  if (!app?.version) throw new Error("App Store lookup: the app isn't listed");
  return { version: app.version, notes: app.releaseNotes ?? "", url: app.trackViewUrl, icon: app.artworkUrl512 ?? app.artworkUrl100 };
}

// ---------------------------------------------------------------------------
// TestFlight: App Store Connect (asks only for the fields it uses)
// ---------------------------------------------------------------------------

const b64url = (input: string | Buffer) =>
  Buffer.from(input).toString("base64").replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");

/** App Store Connect wants a short-lived ES256 JWT signed with the API key. */
function ascToken(keyId: string, issuerId: string, privateKey: string) {
  const header = b64url(JSON.stringify({ alg: "ES256", kid: keyId, typ: "JWT" }));
  const now = Math.floor(Date.now() / 1000);
  const payload = b64url(JSON.stringify({ iss: issuerId, iat: now, exp: now + 10 * 60, aud: "appstoreconnect-v1" }));
  const signer = createSign("SHA256");
  signer.update(`${header}.${payload}`);
  return `${header}.${payload}.${b64url(signer.sign({ key: privateKey, dsaEncoding: "ieee-p1363" }))}`;
}

interface AscItem {
  id: string;
  type: string;
  attributes?: Record<string, unknown>;
  relationships?: Record<string, { data?: { id?: string } }>;
}

async function testflightBuilds(settings: Settings, after: unknown): Promise<NonNullable<Snapshot["builds"]>> {
  const token = ascToken(settings.ascKeyId!, settings.ascIssuerId!, settings.ascPrivateKey!);
  const asc = async (path: string) => {
    const res = await fetch(`${ASC}${path}`, {
      headers: { Authorization: `Bearer ${token}` },
      cache: "no-store",
      signal: AbortSignal.timeout(15_000),
    });
    if (!res.ok) throw new Error(`App Store Connect ${path.split("?")[0]}: HTTP ${res.status}`);
    return (await res.json()) as { data?: AscItem[]; included?: AscItem[] };
  };

  const json = await asc(
    `/v1/builds?filter[app]=${APP_STORE_ID}&sort=-uploadedDate&limit=20` +
      "&fields[builds]=version,expired,preReleaseVersion,buildBetaDetail" +
      "&include=preReleaseVersion,buildBetaDetail" +
      "&fields[preReleaseVersions]=version&fields[buildBetaDetails]=externalBuildState",
  );
  const included = new Map((json.included ?? []).map((item) => [`${item.type}:${item.id}`, item.attributes ?? {}]));
  const related = (b: AscItem, name: string, type: string) =>
    included.get(`${type}:${b.relationships?.[name]?.data?.id}`) ?? {};
  const builds = (json.data ?? [])
    .filter((b) => !b.attributes?.expired)
    .map((b) => ({
      id: b.id,
      build: Number.parseInt(String(b.attributes?.version ?? ""), 10),
      version: String(related(b, "preReleaseVersion", "preReleaseVersions").version ?? ""),
      state: String(related(b, "buildBetaDetail", "buildBetaDetails").externalBuildState ?? ""),
      notes: "",
    }));

  // Fetch "What to Test" only for a build we might announce.
  const newest = builds.filter((b) => b.state === "IN_BETA_TESTING").sort((a, b) => b.build - a.build)[0];
  if (newest && Number.isInteger(after) && newest.build > (after as number)) {
    const notes = await asc(`/v1/builds/${newest.id}/betaBuildLocalizations?fields[betaBuildLocalizations]=locale,whatsNew`);
    const all = notes.data ?? [];
    newest.notes = String((all.find((n) => n.attributes?.locale === "en-US") ?? all[0])?.attributes?.whatsNew ?? "");
  }
  return builds;
}

// ---------------------------------------------------------------------------
// The job
// ---------------------------------------------------------------------------

export async function runStoreUpdates(mode: StoreUpdatesMode): Promise<StoreUpdatesReport> {
  const report: StoreUpdatesReport = { configured: false, mode, posted: [], wouldPost: [], problems: [] };
  const admin = createAdminClient();
  if (!admin) return report;

  const { data, error } = await admin.rpc("store_updates_settings");
  if (error) {
    report.problems.push(`settings: ${error.message}`);
    return report;
  }
  const settings = data as Settings;
  if (!settings.webhook) return report;
  report.configured = true;

  if (mode === "test") {
    try {
      await post(settings.webhook, testMessage());
      report.posted.push("test");
    } catch (e) {
      report.problems.push((e as Error).message);
    }
    return report;
  }

  const events = parseEvents(settings.events ?? "release,testflight");
  const hasAscKey = Boolean(settings.ascKeyId && settings.ascIssuerId && settings.ascPrivateKey);
  const before = settings.state ?? {};
  const snapshot: Snapshot = {};

  // One source failing (Apple having a moment) shouldn't hold up the other.
  await Promise.all([
    events.includes("release") &&
      liveRelease().then(
        (r) => void (snapshot.release = r),
        (e: Error) => void report.problems.push(e.message),
      ),
    events.includes("testflight") &&
      hasAscKey &&
      testflightBuilds(settings, before.testflight).then(
        (b) => void (snapshot.builds = b),
        (e: Error) => void report.problems.push(e.message),
      ),
  ]);
  report.live = snapshot.release?.version;

  const { state: planned, posts } = plan(before, snapshot, events);
  let after = planned;
  for (const item of posts) {
    if (mode === "dry-run") {
      report.wouldPost.push(item.summary);
      continue;
    }
    try {
      await post(settings.webhook, item.message);
      after = item.remember(after);
      report.posted.push(item.summary);
    } catch (e) {
      // Not remembered, so the next run tries this one again.
      report.problems.push(`${item.summary}: ${(e as Error).message}`);
    }
  }

  if (mode === "check" && JSON.stringify(after) !== JSON.stringify(before)) {
    const saved = await admin.rpc("save_store_updates_state", { p_state: after });
    if (saved.error) report.problems.push(`state: ${saved.error.message}`);
  }
  return report;
}

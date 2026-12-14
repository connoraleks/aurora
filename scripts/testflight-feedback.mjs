#!/usr/bin/env node
/**
 * Copies TestFlight feedback (screenshots with a comment, and crash reports with a comment)
 * from App Store Connect into public.feedback (source 'testflight'), so it shows in the
 * operator inbox at bookworms.live/reports with everything else readers tell us.
 *
 * Runs from .github/workflows/testflight-feedback.yml. Needs:
 *   ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY  App Store Connect API key (Developer role is enough)
 *   SUPABASE_URL, SUPABASE_SECRET_KEY           service role, to write the private table
 * The repository is public, so this prints counts only: never a tester's words or email.
 */
import { createSign } from "node:crypto";

const APP_ID = "6845326440";
const ASC = "https://api.appstoreconnect.apple.com";
const { ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY, SUPABASE_URL, SUPABASE_SECRET_KEY } = process.env;

if (!ASC_KEY_ID || !ASC_ISSUER_ID || !ASC_PRIVATE_KEY || !SUPABASE_URL || !SUPABASE_SECRET_KEY) {
  console.log("TestFlight feedback copy skipped: secrets not set (see docs/ux-process.md).");
  process.exit(0);
}

function b64url(input) {
  return Buffer.from(input).toString("base64").replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
}

/** App Store Connect wants a short-lived ES256 JWT signed with the API key. */
function ascToken() {
  const header = b64url(JSON.stringify({ alg: "ES256", kid: ASC_KEY_ID, typ: "JWT" }));
  const now = Math.floor(Date.now() / 1000);
  const payload = b64url(JSON.stringify({ iss: ASC_ISSUER_ID, iat: now, exp: now + 15 * 60, aud: "appstoreconnect-v1" }));
  const signer = createSign("SHA256");
  signer.update(`${header}.${payload}`);
  const key = ASC_PRIVATE_KEY.includes("BEGIN") ? ASC_PRIVATE_KEY : Buffer.from(ASC_PRIVATE_KEY, "base64").toString("utf8");
  const signature = signer.sign({ key, dsaEncoding: "ieee-p1363" });
  return `${header}.${payload}.${b64url(signature)}`;
}

async function listAll(path) {
  const token = ascToken();
  const out = [];
  let url = `${ASC}${path}`;
  while (url) {
    const res = await fetch(url, { headers: { Authorization: `Bearer ${token}` } });
    if (!res.ok) throw new Error(`App Store Connect ${path}: HTTP ${res.status}`);
    const json = await res.json();
    out.push(...(json.data ?? []));
    url = json.links?.next ?? null;
  }
  return out;
}

const pick = (a, ...keys) => keys.map((k) => a?.[k]).find((v) => typeof v === "string" && v.trim()) ?? null;

function toRow(item, kind) {
  const a = item.attributes ?? {};
  const comment = pick(a, "comment") ?? (kind === "crash" ? "(crash report, no comment)" : "(screenshot, no comment)");
  const shots = Array.isArray(a.screenshots) ? a.screenshots.map((s) => s?.url).filter(Boolean) : [];
  const body = [kind === "crash" ? `Crash: ${comment}` : comment, ...shots.map((u, i) => `Screenshot ${i + 1}: ${u}`)]
    .join("\n")
    .slice(0, 2000);
  const device = [pick(a, "deviceModel"), pick(a, "osVersion") && `iOS ${pick(a, "osVersion")}`].filter(Boolean).join(", ") || null;
  return {
    body,
    platform: "ios",
    source: "testflight",
    external_id: `${kind}:${item.id}`,
    screen: "TestFlight",
    app_version: pick(a, "appVersion", "buildVersion", "bundleVersion")?.slice(0, 40) ?? null,
    device: device?.slice(0, 120) ?? null,
    created_at: pick(a, "createdDate", "timestamp") ?? new Date().toISOString(),
  };
}

const [shots, crashes] = await Promise.all([
  listAll(`/v1/apps/${APP_ID}/betaFeedbackScreenshotSubmissions?limit=200`),
  listAll(`/v1/apps/${APP_ID}/betaFeedbackCrashSubmissions?limit=200`),
]);
const rows = [...shots.map((s) => toRow(s, "screenshot")), ...crashes.map((c) => toRow(c, "crash"))];

if (rows.length === 0) {
  console.log("No TestFlight feedback yet.");
  process.exit(0);
}

// Upsert on external_id, ignoring ones already copied (so handled notes stay handled).
const res = await fetch(`${SUPABASE_URL}/rest/v1/feedback?on_conflict=external_id`, {
  method: "POST",
  headers: {
    apikey: SUPABASE_SECRET_KEY,
    Authorization: `Bearer ${SUPABASE_SECRET_KEY}`,
    "Content-Type": "application/json",
    Prefer: "resolution=ignore-duplicates,return=representation",
  },
  body: JSON.stringify(rows),
});
if (!res.ok) throw new Error(`Supabase insert: HTTP ${res.status}`);
const added = (await res.json()).length;
console.log(`TestFlight feedback: ${shots.length} screenshot notes, ${crashes.length} crash reports, ${added} new.`);

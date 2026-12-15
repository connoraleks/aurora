#!/usr/bin/env node
/**
 * Tells the club's Discord channel when Book Worms changes on the App Store:
 *   release     a new version is live (with its What's New text)
 *   testflight  a new beta build is ready for outside testers (with its What to Test notes)
 *   review      App Review status changes (off unless asked for)
 *
 * Runs every 20 minutes from .github/workflows/app-store-updates.yml. See docs/app-store-updates.md.
 *
 *   node scripts/app-store-updates.mjs [check|dry-run|test] [--state <file>]
 *     check    post what's new and remember it (the default)
 *     dry-run  print what would be posted; post nothing, remember nothing
 *     test     post one line that says it's a test; remember nothing
 *
 * Environment
 *   DISCORD_WEBHOOK_URL                         the channel's webhook (a secret: it lets anyone post)
 *   APP_STORE_UPDATE_EVENTS                     e.g. "release,testflight" (default "release")
 *   ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY  App Store Connect API key, only for testflight/review
 *
 * The repository is public, so this prints version numbers and counts only: never the webhook
 * address, never release notes.
 */
import { createSign } from "node:crypto";
import { appendFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import { APP_STORE_ID, parseEvents, plan, testMessage } from "./lib/app-store-updates.mjs";

const ASC = "https://api.appstoreconnect.apple.com";
const { DISCORD_WEBHOOK_URL, ASC_KEY_ID, ASC_ISSUER_ID, ASC_PRIVATE_KEY, GITHUB_OUTPUT } = process.env;

const args = process.argv.slice(2);
const mode = ["check", "dry-run", "test"].includes(args[0]) ? args[0] : "check";
const stateFile = args.includes("--state") ? args[args.indexOf("--state") + 1] : ".app-store-updates/state.json";
const events = parseEvents(process.env.APP_STORE_UPDATE_EVENTS);
const hasAscKey = Boolean(ASC_KEY_ID && ASC_ISSUER_ID && ASC_PRIVATE_KEY);

// ---------------------------------------------------------------------------
// Discord
// ---------------------------------------------------------------------------

async function post(payload) {
  for (let attempt = 1; attempt <= 3; attempt += 1) {
    const res = await fetch(`${DISCORD_WEBHOOK_URL}?wait=true`, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(payload),
    });
    if (res.ok) return;
    if (res.status !== 429 && res.status < 500) throw new Error(`Discord said HTTP ${res.status}`);
    if (attempt === 3) throw new Error(`Discord said HTTP ${res.status} three times`);
    const wait = Number((await res.json().catch(() => ({}))).retry_after) || 2;
    await new Promise((done) => setTimeout(done, Math.min(wait, 30) * 1000));
  }
}

// ---------------------------------------------------------------------------
// What's live: Apple's public lookup (no key needed, and it's what readers actually see)
// ---------------------------------------------------------------------------

async function liveRelease() {
  // The extra parameter sidesteps Apple's cache, which can lag a release by hours.
  const res = await fetch(`https://itunes.apple.com/lookup?id=${APP_STORE_ID}&country=us&t=${Date.now()}`);
  if (!res.ok) throw new Error(`App Store lookup: HTTP ${res.status}`);
  const app = (await res.json()).results?.[0];
  if (!app?.version) throw new Error("App Store lookup: the app isn't listed");
  return { version: app.version, notes: app.releaseNotes ?? "", url: app.trackViewUrl, icon: app.artworkUrl512 ?? app.artworkUrl100 };
}

// ---------------------------------------------------------------------------
// TestFlight and App Review: App Store Connect (asks only for the fields it uses)
// ---------------------------------------------------------------------------

function b64url(input) {
  return Buffer.from(input).toString("base64").replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");
}

/** App Store Connect wants a short-lived ES256 JWT signed with the API key. */
function ascToken() {
  const header = b64url(JSON.stringify({ alg: "ES256", kid: ASC_KEY_ID, typ: "JWT" }));
  const now = Math.floor(Date.now() / 1000);
  const payload = b64url(JSON.stringify({ iss: ASC_ISSUER_ID, iat: now, exp: now + 10 * 60, aud: "appstoreconnect-v1" }));
  const signer = createSign("SHA256");
  signer.update(`${header}.${payload}`);
  const key = ASC_PRIVATE_KEY.includes("BEGIN") ? ASC_PRIVATE_KEY : Buffer.from(ASC_PRIVATE_KEY, "base64").toString("utf8");
  return `${header}.${payload}.${b64url(signer.sign({ key, dsaEncoding: "ieee-p1363" }))}`;
}

async function asc(path) {
  const res = await fetch(`${ASC}${path}`, { headers: { Authorization: `Bearer ${ascToken()}` } });
  if (!res.ok) throw new Error(`App Store Connect ${path.split("?")[0]}: HTTP ${res.status}`);
  return res.json();
}

/** The newest builds with whether outside testers can install them. Notes only for `after`+. */
async function testflightBuilds(after) {
  const json = await asc(
    `/v1/builds?filter[app]=${APP_STORE_ID}&sort=-uploadedDate&limit=20` +
      "&fields[builds]=version,expired,preReleaseVersion,buildBetaDetail" +
      "&include=preReleaseVersion,buildBetaDetail" +
      "&fields[preReleaseVersions]=version&fields[buildBetaDetails]=externalBuildState",
  );
  const included = new Map((json.included ?? []).map((item) => [`${item.type}:${item.id}`, item.attributes ?? {}]));
  const related = (build, name, type) => included.get(`${type}:${build.relationships?.[name]?.data?.id}`) ?? {};
  const builds = (json.data ?? [])
    .filter((b) => !b.attributes?.expired)
    .map((b) => ({
      id: b.id,
      build: Number.parseInt(b.attributes?.version, 10),
      version: related(b, "preReleaseVersion", "preReleaseVersions").version ?? "",
      state: related(b, "buildBetaDetail", "buildBetaDetails").externalBuildState ?? "",
      notes: "",
    }));
  // Fetch "What to Test" only for a build we might announce.
  const newest = builds.filter((b) => b.state === "IN_BETA_TESTING").sort((a, b) => b.build - a.build)[0];
  if (newest && Number.isInteger(after) && newest.build > after) {
    const notes = await asc(`/v1/builds/${newest.id}/betaBuildLocalizations?fields[betaBuildLocalizations]=locale,whatsNew`);
    const all = notes.data ?? [];
    newest.notes = (all.find((n) => n.attributes?.locale === "en-US") ?? all[0])?.attributes?.whatsNew ?? "";
  }
  return builds;
}

async function reviewStatuses() {
  const json = await asc(
    `/v1/apps/${APP_STORE_ID}/appStoreVersions?filter[platform]=IOS&limit=10` +
      "&fields[appStoreVersions]=versionString,appVersionState,appStoreState",
  );
  return (json.data ?? []).map((v) => ({
    version: v.attributes?.versionString,
    status: v.attributes?.appVersionState ?? v.attributes?.appStoreState,
  }));
}

// ---------------------------------------------------------------------------
// Main
// ---------------------------------------------------------------------------

function setOutput(name, value) {
  if (GITHUB_OUTPUT) appendFileSync(GITHUB_OUTPUT, `${name}=${value}\n`);
}

if (mode !== "dry-run" && !DISCORD_WEBHOOK_URL) {
  console.log("App Store updates skipped: DISCORD_WEBHOOK_URL isn't set (see docs/app-store-updates.md).");
  process.exit(0);
}

if (mode === "test") {
  await post(testMessage());
  console.log("Test post sent.");
  process.exit(0);
}

const before = existsSync(stateFile) ? JSON.parse(readFileSync(stateFile, "utf8")) : {};
const problems = [];
const snapshot = {};

/** One source failing (Apple having a moment) shouldn't hold up the others. */
async function read(part, wanted, load) {
  if (!wanted) return;
  try {
    snapshot[part] = await load();
  } catch (error) {
    problems.push(error.message);
  }
}

const needsKey = events.filter((kind) => kind !== "release");
if (needsKey.length > 0 && !hasAscKey) {
  console.log(`No App Store Connect key set, so skipping: ${needsKey.join(", ")}.`);
}
await Promise.all([
  read("release", events.includes("release"), liveRelease),
  read("builds", events.includes("testflight") && hasAscKey, () => testflightBuilds(before.testflight)),
  read("reviews", events.includes("review") && hasAscKey, reviewStatuses),
]);

const { state: planned, posts } = plan(before, snapshot, events);
let after = planned;
let sent = 0;
for (const item of posts) {
  if (mode === "dry-run") {
    console.log(`Would post: ${item.summary}`);
    continue;
  }
  try {
    await post(item.message);
    after = item.remember(after);
    sent += 1;
    console.log(`Posted: ${item.summary}`);
  } catch (error) {
    // Not remembered, so the next run tries this one again.
    problems.push(`${item.summary}: ${error.message}`);
  }
}

const changed = mode === "check" && JSON.stringify(after) !== JSON.stringify(before);
if (changed) {
  mkdirSync(dirname(stateFile), { recursive: true });
  writeFileSync(stateFile, `${JSON.stringify(after, null, 2)}\n`);
}
setOutput("changed", String(changed));

console.log(
  `App Store updates (${events.join(", ")}): live ${snapshot.release?.version ?? "?"}, ` +
    `${posts.length} new, ${sent} posted${changed ? ", remembered" : ""}.`,
);
if (problems.length > 0) {
  for (const problem of problems) console.error(`Problem: ${problem}`);
  process.exit(1);
}

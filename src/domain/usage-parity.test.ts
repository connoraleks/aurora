import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  ACCOUNT_AGES,
  BOOK_KINDS,
  BOOK_STATUSES,
  BOOK_VIA,
  CLUB_VIA,
  DISCUSSION_KINDS,
  LAYOUTS,
  PROGRESS_FORMATS,
  PROGRESS_MODES,
  PROGRESS_VIA,
  READER_KINDS,
  SCREENS,
  SEARCH_KINDS,
  STORE_NAMES,
  USAGE_EVENTS,
  USAGE_EXCLUDED_USERS,
  USAGE_PROPERTIES,
  USAGE_SCREENS_SEEN,
  USAGE_STATS_OPT_OUT,
  USAGE_STATS_SALT,
  USAGE_THEMES,
  TELEMETRYDECK_APP_ID,
  TELEMETRYDECK_URL,
} from "./usage-stats";

/**
 * The website and the iPhone app must send the same signal names, screen names and detail
 * values, or one chart splits in two. This reads the app's Swift source and compares it with
 * src/domain/usage-stats.ts. When it fails, change both sides to match (the website's lists
 * are the source: add a name there first).
 */
const IOS = join(process.cwd(), "ios", "Aurora");
const swift = readFileSync(join(IOS, "Services", "UsageStats.swift"), "utf8");

function swiftFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? swiftFiles(path) : name.endsWith(".swift") ? [path] : [];
  });
}

/** The raw values of `enum <name>: String, CaseIterable { case a; case b = "b c" }`. */
function swiftEnum(name: string): string[] {
  const body = new RegExp(`enum ${name}: String, CaseIterable \\{([^}]*)\\}`).exec(swift)?.[1];
  if (body == null) throw new Error(`enum ${name} not found in UsageStats.swift`);
  return [...body.matchAll(/^\s*case (\w+)(?: = "([^"]*)")?\s*$/gm)].map((m) => m[2] ?? m[1]);
}

/** The values of `static let <name>: [String] = ["a", "b"]`. */
function swiftList(name: string): string[] {
  const body = new RegExp(`static let ${name}: (?:\\[String\\]|Set<String>) = \\[([^\\]]*)\\]`).exec(swift)?.[1];
  if (body == null) throw new Error(`list ${name} not found in UsageStats.swift`);
  return [...body.matchAll(/"([^"]*)"/g)].map((m) => m[1]);
}

/** The value of `static let <name> = "…"` (or `URL(string: "…")!`). */
function swiftString(name: string): string {
  const value = new RegExp(`static let ${name}(?:: String)? = (?:URL\\(string: )?"([^"]*)"`).exec(swift)?.[1];
  if (value == null) throw new Error(`${name} not found in UsageStats.swift`);
  return value;
}

describe("usage stats: the iPhone app matches the website", () => {
  it("sends the same signals", () => {
    expect(swiftEnum("Event")).toEqual([...USAGE_EVENTS]);
  });

  it("knows the same screens", () => {
    expect(swiftList("screens")).toEqual([...SCREENS]);
  });

  it("names every screen it counts from that list", () => {
    const used = new Set<string>();
    for (const file of swiftFiles(IOS)) {
      for (const m of readFileSync(file, "utf8").matchAll(/\.usageScreen\("([^"]*)"\)/g)) used.add(m[1]);
    }
    expect(used.size).toBeGreaterThan(20);
    for (const name of used) expect(SCREENS, `"${name}" isn't in SCREENS (src/domain/usage-stats.ts)`).toContain(name);
    // usageScreen takes a plain name, never one built from a title or an id.
    for (const file of swiftFiles(IOS)) {
      const source = readFileSync(file, "utf8");
      const calls = [...source.matchAll(/\.usageScreen\(/g)].length;
      const literal = [...source.matchAll(/\.usageScreen\("[^"\\]*"\)/g)].length;
      if (!file.endsWith("UsageStats.swift")) expect(literal, file).toBe(calls);
    }
  });

  it("uses the same values for every detail", () => {
    const ios: Record<string, string[]> = {
      "Screen.name": swiftList("screens"),
      "Book.status": swiftList("bookStatuses"),
      "Book.via": swiftEnum("BookVia"),
      "Book.kind": swiftEnum("Kind"),
      "Progress.format": swiftList("progressFormats"),
      "Progress.mode": swiftEnum("ProgressMode"),
      "Progress.via": swiftEnum("ProgressVia"),
      "Progress.finished": ["true", "false"],
      "Reader.kind": swiftEnum("ReaderKind"),
      "Club.via": swiftEnum("ClubVia"),
      "Discussion.kind": swiftEnum("DiscussionKind"),
      "Store.name": swiftList("storeNames"),
      "Search.kind": swiftEnum("SearchKind"),
    };
    const web: Record<string, readonly string[]> = {};
    for (const event of USAGE_EVENTS) Object.assign(web, USAGE_PROPERTIES[event]);
    expect(Object.keys(ios).sort()).toEqual(Object.keys(web).sort());
    for (const [property, values] of Object.entries(web)) expect(ios[property], property).toEqual([...values]);
    // The lists the table above was built from, so a rename there can't slip past.
    expect(web["Book.status"]).toBe(BOOK_STATUSES);
    expect(web["Book.via"]).toBe(BOOK_VIA);
    expect(web["Book.kind"]).toBe(BOOK_KINDS);
    expect(web["Progress.format"]).toBe(PROGRESS_FORMATS);
    expect(web["Progress.mode"]).toBe(PROGRESS_MODES);
    expect(web["Progress.via"]).toBe(PROGRESS_VIA);
    expect(web["Reader.kind"]).toBe(READER_KINDS);
    expect(web["Club.via"]).toBe(CLUB_VIA);
    expect(web["Discussion.kind"]).toBe(DISCUSSION_KINDS);
    expect(web["Store.name"]).toBe(STORE_NAMES);
    expect(web["Search.kind"]).toBe(SEARCH_KINDS);
  });

  it("writes each detail under the website's name", () => {
    const known = new Set<string>();
    for (const event of USAGE_EVENTS) for (const property of Object.keys(USAGE_PROPERTIES[event])) known.add(property);
    const written = new Set([...swift.matchAll(/"((?:Screen|Book|Progress|Reader|Club|Discussion|Friend|Store|Search|Error|Feedback|Onboarding)\.[A-Za-z]+)": /g)].map((m) => m[1]));
    expect([...written].sort()).toEqual([...known].sort());
  });

  it("sends the same shared details, from the same lists", () => {
    for (const key of ["BookWorms.platform", "BookWorms.channel", "BookWorms.layout", "BookWorms.theme", "BookWorms.accountAge", "TelemetryDeck.AppInfo.version"]) {
      expect(swift, key).toContain(`"${key}"`);
    }
    // Every value the app can send is one the website's lists know.
    for (const layout of ["phone", "folded", "unfolded", "tablet"]) {
      expect(LAYOUTS).toContain(layout);
      expect(swift).toContain(`"${layout}"`);
    }
    for (const theme of USAGE_THEMES) expect(swift).toContain(`"${theme}"`);
    for (const age of ACCOUNT_AGES) expect(swift).toContain(`"${age}"`);
    expect(swift).toContain('"testflight" : "app store"');
  });

  it("shares the app id, endpoint, salt, storage names and the accounts that never send", () => {
    expect(swiftString("appID")).toBe(TELEMETRYDECK_APP_ID);
    expect(swiftString("endpoint")).toBe(TELEMETRYDECK_URL);
    expect(swiftString("salt")).toBe(USAGE_STATS_SALT);
    expect(swiftString("optOutKey")).toBe(USAGE_STATS_OPT_OUT);
    expect(swiftString("screensSeenKey")).toBe(USAGE_SCREENS_SEEN);
    expect(swiftList("excludedUsers")).toEqual([...USAGE_EXCLUDED_USERS]);
  });

  it("sends nothing but through the named helpers", () => {
    // A raw send from a screen could carry any text; the helpers only take fixed values.
    for (const file of swiftFiles(IOS)) {
      if (file.endsWith("UsageStats.swift")) continue;
      expect(readFileSync(file, "utf8"), file).not.toMatch(/UsageStats\.send\(/);
    }
    expect(swift).toMatch(/private static func send\(/);
  });
});

import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import {
  SCREENS,
  USAGE_EVENTS,
  USAGE_EXCLUDED_USERS,
  USAGE_OFF_ON_ACCOUNT,
  USAGE_OFF_ON_DEVICE,
  USAGE_PROPERTIES,
  accountAge,
  buildSignal,
  countScreenOnce,
  fromList,
  layoutForWidth,
  screenName,
  USAGE_STATS_OPT_OUT,
  usageCookieOff,
  usageOffIn,
} from "./usage-stats";

describe("usage stats", () => {
  it("knows the Android app, and where it was downloaded", () => {
    const { payload } = buildSignal({ appID: "APP", clientUser: "hash", type: "Feedback.sent", platform: "android", testMode: false });
    expect(payload).toEqual({ "BookWorms.platform": "android", "BookWorms.channel": "google play" });
  });

  it("names screens without ids, usernames or codes", () => {
    expect(screenName("/home")).toBe("Home");
    expect(screenName("/books/6f1c2a3e-1111-4a2b-9c3d-123456789abc")).toBe("Book");
    expect(screenName("/books/6f1c2a3e-1111-4a2b-9c3d-123456789abc/give/priya")).toBe("Give a book");
    expect(screenName("/clubs/6f1c2a3e-1111-4a2b-9c3d-123456789abc/books/6f1c2a3e-2222-4a2b-9c3d-123456789abc")).toBe(
      "Club discussion",
    );
    expect(screenName("/people/connor")).toBe("Profile");
    expect(screenName("/people/connor/trophies")).toBe("Trophies");
    expect(screenName("/friends/people")).toBe("People");
    expect(screenName("/profile/customize")).toBe("Customize page");
    expect(screenName("/make-it-yours")).toBe("Make it yours");
    expect(screenName("/goals")).toBe("Goals");
    expect(screenName("/join/ABCD-1234")).toBe("Join a club");
    expect(screenName("/shelf?q=dune&status=reading")).toBe("Library");
    expect(screenName("/acknowledgements")).toBe("Acknowledgements");
    expect(screenName("/something-new")).toBe("Other");
  });

  it("only ever names a screen from the list", () => {
    for (const path of ["/", "/home", "/shelf/import", "/shelf/discover", "/books", "/clubs/x/vote", "/friends/league", "/whats-new", "/reports", "/x/y/z"]) {
      expect(SCREENS).toContain(screenName(path));
    }
  });

  it("builds a signal with the shared details and nothing personal", () => {
    const s = buildSignal({
      appID: "APP",
      clientUser: "hash",
      type: "Progress.logged",
      platform: "web",
      appVersion: "1.2.3",
      context: { layout: "phone", theme: "paper", accountAge: "first week" },
      testMode: true,
      payload: { "Progress.format": "audiobook", "Progress.mode": "left", "Progress.via": "book page", "Progress.finished": "false" },
    });
    expect(s).toEqual({
      appID: "APP",
      clientUser: "hash",
      type: "Progress.logged",
      isTestMode: true,
      payload: {
        "BookWorms.platform": "web",
        "BookWorms.channel": "web",
        "TelemetryDeck.AppInfo.version": "1.2.3",
        "BookWorms.layout": "phone",
        "BookWorms.theme": "paper",
        "BookWorms.accountAge": "first week",
        "Progress.format": "audiobook",
        "Progress.mode": "left",
        "Progress.via": "book page",
        "Progress.finished": "false",
      },
    });
  });

  it("lists the details of every signal, and no signal without a list", () => {
    expect(Object.keys(USAGE_PROPERTIES).sort()).toEqual([...USAGE_EVENTS].sort());
    for (const event of USAGE_EVENTS) {
      for (const [property, values] of Object.entries(USAGE_PROPERTIES[event])) {
        // "Book.status" belongs to "Book.added"; a screen name is shared by two signals.
        expect(property === "Screen.name" || property.startsWith(event.split(".")[0] + ".")).toBe(true);
        expect((values as readonly string[]).length).toBeGreaterThan(0);
      }
    }
  });

  it("puts the account's age in a bucket, never the date", () => {
    const now = new Date("2026-12-15T12:00:00Z");
    expect(accountAge("2026-12-15T01:00:00Z", now)).toBe("first day");
    expect(accountAge("2026-12-10T12:00:00Z", now)).toBe("first week");
    expect(accountAge("2026-11-25T12:00:00Z", now)).toBe("first month");
    expect(accountAge("2025-01-01T00:00:00Z", now)).toBe("older");
    expect(accountAge(null, now)).toBe("older");
    expect(accountAge("not a date", now)).toBe("older");
  });

  it("reads the layout from the window's width", () => {
    expect(layoutForWidth(390)).toBe("phone");
    expect(layoutForWidth(800)).toBe("tablet");
    expect(layoutForWidth(1440)).toBe("desktop");
  });

  it("reads the off switch from its cookie, whichever way it was set", () => {
    expect(usageCookieOff(USAGE_OFF_ON_DEVICE)).toBe(true);
    expect(usageCookieOff(USAGE_OFF_ON_ACCOUNT)).toBe(true);
    expect(usageCookieOff(undefined)).toBe(false);
    expect(usageCookieOff("")).toBe(false);
    expect(usageCookieOff("on")).toBe(false);
    expect(usageOffIn(`theme=night; ${USAGE_STATS_OPT_OUT}=${USAGE_OFF_ON_ACCOUNT}; z=1`)).toBe(true);
    expect(usageOffIn(`${USAGE_STATS_OPT_OUT}=${USAGE_OFF_ON_DEVICE};z=1`)).toBe(true);
    expect(usageOffIn(`not-${USAGE_STATS_OPT_OUT}=${USAGE_OFF_ON_DEVICE}`)).toBe(false);
    expect(usageOffIn("")).toBe(false);
  });

  it("sends only the details it was given", () => {
    const base = { appID: "app", clientUser: "abc", type: "Feedback.sent", platform: "web", testMode: true } as const;
    // From the browser: all three.
    expect(buildSignal({ ...base, context: { layout: "phone", theme: "paper", accountAge: "first week" } }).payload).toMatchObject({
      "BookWorms.layout": "phone",
      "BookWorms.theme": "paper",
      "BookWorms.accountAge": "first week",
    });
    // From the server: the account's age alone, and nothing made up for the rest.
    const fromServer = buildSignal({ ...base, context: { accountAge: "older" } }).payload;
    expect(fromServer["BookWorms.accountAge"]).toBe("older");
    expect(fromServer).not.toHaveProperty("BookWorms.layout");
    expect(fromServer).not.toHaveProperty("BookWorms.theme");
    expect(fromList(["a", "b"] as const, "typed by someone", "b")).toBe("b");
  });

  it("saves nothing in the browser for stats except the off switch", () => {
    // The Privacy page says so, and EU cookie rules ask it of anything a site doesn't strictly need.
    for (const file of ["src/lib/usage-client.ts", "src/components/usage-stats.tsx", "src/components/usage-stats-mount.tsx"]) {
      const code = readFileSync(file, "utf8").replace(/\/\*[\s\S]*?\*\/|\/\/.*$/gm, "");
      expect(code, file).not.toMatch(/localStorage|sessionStorage|indexedDB/);
      for (const write of code.match(/document\.cookie\s*=[^;]*/g) ?? []) expect(write, file).toContain("USAGE_STATS_OPT_OUT");
    }
    const server = readFileSync("src/lib/usage-stats.ts", "utf8");
    expect(server).not.toMatch(/\.set\(|\.delete\(/);
  });

  it("counts a screen once a day per person", () => {
    const first = countScreenOnce(null, "Home", "2026-12-15", "abc");
    expect(first.send).toBe(true);
    const again = countScreenOnce(first.next, "Home", "2026-12-15", "abc");
    expect(again.send).toBe(false);
    const other = countScreenOnce(again.next, "Library", "2026-12-15", "abc");
    expect(other.send).toBe(true);
    expect(countScreenOnce(other.next, "Home", "2026-12-15", "abc").send).toBe(false);
    // A new day, or another account in this browser, starts again.
    expect(countScreenOnce(other.next, "Home", "2026-12-16", "abc").send).toBe(true);
    expect(countScreenOnce(other.next, "Home", "2026-12-15", "xyz").send).toBe(true);
    expect(countScreenOnce("not json", "Home", "2026-12-15", "abc").send).toBe(true);
  });

  it("lists accounts that never send by hash only", () => {
    for (const hash of USAGE_EXCLUDED_USERS) expect(hash).toMatch(/^[0-9a-f]{64}$/);
  });
});

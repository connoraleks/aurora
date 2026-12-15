import { describe, expect, it } from "vitest";
import {
  ACCOUNT_AGES,
  DEFAULT_USAGE_CONTEXT,
  LAYOUTS,
  SCREENS,
  USAGE_EVENTS,
  USAGE_EXCLUDED_USERS,
  USAGE_PROPERTIES,
  USAGE_THEMES,
  accountAge,
  buildSignal,
  countScreenOnce,
  decodeUsageContext,
  encodeUsageContext,
  fromList,
  layoutForWidth,
  screenName,
} from "./usage-stats";

describe("usage stats", () => {
  it("names screens without ids, usernames or codes", () => {
    expect(screenName("/home")).toBe("Home");
    expect(screenName("/books/6f1c2a3e-1111-4a2b-9c3d-123456789abc")).toBe("Book");
    expect(screenName("/clubs/6f1c2a3e-1111-4a2b-9c3d-123456789abc/books/6f1c2a3e-2222-4a2b-9c3d-123456789abc")).toBe(
      "Club discussion",
    );
    expect(screenName("/people/connor")).toBe("Profile");
    expect(screenName("/profile/customize")).toBe("Customize page");
    expect(screenName("/join/ABCD-1234")).toBe("Join a club");
    expect(screenName("/shelf?q=dune&status=reading")).toBe("Library");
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

  it("round-trips the context cookie", () => {
    for (const layout of LAYOUTS) {
      for (const theme of USAGE_THEMES) {
        for (const age of ACCOUNT_AGES) {
          const context = { layout, theme, accountAge: age };
          const cookie = encodeUsageContext(context);
          expect(cookie).toMatch(/^[a-z_.]+$/);
          expect(decodeUsageContext(cookie)).toEqual(context);
        }
      }
    }
  });

  it("never lets the context cookie carry text of its own", () => {
    expect(decodeUsageContext("connor@example.com.My Secret Club.<script>")).toEqual(DEFAULT_USAGE_CONTEXT);
    expect(decodeUsageContext(undefined)).toEqual(DEFAULT_USAGE_CONTEXT);
    expect(decodeUsageContext("phone.typed.first_day")).toEqual({ layout: "phone", theme: "night", accountAge: "first day" });
    expect(fromList(["a", "b"] as const, "typed by someone", "b")).toBe("b");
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

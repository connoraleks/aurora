import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { WHATS_NEW, WHATS_NEW_ICONS, WHATS_NEW_TARGETS, popupFirst, popupLead, popupOrder, releasesToShow, releasesFor, type WhatsNewRelease } from "./whats-new";

const item = { title: "T", how: "H", icon: "star" as const };
const releases: WhatsNewRelease[] = [
  { id: "2026-12-20", liveAt: "2026-12-20T12:00:00Z", items: [item] },
  { id: "2026-12-12", liveAt: "2026-12-12T12:00:00Z", items: [item] },
];
const now = new Date("2026-12-21T00:00:00Z");

const ids = (...args: Parameters<typeof releasesToShow>) => releasesToShow(...args).map((r) => r.id);

describe("releasesToShow", () => {
  it("shows every release since the last one seen, newest first", () => {
    expect(ids(releases, { seenId: null, joinedAt: "2026-12-01T00:00:00Z", now })).toEqual(["2026-12-20", "2026-12-12"]);
    expect(ids(releases, { seenId: "2026-12-12", joinedAt: null, now })).toEqual(["2026-12-20"]);
  });
  it("an update that skips several tells about all of them (App Store 1.2.1 to 1.3)", () => {
    const many: WhatsNewRelease[] = ["2026-12-24h", "2026-12-24g", "2026-12-24", "2026-12-22", "2026-12-16"].map((id, i) => ({
      id,
      liveAt: new Date(Date.parse("2026-12-24T15:00:00Z") - i * 86_400_000).toISOString(),
      items: [item],
    }));
    const shown = ids(many, { seenId: "2026-12-16", joinedAt: null, builtAt: new Date("2026-12-24T16:00:00Z"), now: new Date("2026-12-26T00:00:00Z") });
    expect(shown).toEqual(["2026-12-24h", "2026-12-24g", "2026-12-24", "2026-12-22"]);
  });
  it("shows nothing once the newest has been seen", () => {
    expect(ids(releases, { seenId: "2026-12-20", joinedAt: null, now })).toEqual([]);
  });
  it("skips releases from before the person joined", () => {
    expect(ids(releases, { seenId: null, joinedAt: "2026-12-20T13:00:00Z", now })).toEqual([]);
    expect(ids(releases, { seenId: null, joinedAt: "2026-12-15T00:00:00Z", now })).toEqual(["2026-12-20"]);
  });
  it("only shows what this app build has", () => {
    const builtAt = new Date("2026-12-15T00:00:00Z");
    expect(ids(releases, { seenId: null, joinedAt: null, builtAt, now })).toEqual(["2026-12-12"]);
    expect(ids(releases, { seenId: "2026-12-12", joinedAt: null, builtAt, now })).toEqual([]);
  });
  it("lets stale releases go", () => {
    expect(ids(releases, { seenId: null, joinedAt: null, now: new Date("2027-03-01T00:00:00Z") })).toEqual([]);
    expect(ids(releases, { seenId: null, joinedAt: null, now: new Date("2027-01-30T00:00:00Z") })).toEqual(["2026-12-20"]);
  });
  it("puts them newest first whatever order they arrive in", () => {
    expect(ids([...releases].reverse(), { seenId: null, joinedAt: null, now })).toEqual(["2026-12-20", "2026-12-12"]);
  });
});

describe("popupFirst", () => {
  it("lists six, and one or two more rather than a button for them", () => {
    expect([1, 6, 7, 8, 9, 33].map(popupFirst)).toEqual([1, 6, 7, 8, 6, 6]);
  });
});

describe("popupOrder", () => {
  const list = (n: number, headlines: number[]) => Array.from({ length: n }, (_, i) => ({ n: i, headline: headlines.includes(i) }));
  it("keeps a list that shows in full as it is", () => {
    expect(popupOrder(list(8, [5])).map((i) => i.n)).toEqual([0, 1, 2, 3, 4, 5, 6, 7]);
  });
  it("puts the headlines first when the rest wait behind a button, and loses nothing", () => {
    expect(popupOrder(list(9, [4, 7])).map((i) => i.n)).toEqual([4, 7, 0, 1, 2, 3, 5, 6, 8]);
  });
  it("opens the update from App Store 1.2.1 to 1.3 on the big things", () => {
    // Up to what 1.3 has: later entries must not change what this says about that update.
    const skipped = (platform: "ios" | "web") =>
      releasesFor(platform, WHATS_NEW.filter((r) => r.id > "2026-12-17" && r.id <= "2026-12-24u")).flatMap((r) => r.items);
    const first = (platform: "ios" | "web") => popupOrder(skipped(platform)).slice(0, popupFirst(skipped(platform).length)).map((i) => i.title);
    expect(first("ios")).toEqual([
      "Message your friends",
      "Read along with your audiobook",
      "App icons for every season",
      "A back for your shelves",
      "Your reading, day by day",
      "One place for your theme",
    ]);
    expect(first("web")).toEqual([
      "Message your friends",
      "A back for your shelves",
      "Your reading, day by day",
      "One place for your theme",
      "Search everything in one place",
      "Give a friend a book they want",
    ]);
  });
});

describe("popupLead", () => {
  it("takes the lead out of the list, and leaves a list without one alone", () => {
    const [a, b, c] = [{ n: 1, lead: false }, { n: 2, lead: true }, { n: 3, lead: false }];
    expect(popupLead([a, b, c])).toEqual({ lead: b, rest: [a, c] });
    expect(popupLead([a, c])).toEqual({ lead: null, rest: [a, c] });
  });
  it("opens the update to 1.3 on the personalization walkthrough, on both", () => {
    for (const platform of ["ios", "web"] as const) {
      const { lead, rest } = popupLead(releasesFor(platform, WHATS_NEW.filter((r) => r.id > "2026-12-17")).flatMap((r) => r.items));
      expect(lead?.action?.to).toBe("make-it-yours");
      expect(rest.some((i) => i.lead)).toBe(false);
    }
  });
});

describe("the iPhone app", () => {
  it("can open every target (a missing one hides the entry's button)", () => {
    const swift = readFileSync("ios/Aurora/WhatsNew/WhatsNew.swift", "utf8");
    const route = swift.slice(swift.indexOf("var route: DeepLinks.Route?"), swift.indexOf("struct WhatsNewUpdate"));
    expect(WHATS_NEW_TARGETS.filter((target) => !route.includes(`case "${target}":`))).toEqual([]);
  });
});

describe("WHATS_NEW", () => {
  it("is well formed: newest first, unique ids, known icons and targets, 1-6 items", () => {
    const ids = WHATS_NEW.map((r) => r.id);
    expect(new Set(ids).size).toBe(ids.length);
    expect([...ids].sort().reverse()).toEqual(ids);
    for (const r of WHATS_NEW) {
      expect(Number.isNaN(Date.parse(r.liveAt))).toBe(false);
      expect(r.items.length).toBeGreaterThan(0);
      expect(r.items.length).toBeLessThanOrEqual(6);
      for (const i of r.items) {
        expect(WHATS_NEW_ICONS).toContain(i.icon);
        if (i.action) expect(WHATS_NEW_TARGETS).toContain(i.action.to);
      }
    }
  });
  it("no entry is dated after a newer one (a placeholder time left in would hide it from a build)", () => {
    const times = WHATS_NEW.map((r) => Date.parse(r.liveAt));
    for (let i = 1; i < times.length; i++) expect(times[i], WHATS_NEW[i].id).toBeLessThanOrEqual(times[i - 1]);
  });
  it("every highlight has its own title (the pop-up lists several releases together)", () => {
    for (const platform of ["web", "ios"] as const) {
      const titles = releasesFor(platform).flatMap((r) => r.items.map((i) => i.title));
      expect(new Set(titles).size).toBe(titles.length);
    }
  });
  it("filters items by platform", () => {
    const web = releasesFor("web", [{ id: "a", liveAt: "2026-12-01T00:00:00Z", items: [item, { ...item, platforms: ["ios"] }] }]);
    expect(web[0].items).toHaveLength(1);
  });
});

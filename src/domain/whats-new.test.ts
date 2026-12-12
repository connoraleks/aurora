import { describe, expect, it } from "vitest";
import { WHATS_NEW, WHATS_NEW_ICONS, WHATS_NEW_TARGETS, releaseToShow, releasesFor, type WhatsNewRelease } from "./whats-new";

const item = { title: "T", how: "H", icon: "star" as const };
const releases: WhatsNewRelease[] = [
  { id: "2026-12-20", liveAt: "2026-12-20T12:00:00Z", items: [item] },
  { id: "2026-12-12", liveAt: "2026-12-12T12:00:00Z", items: [item] },
];
const now = new Date("2026-12-21T00:00:00Z");

describe("releaseToShow", () => {
  it("shows the newest release to someone who joined before it", () => {
    expect(releaseToShow(releases, { seenId: null, joinedAt: "2026-12-01T00:00:00Z", now })?.id).toBe("2026-12-20");
  });
  it("shows nothing once the newest has been seen", () => {
    expect(releaseToShow(releases, { seenId: "2026-12-20", joinedAt: null, now })).toBeNull();
  });
  it("skips releases from before the person joined", () => {
    expect(releaseToShow(releases, { seenId: null, joinedAt: "2026-12-20T13:00:00Z", now })).toBeNull();
  });
  it("only shows what this app build has", () => {
    const builtAt = new Date("2026-12-15T00:00:00Z");
    expect(releaseToShow(releases, { seenId: null, joinedAt: null, builtAt, now })?.id).toBe("2026-12-12");
    expect(releaseToShow(releases, { seenId: "2026-12-12", joinedAt: null, builtAt, now })).toBeNull();
  });
  it("lets stale releases go", () => {
    expect(releaseToShow(releases, { seenId: null, joinedAt: null, now: new Date("2027-03-01T00:00:00Z") })).toBeNull();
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
  it("filters items by platform", () => {
    const web = releasesFor("web", [{ id: "a", liveAt: "2026-12-01T00:00:00Z", items: [item, { ...item, platforms: ["ios"] }] }]);
    expect(web[0].items).toHaveLength(1);
  });
});

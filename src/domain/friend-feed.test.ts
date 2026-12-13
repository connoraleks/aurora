import { describe, expect, it } from "vitest";
import { collapseFriendActivity, gainLabel } from "./friend-feed";

let nextId = 1;
const ev = (user: string, book: string, percent: number, created_at: string) => ({
  id: nextId++,
  percent,
  created_at,
  user: { id: user },
  book: { id: book },
});

describe("friend feed", () => {
  it("keeps one row per friend, book and day, showing the latest log", () => {
    const events = [
      ev("connor", "dcc", 66, "2026-12-13T04:00:00Z"),
      ev("connor", "dcc", 75, "2026-12-13T03:59:00Z"),
      ev("connor", "dcc", 76, "2026-12-13T03:50:00Z"),
      ev("connor", "dcc", 71, "2026-12-13T01:00:00Z"),
      ev("sam", "piranesi", 40, "2026-12-13T00:30:00Z"),
      ev("connor", "dcc", 60, "2026-12-12T20:00:00Z"),
    ];
    const rows = collapseFriendActivity(events);
    expect(rows.map((r) => [r.latest.user.id, r.latest.percent, r.gain])).toEqual([
      ["connor", 66, 6],
      ["sam", 40, null],
      ["connor", 60, null],
    ]);
  });

  it("drops a day that only moved someone back, but never the day they finished", () => {
    const events = [
      ev("connor", "dcc", 58, "2026-12-13T04:00:00Z"),
      ev("connor", "dcc", 60, "2026-12-12T20:00:00Z"),
      ev("kit", "dune", 100, "2026-12-13T04:00:00Z"),
      ev("kit", "dune", 100, "2026-12-12T04:00:00Z"),
      ev("kit", "dune", 90, "2026-12-11T04:00:00Z"),
    ];
    const rows = collapseFriendActivity(events);
    expect(rows.map((r) => [r.latest.user.id, r.latest.created_at.slice(0, 10)])).toEqual([
      ["connor", "2026-12-12"],
      ["kit", "2026-12-12"],
      ["kit", "2026-12-11"],
    ]);
  });

  it("stops at the limit and labels gains", () => {
    const events = Array.from({ length: 30 }, (_, i) => ev(`u${i}`, "b", 10, "2026-12-13T04:00:00Z"));
    expect(collapseFriendActivity(events, 5)).toHaveLength(5);
    expect(gainLabel(9.6, 50)).toBe("+9%");
    expect(gainLabel(0.4, 50)).toBeNull();
    expect(gainLabel(null, 50)).toBeNull();
    expect(gainLabel(12, 100)).toBeNull();
  });
});

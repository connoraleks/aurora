import { describe, expect, it } from "vitest";
import { collapseFriendActivity, collapseQuoteSaves, gainLabel, quoteFeedVerb, withoutCardFinishes } from "./friend-feed";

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
    const rows = collapseFriendActivity(events, "UTC");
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
    const rows = collapseFriendActivity(events, "UTC");
    expect(rows.map((r) => [r.latest.user.id, r.latest.created_at.slice(0, 10)])).toEqual([
      ["connor", "2026-12-12"],
      ["kit", "2026-12-12"],
      ["kit", "2026-12-11"],
    ]);
  });

  it("ends a day at the viewer's midnight, not at 7 PM on the East Coast", () => {
    const events = [
      ev("sam", "dune", 40, "2026-12-31T05:10:00Z"), // 12:10 AM in New York
      ev("sam", "dune", 30, "2026-12-31T00:20:00Z"), // 7:20 PM
      ev("sam", "dune", 25, "2026-12-30T23:40:00Z"), // 6:40 PM
      ev("sam", "dune", 10, "2026-12-30T04:59:00Z"), // 11:59 PM the evening before
    ];
    expect(collapseFriendActivity(events, "America/New_York").map((r) => [r.latest.percent, r.gain])).toEqual([
      [40, 10],
      [30, 20],
      [10, null],
    ]);
  });

  it("stops at the limit and labels gains", () => {
    const events = Array.from({ length: 30 }, (_, i) => ev(`u${i}`, "b", 10, "2026-12-13T04:00:00Z"));
    expect(collapseFriendActivity(events, "UTC", 5)).toHaveLength(5);
    expect(gainLabel(9.6, 50)).toBe("+9%");
    expect(gainLabel(0.4, 50)).toBeNull();
    expect(gainLabel(null, 50)).toBeNull();
    expect(gainLabel(12, 100)).toBeNull();
  });
});

describe("collapseQuoteSaves", () => {
  const save = (user: string | null, book: string | null, created_at: string) => ({
    id: `q${nextId++}`,
    created_at,
    user: user ? { id: user } : null,
    book: book ? { id: book } : null,
  });

  it("keeps one row per friend, book and day, and counts the quotes", () => {
    const saves = [
      save("sam", "dune", "2026-12-13T21:00:00Z"),
      save("kit", "dune", "2026-12-13T20:30:00Z"),
      save("sam", "dune", "2026-12-13T20:00:00Z"),
      save("sam", "emma", "2026-12-13T19:00:00Z"),
      save("sam", "dune", "2026-12-12T23:00:00Z"),
    ];
    const rows = collapseQuoteSaves(saves, "UTC");
    expect(rows.map((r) => [r.latest.user?.id, r.latest.book?.id, r.latest.created_at.slice(0, 10), r.count])).toEqual([
      ["sam", "dune", "2026-12-13", 2],
      ["kit", "dune", "2026-12-13", 1],
      ["sam", "emma", "2026-12-13", 1],
      ["sam", "dune", "2026-12-12", 1],
    ]);
    // The row carries the day's newest save.
    expect(rows[0].latest.created_at).toBe("2026-12-13T21:00:00Z");
  });

  it("skips saves whose friend or book can't be seen, and stops at the limit", () => {
    expect(collapseQuoteSaves([save(null, "dune", "2026-12-13T21:00:00Z"), save("sam", null, "2026-12-13T21:00:00Z")], "UTC")).toEqual([]);
    const many = Array.from({ length: 30 }, (_, i) => save(`u${i % 10}`, "b", "2026-12-13T04:00:00Z"));
    const rows = collapseQuoteSaves(many, "UTC", 5);
    expect(rows).toHaveLength(5);
    // Later saves still count toward the rows that made it.
    expect(rows[0].count).toBe(3);
  });

  it("lets a finish show once, as the card friends can answer", () => {
    const events = [ev("sam", "dune", 100, "2026-12-13T04:00:00Z"), ev("sam", "piranesi", 100, "2026-12-13T03:00:00Z"), ev("ana", "dune", 60, "2026-12-13T02:00:00Z")];
    const cards = [{ user: { id: "sam" }, book: { id: "dune" } }, { user: { id: "ana" }, book: { id: "dune" } }];
    // Sam's finish of Dune has a card; the finish without one and Ana's progress keep their rows.
    expect(withoutCardFinishes(events, cards).map((e) => [e.user.id, e.book.id])).toEqual([
      ["sam", "piranesi"],
      ["ana", "dune"],
    ]);
  });

  it("words the line", () => {
    expect(quoteFeedVerb(1)).toBe("saved a quote from");
    expect(quoteFeedVerb(3)).toBe("saved 3 quotes from");
  });
});

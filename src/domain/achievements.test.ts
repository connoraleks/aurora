import { describe as group, expect, it } from "vitest";
import { ACHIEVEMENTS, describe, nearest, newUnlocks, showcase, tone, toUnlocks, unlockTitle, type BoardEntry } from "./achievements";

const entry = (over: Partial<BoardEntry>): BoardEntry => ({
  key: "bookworm",
  category: "milestones",
  position: 10,
  thresholds: [1, 10, 50, 100, 250],
  yearly: false,
  hidden: false,
  value: 0,
  levels: [],
  earned_at: null,
  pinned: false,
  ...over,
});

group("tone", () => {
  it("climbs bronze, silver, gold and ends on aurora", () => {
    expect([1, 2, 3, 4, 5].map((l) => tone(l, 5))).toEqual(["bronze", "bronze", "silver", "gold", "aurora"]);
    expect([1, 2, 3, 4].map((l) => tone(l, 4))).toEqual(["bronze", "silver", "gold", "aurora"]);
    expect(tone(1, 1)).toBe("gold");
    expect(tone(0, 4)).toBe("locked");
  });
});

group("describe", () => {
  it("shows progress toward the next level", () => {
    const v = describe(entry({ value: 7, levels: [1] }));
    expect(v).toMatchObject({ earned: true, level: 1, levelCount: 5, earnedText: "Finish your first book" });
    expect(v.next).toMatchObject({ goal: "Finish 10 books", value: 7, target: 10 });
    expect(v.next!.fraction).toBeCloseTo(0.7);
  });

  it("has no next step once every level is reached", () => {
    expect(describe(entry({ value: 300, levels: [1, 2, 3, 4, 5] })).next).toBeNull();
  });

  it("lists the years for yearly achievements", () => {
    const v = describe(entry({ key: "goal_getter", yearly: true, thresholds: [1], value: 2, levels: [2025, 2026] }));
    expect(v).toMatchObject({ earned: true, level: 2, tone: "gold", next: null });
    expect(v.earnedText).toBe("Reach your yearly reading goal: 2025, 2026");
  });

  it("has copy for every achievement", () => {
    for (const copy of Object.values(ACHIEVEMENTS)) expect(copy.goal(1).length).toBeGreaterThan(0);
  });
});

group("showcase and nearest", () => {
  const views = [
    describe(entry({ key: "bookworm", value: 12, levels: [1, 2], earned_at: "2026-12-01T00:00:00Z" })),
    describe(entry({ key: "critic", thresholds: [1, 10, 50], value: 9, levels: [1], earned_at: "2026-12-05T00:00:00Z" })),
    describe(entry({ key: "doorstopper", category: "range", thresholds: [1], value: 1, levels: [1], earned_at: "2026-11-01T00:00:00Z", pinned: true })),
    describe(entry({ key: "page_turner", thresholds: [1000, 10000], value: 400 })),
  ];

  it("puts pinned achievements first, then the newest", () => {
    expect(showcase(views).map((v) => v.key)).toEqual(["doorstopper", "critic", "bookworm"]);
  });

  it("finds the achievement closest to its next level", () => {
    expect(nearest(views)?.key).toBe("critic");
  });

  it("names levels in unlocks", () => {
    expect(unlockTitle("bookworm", 1, 5, false)).toBe("Bookworm");
    expect(unlockTitle("bookworm", 2, 5, false)).toBe("Bookworm, Level 2");
    expect(unlockTitle("goal_getter", 2026, 1, true)).toBe("Goal getter 2026");
  });
});

group("friends and clubs", () => {
  it("has copy for the new achievements and skips weak nudges", () => {
    expect(ACHIEVEMENTS.perfect_attendance.goal(3)).toBe("Say you're going and finish the club read for 3 meetings");
    const half = describe(entry({ key: "cheerleader", category: "social", thresholds: [10, 100, 500], value: 4 }));
    expect(nearest([half], 0.5)).toBeNull();
    expect(nearest([half])?.key).toBe("cheerleader");
  });
});

group("new unlocks", () => {
  const unlock = (key: string, level = 1) => toUnlocks([{ key, level, backfilled: false }], [])[0];

  it("announces each unlock once, however often the database returns it", () => {
    const announced = new Set<string>();
    expect(newUnlocks([unlock("cheerleader")], announced).map((u) => u.key)).toEqual(["cheerleader"]);
    // Checked again while the card is still up, with one more earned in between.
    expect(newUnlocks([unlock("cheerleader"), unlock("critic")], announced).map((u) => u.key)).toEqual(["critic"]);
    expect(newUnlocks([unlock("cheerleader")], announced)).toEqual([]);
  });

  it("announces the next level of one already shown", () => {
    const announced = new Set<string>();
    newUnlocks([unlock("bookworm")], announced);
    expect(newUnlocks([unlock("bookworm", 2)], announced)).toHaveLength(1);
  });
});

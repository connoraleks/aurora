import { describe, expect, it } from "vitest";
import { goalNextText, goalPicks, goalRateText, goalShelf, goalSpots, goalStart, goalVersusText } from "./goal-shelf";

// ios/AuroraTests/GoalShelfTests.swift checks the iPhone's copy against the same answers.
describe("the goal card's shelf", () => {
  it("offers three usual goals and last year's own count", () => {
    const said = (lastYear: number | null) => goalPicks(2027, lastYear).map((p) => `${p.books} ${p.says}`);
    expect(said(18)).toEqual(["12 1 a month", "18 like 2026", "24 2 a month", "52 1 a week"]);
    expect(said(3)[0]).toBe("3 like 2026");
    expect(said(70)[3]).toBe("70 like 2026");
    // The same number once.
    expect(said(24)).toEqual(["12 1 a month", "24 like 2026", "52 1 a week"]);
    for (const none of [null, 0, 1001]) expect(said(none)).toEqual(["12 1 a month", "24 2 a month", "52 1 a week"]);
  });

  it("starts at a number that asks for no fewer than last year", () => {
    expect([null, 0, 5, 12, 13, 18, 24, 25, 60, 2000].map(goalStart)).toEqual([12, 12, 12, 12, 24, 24, 24, 25, 60, 1000]);
  });

  it("says how often that is", () => {
    const said = (n: number) => goalRateText(n);
    expect(said(1)).toBe("One in the whole year");
    expect([2, 3, 4, 5, 6, 8].map(said)).toEqual([6, 4, 3, 2, 2, 2].map((n) => `About 1 every ${n} months`));
    expect([9, 11, 12, 14].map(said)).toEqual(Array(4).fill("About 1 a month"));
    expect([18, 24, 30, 51].map(said)).toEqual(["About 1.5 a month", "About 2 a month", "About 2.5 a month", "About 4.5 a month"]);
    expect([52, 60, 78, 104, 364].map(said)).toEqual(["About 1 a week", "About 1 a week", "About 1.5 a week", "About 2 a week", "About 7 a week"]);
    expect([365, 1000].map(said)).toEqual(["About 1 a day", "About 2.5 a day"]);
  });

  it("compares it with last year", () => {
    expect(goalVersusText(24, 2027, 18)).toBe("6 more than 2026");
    expect(goalVersusText(18, 2027, 18)).toBe("Same as 2026");
    expect(goalVersusText(12, 2027, 18)).toBe("6 fewer than 2026");
    expect(goalVersusText(24, 2027, 18, true)).toBe("6 more than 2026 so far");
    expect(goalVersusText(24, 2027, 0)).toBeNull();
    expect(goalVersusText(24, 2027, null)).toBeNull();
  });

  it("says what fills the next spot", () => {
    const goal = { books: 24, finished: 0, book: { title: "Dracula", percent: 42.9 }, startsLater: false };
    expect(goalNextText(goal)).toBe("Dracula is 42% of the way to the first spot.");
    expect(goalNextText({ ...goal, finished: 3 })).toBe("Dracula is 42% of the way to the next spot.");
    expect(goalNextText({ ...goal, book: { title: "Dracula", percent: 0.4 } })).toBe("Finish Dracula to fill the first spot.");
    expect(goalNextText({ ...goal, book: null })).toBe("Finish a book to fill the first spot.");
    expect(goalNextText({ ...goal, finished: 24 })).toBe("Goal reached!");
    expect(goalNextText({ ...goal, startsLater: true })).toBe("Your goal is set. It starts January 1.");
  });

  it("stands one book for each on one board, then two", () => {
    const rows = (n: number) => goalShelf(n).rows.map((r) => r.length);
    expect([1, 24, 30, 31, 60, 61, 90, 1000].map(rows)).toEqual([[1], [24], [30], [30, 1], [30, 30], [45, 16], [45, 45], [45, 45]]);
    expect([24, 31, 61].map((n) => goalShelf(n).perRow)).toEqual([24, 30, 45]);
    for (const { height } of goalShelf(1000).rows.flat()) expect(height).toBeLessThan(0.9);
    // The same books on both apps.
    expect(goalShelf(24).rows[0].slice(0, 2)).toEqual([{ height: 0.66, color: "#f3ac4d" }, { height: 0.758, color: "#d79446" }]);
  });

  it("fills the spots with what's finished and the book being read", () => {
    expect(goalSpots(4, 1, 42.9)).toEqual([1, 0.42, 0, 0]);
    expect(goalSpots(2, 5, null)).toEqual([1, 1]);
    expect(goalSpots(1000, 0, null)).toHaveLength(90);
  });
});

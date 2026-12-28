import { describe, expect, it } from "vitest";
import { passedYou, raceLeft, raceSpots, rankBoard } from "./race";

const row = (user_id: string, percent: number, week_ago_percent = 0, finished = false) => ({ user_id, percent, week_ago_percent, finished });

describe("passed you", () => {
  it("names people who were behind you a week ago and are ahead now", () => {
    const rows = [row("me", 40, 20), row("sam", 55, 30), row("kit", 70, 60), row("lee", 20, 5)];
    expect(passedYou(rows, "me")).toEqual(["sam"]);
  });

  it("says nothing before you start or after you finish", () => {
    expect(passedYou([row("me", 0), row("sam", 30)], "me")).toEqual([]);
    expect(passedYou([row("me", 100, 50, true), row("sam", 100, 10, true)], "me")).toEqual([]);
    expect(passedYou([row("sam", 30)], null)).toEqual([]);
  });
});

describe("race line", () => {
  /** Where the browser puts each photo on a line this wide. */
  const lefts = (spots: ReturnType<typeof raceSpots>, width: number, gap: number) =>
    spots.map((_, i) => {
      const css = raceLeft(spots, i, `${gap}px`);
      const js = css.replace(/([\d.]+)%/g, (_m, n) => String((Number(n) * width) / 100)).replace(/px/g, "").replace(/\b(max|min)\(/g, "Math.$1(");
      return new Function(`return ${js}`)() as number;
    });

  // LoreFeaturesTests.testRaceLineStandsPeopleSideBySide checks the same numbers on the iPhone.
  it("stands people side by side, the one ahead at their real place", () => {
    const spots = raceSpots([row("a", 50), row("b", 52), row("c", 47), row("d", 10), row("e", 100, 0, true), row("me", 100, 0, true)], "me");
    expect(spots.map((s) => s.user_ids[0])).toEqual(["me", "e", "b", "a", "c", "d"]);
    expect(lefts(spots, 300, 34)).toEqual([300, 266, 156, 122, 88, 30]);
  });

  it("lines people up forward when they have all just started", () => {
    const spots = raceSpots([row("a", 0), row("b", 0), row("c", 5)], null);
    expect(lefts(spots, 300, 34)).toEqual([68, 34, 0]);
  });

  it("never lets two photos overlap or leave the line", () => {
    for (const places of [[100, 100, 100, 100, 99, 97], [0, 0, 1, 2, 3, 99], [30, 31, 32, 33, 34, 35], [0, 8, 50, 58, 92, 100]]) {
      const at = lefts(raceSpots(places.map((p, i) => row(String(i), p)), null), 240, 34);
      expect(Math.max(...at)).toBeLessThanOrEqual(240);
      expect(Math.min(...at)).toBeGreaterThanOrEqual(0);
      at.slice(1).forEach((x, i) => expect(at[i] - x).toBeGreaterThanOrEqual(34 - 1e-9));
    }
  });

  it("shows three of a crowd and counts the rest, you always among the three", () => {
    const crowd = ["a", "b", "c", "d", "me", "f"].map((id) => row(id, 100, 0, true));
    expect(raceSpots([...crowd, row("g", 20)], "me")).toEqual([
      { user_ids: ["me"], position: 100 },
      { user_ids: ["a"], position: 100 },
      { user_ids: ["b"], position: 100 },
      { user_ids: ["c", "d", "f"], position: 100 },
      { user_ids: ["g"], position: 20 },
    ]);
    expect(raceSpots(crowd.slice(0, 4), null)).toHaveLength(4);
  });
});

describe("leaderboard", () => {
  it("ranks by days this week, then streak, then books", () => {
    const ranked = rankBoard([
      { user_id: "a", days_this_week: 3, streak: 1, books_this_year: 9 },
      { user_id: "b", days_this_week: 5, streak: 0, books_this_year: 1 },
      { user_id: "c", days_this_week: 3, streak: 3, books_this_year: 0 },
    ]);
    expect(ranked.map((r) => r.user_id)).toEqual(["b", "c", "a"]);
  });
});

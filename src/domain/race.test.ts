import { describe, expect, it } from "vitest";
import { passedYou, raceMarkers, rankBoard } from "./race";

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

describe("race markers", () => {
  it("stacks people who are close together", () => {
    const markers = raceMarkers([row("a", 50), row("b", 52), row("c", 47), row("d", 10), row("e", 100, 0, true)]);
    expect(markers).toEqual([
      { user_id: "e", position: 100, stack: 0 },
      { user_id: "b", position: 52, stack: 0 },
      { user_id: "a", position: 50, stack: 1 },
      { user_id: "c", position: 47, stack: 2 },
      { user_id: "d", position: 10, stack: 0 },
    ]);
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

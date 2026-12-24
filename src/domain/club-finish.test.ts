import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { CLUB_FINISH, clubFinishAverage, clubFinishEyebrow, clubFinishNext, clubFinishVerdict, dotSize, ratingDots } from "./club-finish";

describe("a club finish", () => {
  it("says how much the club agreed", () => {
    expect(clubFinishVerdict([8, 8, 8])).toBe("We gave it exactly the same.");
    expect(clubFinishVerdict([8, 9, 10])).toBe("We all agreed on this one.");
    expect(clubFinishVerdict([5, 10])).toBe("We mostly agreed.");
    expect(clubFinishVerdict([5, 9, 10])).toBe("We mostly agreed.");
    expect(clubFinishVerdict([4, 10])).toBe("We couldn't agree on this one.");
  });

  it("averages in stars", () => {
    expect(clubFinishAverage([10, 10, 9, 8, 4, 9])).toEqual({ amount: "4.2", label: "stars from 6 of us" });
    expect(clubFinishAverage([8, 8])).toEqual({ amount: "4.0", label: "stars from 2 of us" });
  });

  it("piles up the same rating", () => {
    expect(ratingDots([10, 4, 10, 9])).toEqual([
      { rating: 4, level: 0 },
      { rating: 9, level: 0 },
      { rating: 10, level: 0 },
      { rating: 10, level: 1 },
    ]);
  });

  it("shrinks the dots only when a pile would be too tall", () => {
    expect(dotSize(ratingDots([10, 10]), { most: 60, height: 200 })).toBe(60);
    expect(dotSize(ratingDots(Array(10).fill(10)), { most: 60, height: 200 })).toBe(20);
  });

  it("names the club and what's next", () => {
    expect(clubFinishEyebrow({ clubName: " The Night Owls " })).toBe("The Night Owls finished");
    expect(clubFinishNext({ title: "Emma", status: "current" })).toBe("Now reading");
    expect(clubFinishNext({ title: "Emma", status: "upcoming" })).toBe("Next up");
  });

  it("is worded the same in the iPhone app", () => {
    const swift = readFileSync(join(__dirname, "../../ios/Aurora/Domain/ClubFinish.swift"), "utf8");
    for (const line of Object.values(CLUB_FINISH)) expect(swift).toContain(`"${line}"`);
  });
});

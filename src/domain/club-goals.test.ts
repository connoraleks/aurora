import { describe, expect, it } from "vitest";
import { clubGoalAhead, clubGoalFraction, clubGoalMine, clubGoalPace, clubGoalPath, clubGoalProgress, clubGoalSeason, clubGoalTitle, clubGoalYearParam, nextClubGoalYear, suggestedClubTarget } from "./club-goals";

describe("club goals", () => {
  it("reads as a shared number", () => {
    expect(clubGoalTitle({ kind: "books", target: 60, year: 2027 })).toBe("60 books together in 2027");
    expect(clubGoalTitle({ kind: "pages", target: 12000, year: 2027 })).toBe("12,000 pages together in 2027");
    expect(clubGoalProgress({ kind: "books", target: 60, progress: 18 })).toBe("18 of 60 books");
    expect(clubGoalMine("books", 1)).toBe("1 book from you");
    expect(clubGoalMine("pages", 1250)).toBe("1,250 pages from you");
  });

  it("suggests a book a month each, or 300 pages a month each", () => {
    expect(suggestedClubTarget("books", 5)).toBe(60);
    expect(suggestedClubTarget("books", 0)).toBe(12);
    expect(suggestedClubTarget("pages", 3)).toBe(11000);
  });

  it("caps the bar at full", () => {
    expect(clubGoalFraction({ target: 10, progress: 15 })).toBe(1);
    expect(clubGoalFraction({ target: 10, progress: 5 })).toBe(0.5);
  });

  it("offers next year's goal in December, by UTC", () => {
    expect(nextClubGoalYear(new Date("2026-11-30T23:59:00Z"))).toBeNull();
    expect(nextClubGoalYear(new Date("2026-12-01T00:00:00Z"))).toBe(2027);
    expect(nextClubGoalYear(new Date("2027-01-01T00:00:00Z"))).toBeNull();
    expect(clubGoalAhead({ year: 2027, kind: null, target: null })).toBe("2027 starts January 1");
    expect(clubGoalAhead({ year: 2027, kind: "pages", target: 12000 })).toBe("2027 goal: 12,000 pages");
  });

  it("can name its year in the address", () => {
    expect(clubGoalPath("c1")).toBe("/clubs/c1/goal");
    expect(clubGoalPath("c1", 2026)).toBe("/clubs/c1/goal?year=2026");
    expect(clubGoalYearParam("2026")).toBe(2026);
    for (const odd of [undefined, "", "26", "1999", "2101", "2026.5", "next", ["2026", "2027"]]) expect(clubGoalYearParam(odd)).toBeNull();
  });

  it("waits for the year to start", () => {
    expect(clubGoalPace({ kind: "books", target: 24, progress: 0, year: 2027 }, "2026-12-20").status).toBe("upcoming");
  });

  it("compares with an even pace through the year", () => {
    // July 2: about half the year gone.
    expect(clubGoalPace({ kind: "books", target: 24, progress: 12, year: 2027 }, "2027-07-02").status).toBe("on_track");
    const ahead = clubGoalPace({ kind: "books", target: 24, progress: 15, year: 2027 }, "2027-06-30");
    expect(ahead).toEqual({ status: "ahead", line: "3 books ahead of pace" });
    const behind = clubGoalPace({ kind: "books", target: 24, progress: 9, year: 2027 }, "2027-06-30");
    expect(behind.status).toBe("behind");
    expect(behind.line).toMatch(/^3 books behind pace\. About 2\.\d a month gets you there\.$/);
  });

  it("gives pages some slack before calling it ahead or behind", () => {
    expect(clubGoalPace({ kind: "pages", target: 36500, progress: 18300, year: 2027 }, "2027-07-02").status).toBe("on_track");
    expect(clubGoalPace({ kind: "pages", target: 36500, progress: 20000, year: 2027 }, "2027-07-02").status).toBe("ahead");
  });

  it("celebrates a goal reached and owns up to one missed", () => {
    expect(clubGoalPace({ kind: "books", target: 24, progress: 24, year: 2027 }, "2027-11-01").line).toBe("Goal reached!");
    expect(clubGoalPace({ kind: "books", target: 24, progress: 26, year: 2027 }, "2027-11-01").line).toBe("Goal reached, 2 books over.");
    expect(clubGoalPace({ kind: "books", target: 24, progress: 20, year: 2027 }, "2028-01-03")).toEqual({ status: "over", line: "The year ended 4 books short." });
    expect(clubGoalPace({ kind: "books", target: 24, progress: 20, year: 2027 }, "2027-12-30").line).toBe("4 to go, 1 day left.");
  });
});

describe("club goal season", () => {
  it("runs from December through January", () => {
    expect(clubGoalSeason(new Date("2026-12-17T12:00:00Z"))?.year).toBe(2027);
    expect(clubGoalSeason(new Date("2027-01-20T12:00:00Z"))?.line).toMatch(/^This January: set a 2027 reading goal/);
    expect(clubGoalSeason(new Date("2027-02-01T12:00:00Z"))).toBeNull();
    expect(clubGoalSeason(new Date("2027-11-30T12:00:00Z"))).toBeNull();
  });
});

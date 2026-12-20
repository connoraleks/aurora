import { describe, expect, it } from "vitest";
import { chapterRangeLabel, currentWeekIndex, datesLine, splitIntoWeeks, weekCount, weekStatus } from "./buddy-schedule";

// The same cases as ios/AuroraTests/BuddyScheduleTests.swift.

const numbered = (n: number) => Array.from({ length: n }, (_, i) => ({ title: `Chapter ${i + 1}`, endPercent: ((i + 1) / n) * 100 }));

describe("weekCount", () => {
  it("counts a week per started seven days, up to 52", () => {
    expect(weekCount("2027-01-05", "2027-01-05")).toBe(1);
    expect(weekCount("2027-01-05", "2027-01-11")).toBe(1);
    expect(weekCount("2027-01-05", "2027-01-12")).toBe(2);
    expect(weekCount("2027-01-05", "2027-02-01")).toBe(4);
    expect(weekCount("2027-01-05", "2028-01-05")).toBe(52);
    expect(weekCount("2027-01-05", "2027-01-04")).toBe(0);
  });
});

describe("splitIntoWeeks", () => {
  it("splits by chapter as evenly as the chapters allow", () => {
    const weeks = splitIntoWeeks({ startsOn: "2027-01-05", endsOn: "2027-02-01", chapters: numbered(19) });
    expect(weeks.map((w) => w.label)).toEqual(["Chapters 1–5", "Chapters 6–10", "Chapters 11–14", "Chapters 15–19"]);
    expect(weeks.map((w) => [w.starts_on, w.ends_on])).toEqual([
      ["2027-01-05", "2027-01-11"],
      ["2027-01-12", "2027-01-18"],
      ["2027-01-19", "2027-01-25"],
      ["2027-01-26", "2027-02-01"],
    ]);
    expect(weeks[3].to_percent).toBe(100);
    expect(weeks[0].to_percent).toBeCloseTo(26.32, 2);
  });

  it("names unnumbered chapters by their titles", () => {
    const chapters = [
      { title: "Prologue", endPercent: 5 },
      { title: "Chapter 1", endPercent: 50 },
      { title: "Chapter 2", endPercent: 95 },
      { title: "Epilogue", endPercent: 100 },
    ];
    const weeks = splitIntoWeeks({ startsOn: "2027-01-05", endsOn: "2027-01-18", chapters });
    expect(weeks.map((w) => w.label)).toEqual(["Prologue – Chapter 1", "Chapter 2 – Epilogue"]);
  });

  it("falls back to pages, then to percents", () => {
    expect(splitIntoWeeks({ startsOn: "2027-01-05", endsOn: "2027-01-25", chapters: numbered(2), pageCount: 300 }).map((w) => w.label)).toEqual([
      "Pages 1–100",
      "Pages 101–200",
      "Pages 201–300",
    ]);
    const byPercent = splitIntoWeeks({ startsOn: "2027-01-05", endsOn: "2027-01-25" });
    expect(byPercent.map((w) => w.label)).toEqual(["To 33%", "To 66%", "To the end"]);
    expect(byPercent.map((w) => w.to_percent)).toEqual([33.33, 66.67, 100]);
  });

  it("gives nothing for dates that go backwards", () => {
    expect(splitIntoWeeks({ startsOn: "2027-01-05", endsOn: "2027-01-01" })).toEqual([]);
  });
});

describe("wording", () => {
  it("labels chapter ranges", () => {
    expect(chapterRangeLabel("Chapter 4", "Chapter 4")).toBe("Chapter 4");
    expect(chapterRangeLabel("ONE", "Chapter Three")).toBe("Chapters 1–3");
    expect(chapterRangeLabel("x".repeat(60), "y".repeat(60)).length).toBeLessThanOrEqual(80);
  });

  it("describes the dates", () => {
    expect(datesLine("2027-01-05", "2027-02-01")).toBe("Jan 5 – Feb 1");
    expect(datesLine("2027-01-05", null)).toBe("From Jan 5");
    expect(datesLine(null, "2027-02-01")).toBe("Finish by Feb 1");
    expect(datesLine(null, null)).toBeNull();
  });

  it("finds this week and where you stand", () => {
    const weeks = splitIntoWeeks({ startsOn: "2027-01-05", endsOn: "2027-01-18" });
    expect(currentWeekIndex(weeks, "2027-01-04")).toBeNull();
    expect(currentWeekIndex(weeks, "2027-01-12")).toBe(1);
    expect(weekStatus(weeks[0], 60, "2027-01-12")).toBe("done");
    expect(weekStatus(weeks[0], 20, "2027-01-12")).toBe("behind");
    expect(weekStatus(weeks[1], 20, "2027-01-12")).toBe("now");
    expect(weekStatus(weeks[1], null, "2027-01-06")).toBe("later");
  });
});

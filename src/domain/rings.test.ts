import { describe, expect, it } from "vitest";
import { dailyRings, describeToday, describeWeek, nextMilestone } from "./rings";

const day = (date: string, pages = 0, seconds = 0, listenedPages = 0) => ({ date, pages, seconds, listenedPages, percent: 0 });

describe("nextMilestone", () => {
  it("steps through milestones, then repeats the last one", () => {
    expect(nextMilestone(0)).toBe(3);
    expect(nextMilestone(3)).toBe(7);
    expect(nextMilestone(29)).toBe(30);
    expect(nextMilestone(999)).toBe(1000);
    expect(nextMilestone(1000)).toBe(2000);
  });
});

describe("dailyRings", () => {
  const today = "2026-12-10";
  const week = [
    day("2026-12-04", 10),
    day("2026-12-05"),
    day("2026-12-06", 0, 600, 5),
    day("2026-12-07"),
    day("2026-12-08", 5),
    day("2026-12-09", 30),
    day(today, 12, 120, 3),
  ];

  it("counts today's pages plus the pages listened, not minutes", () => {
    const [todayRing] = dailyRings(week, today, { current: 3, longest: 5, atRisk: false });
    expect(todayRing).toMatchObject({ key: "today", value: 15, target: 20, closed: false, caption: "15 of 20 pages" });
    expect(todayRing.fraction).toBeCloseTo(0.75);
  });

  it("closes the week ring at five reading days and fills the streak toward its milestone", () => {
    const rings = dailyRings(week, today, { current: 3, longest: 5, atRisk: false }, 10);
    expect(rings[0].closed).toBe(true);
    expect(rings[0].fraction).toBe(1);
    expect(rings[1]).toMatchObject({ value: 5, target: 5, closed: true });
    expect(rings[2]).toMatchObject({ value: 3, target: 7, caption: "3 of 7 days" });
  });

  it("closes the week ring at the reader's own number of days", () => {
    const streak = { current: 3, longest: 5, atRisk: false };
    // Five of the last seven days have reading.
    expect(dailyRings(week, today, streak, 20, 7)[1]).toMatchObject({ value: 5, target: 7, closed: false, caption: "5 of 7 days" });
    expect(dailyRings(week, today, streak, 20, 3)[1]).toMatchObject({ value: 5, target: 3, closed: true, caption: "5 days", fraction: 1 });
    expect(dailyRings([], today, streak, 20, 1)[1]).toMatchObject({ value: 0, target: 1, caption: "0 of 1 day" });
    // Out of range falls back into 1 to 7.
    expect(dailyRings(week, today, streak, 20, 0)[1].target).toBe(5);
    expect(dailyRings(week, today, streak, 20, 12)[1].target).toBe(7);
    expect(dailyRings(week, today, streak, 20, -2)[1].target).toBe(1);
  });

  it("counts today's minutes read and listened when the goal is in minutes", () => {
    const withTime = week.map((d) => (d.date === today ? { ...d, minutes: 42 } : d));
    const [todayRing, weekRing] = dailyRings(withTime, today, { current: 3, longest: 5, atRisk: false }, 30, 5, "minutes");
    expect(todayRing).toMatchObject({ key: "today", value: 42, target: 30, closed: true, caption: "42 of 30 min", unit: "minutes" });
    // A minutes goal is its own number: 0 falls back to the default, past a day is a day.
    expect(dailyRings(withTime, today, { current: 0, longest: 0, atRisk: false }, 0, 5, "minutes")[0].target).toBe(30);
    expect(dailyRings(withTime, today, { current: 0, longest: 0, atRisk: false }, 5000, 5, "minutes")[0].target).toBe(1440);
    expect(weekRing.value).toBe(5);
  });

  it("counts a day with only timed reading as a reading day", () => {
    const timedOnly = week.map((d) => (d.date === "2026-12-07" ? { ...d, minutes: 20 } : d));
    const [, weekRing] = dailyRings(timedOnly, today, { current: 3, longest: 5, atRisk: false });
    expect(weekRing.value).toBe(6);
  });

  it("clamps silly goals", () => {
    expect(dailyRings([], today, { current: 0, longest: 0, atRisk: false }, 0)[0].target).toBe(20);
    expect(dailyRings([], today, { current: 0, longest: 0, atRisk: false }, -5)[0].target).toBe(1);
    expect(dailyRings([], today, { current: 0, longest: 0, atRisk: false }, 9000)[0].target).toBe(500);
  });
});

describe("the lines under your daily goal", () => {
  it("says how much is left today, or that it's done", () => {
    expect(describeToday({ value: 12, target: 20, closed: false, unit: "pages" })).toBe("8 more pages to go today.");
    expect(describeToday({ value: 19, target: 20, closed: false, unit: "pages" })).toBe("1 more page to go today.");
    expect(describeToday({ value: 0, target: 30, closed: false, unit: "minutes" })).toBe("30 more minutes to go today.");
    expect(describeToday({ value: 25, target: 20, closed: true, unit: "pages" })).toBe("Today's goal is done.");
  });

  it("counts the days of the week", () => {
    expect(describeWeek({ caption: "4 of 5 days" })).toBe("4 of 5 days this week");
  });
});

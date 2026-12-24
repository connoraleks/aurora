import { describe, expect, it } from "vitest";
import { paceProgress, startingUnit, suggestEnd, suggestTarget, targetProblem, weekAverages, weekLabel, type PaceGoal } from "./pace-goal";
import type { DayActivity } from "./stats";

const today = "2026-12-24";
const goal: PaceGoal = { unit: "pages", from: 18, target: 22, endsOn: "2027-01-31" };
const day = (date: string, pages: number, minutes = 0): [string, DayActivity] => [date, { date, pages, seconds: 0, listenedPages: 0, percent: 0, minutes }];

describe("weekAverages", () => {
  it("averages each of the last four weeks over seven days, oldest first", () => {
    const days = new Map([day("2026-11-20", 700), day("2026-12-03", 105), day("2026-12-04", 119), day("2026-12-17", 133), day("2026-12-18", 70), day("2026-12-24", 77, 140)]);
    expect(weekAverages(days, today)).toEqual([
      { endsOn: "2026-12-03", pages: 15, minutes: 0 },
      { endsOn: "2026-12-10", pages: 17, minutes: 0 },
      { endsOn: "2026-12-17", pages: 19, minutes: 0 },
      { endsOn: "2026-12-24", pages: 21, minutes: 20 },
    ]);
    expect(weekLabel("2026-12-03", today)).toBe("Dec 3");
    expect(weekLabel(today, today)).toBe("Now");
  });
});

describe("suggestions", () => {
  it("counts what the daily goal does, or what there is to go by", () => {
    expect(startingUnit("minutes", { pages: 20, minutes: 30 })).toBe("minutes");
    expect(startingUnit("minutes", { pages: 20, minutes: 0 })).toBe("pages");
    expect(startingUnit("minutes", { pages: 0, minutes: 0 })).toBe("minutes");
  });

  it("starts a fifth above what you read now, one more at least", () => {
    expect(suggestTarget(18, "pages")).toBe(22);
    expect(suggestTarget(2, "pages")).toBe(3);
    expect(suggestTarget(499, "pages")).toBe(500);
  });

  it("ends with a month, three weeks away at least", () => {
    expect(suggestEnd("2026-12-24")).toBe("2027-01-31");
    expect(suggestEnd("2027-02-03")).toBe("2027-02-28");
    expect(suggestEnd("2027-01-31")).toBe("2027-02-28");
  });

  it("only goes up", () => {
    expect(targetProblem(18, 18, "pages")).toBe("Pick more than the 18 you read now.");
    expect(targetProblem(501, 18, "pages")).toBe("Pick 500 or fewer.");
    expect(targetProblem(Number.NaN, 18, "pages")).not.toBeNull();
    expect(targetProblem(22, 18, "pages")).toBeNull();
  });
});

describe("paceProgress", () => {
  it("compares the past week with where you started and the goal", () => {
    expect(paceProgress(goal, 21, today)).toEqual({ headline: "21 pages a day, up from 18", detail: "Your goal is 22 by January 31.", reached: false, over: false });
    expect(paceProgress(goal, 18, today).headline).toBe("18 pages a day, right where you started");
    expect(paceProgress(goal, 12, today).headline).toBe("12 pages a day this past week. You started at 18.");
    expect(paceProgress({ ...goal, unit: "minutes" }, 25, today)).toMatchObject({ headline: "25 minutes a day, up from 18", detail: "You reached your goal of 22.", reached: true });
  });

  it("asks for a new one once the day has passed", () => {
    expect(paceProgress(goal, 20, "2027-02-02")).toMatchObject({ detail: "Your goal was 22 by January 31. Ready for a new one?", over: true });
  });
});

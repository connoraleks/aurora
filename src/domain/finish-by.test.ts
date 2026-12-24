import { describe, expect, it } from "vitest";
import { dailyAverage, finishByLabel, finishPlan, mergeFinishGoals, planLine } from "./finish-by";
import type { DayActivity } from "./stats";

const today = "2026-12-24";
const paper = { percent: 44, format: "physical" as const, pages: 410, seconds: null };
const day = (date: string, pages: number, minutes = 0): [string, DayActivity] => [date, { date, pages, seconds: 0, listenedPages: 0, percent: 0, minutes }];

describe("finishPlan", () => {
  it("shares what is left over the days left, today and the last day included", () => {
    const plan = finishPlan(paper, "2027-01-10", today, { pages: 21, minutes: 0 });
    // 230 pages over 18 days.
    expect(plan).toMatchObject({ unit: "pages", perDay: 13, perDayText: "13 pages a day", fits: true, paceNote: "You read about 21 pages a day now, so this fits." });
    expect(finishPlan(paper, today, today, null)?.perDayText).toBe("230 pages today");
  });

  it("says when you'd get there at today's pace if the date is too soon", () => {
    const plan = finishPlan(paper, "2026-12-30", today, { pages: 10, minutes: 0 });
    expect(plan).toMatchObject({ perDay: 33, fits: false, paceNote: "You read about 10 pages a day now. At that pace you'd finish by January 15." });
  });

  it("counts minutes for an audiobook and percent when the length isn't known", () => {
    expect(finishPlan({ percent: 50, format: "audiobook", pages: 400, seconds: 36_000 }, "2027-01-02", today, { pages: 5, minutes: 30 })).toMatchObject({
      unit: "minutes",
      perDayText: "30 minutes a day",
      fits: true,
    });
    expect(finishPlan({ percent: 0, format: "audiobook", pages: 400, seconds: null }, "2027-01-02", today, { pages: 5, minutes: 30 })).toMatchObject({ perDayText: "10% a day", fits: null, paceNote: null });
    expect(finishPlan({ percent: 99.8, format: null, pages: 300, seconds: null }, "2027-01-02", today, null)?.perDayText).toBe("1 page a day");
  });

  it("has no plan once the day has passed or the book is done", () => {
    expect(finishPlan(paper, "2026-12-23", today, null)).toBeNull();
    expect(planLine(null, "2026-12-23", today)).toBe("That day has passed. Pick a new one.");
    expect(finishPlan({ ...paper, percent: 100 }, "2027-01-10", today, null)).toBeNull();
  });
});

describe("dailyAverage", () => {
  it("averages the last four weeks, days off included", () => {
    const days = new Map([day("2026-10-01", 900), day("2026-12-01", 280), day("2026-12-24", 280, 56)]);
    expect(dailyAverage(days, today)).toEqual({ pages: 20, minutes: 2 });
  });

  it("averages someone new over the days since they started, a week at least", () => {
    expect(dailyAverage(new Map([day("2026-12-23", 70)]), today).pages).toBe(10);
    expect(dailyAverage(new Map([day("2026-12-11", 140)]), today).pages).toBe(10);
    expect(dailyAverage(new Map(), today)).toEqual({ pages: 0, minutes: 0 });
  });
});

describe("finishByLabel", () => {
  it("names the date, and the club when it is the club's", () => {
    expect(finishByLabel({ finishBy: "2026-12-30", club: null }, today)).toBe("By December 30");
    expect(finishByLabel({ finishBy: "2027-01-14", club: { id: "c", name: "Early Birds" } }, today)).toBe("For Early Birds, January 14");
    expect(finishByLabel({ finishBy: "2027-12-01", club: null }, today)).toBe("By December 1, 2027");
  });
});

describe("mergeFinishGoals", () => {
  it("lists dates soonest first, the reader's own before a club's, for books still on the way", () => {
    const shelf = [
      { id: "a", book_id: "A", status: "reading" },
      { id: "b", book_id: "B", status: "want_to_read" },
      { id: "c", book_id: "C", status: "finished" },
      { id: "d", book_id: "D", status: "reading" },
    ];
    const club = { id: "k", name: "Early Birds" };
    const goals = mergeFinishGoals(
      shelf,
      [{ user_book_id: "a", finish_by: "2027-01-10", remind: true }],
      [
        { book_id: "A", finish_by: "2027-01-02", club },
        { book_id: "B", finish_by: "2027-01-05", club },
        { book_id: "C", finish_by: "2027-01-06", club },
      ],
    );
    expect(goals).toEqual([
      { userBookId: "b", bookId: "B", finishBy: "2027-01-05", remind: false, club },
      { userBookId: "a", bookId: "A", finishBy: "2027-01-10", remind: true, club: null },
    ]);
  });
});

import { addMonths, dayToShow, lastDayOf, monthGrid, type HistoryMonth } from "./history";
import { ask, type SharedCases } from "./shared-cases-ask";
import { dayEffort, describeAmount, describeGoalPace, formatHours, goalCount, readOnDay, shortAmount, yearGoal, type DayActivity, type GoalUnit } from "./stats";
import { fixDayAction, fixDayLong, fixDayShort, fixError, fixNote, showsStreakFix, type FixDay } from "./streak-fix";

// Your stats and your reading history (shared-cases.ts says what these are for).

const day = (counted: Partial<DayActivity>): DayActivity => ({ date: "2026-12-24", pages: 0, seconds: 0, listenedPages: 0, percent: 0, ...counted });

const goals: [GoalUnit, number, number, string][] = [
  ["books", 24, 24, "2026-06-30"],
  ["books", 24, 27, "2026-06-30"],
  ["books", 1, 2, "2026-06-30"],
  ["books", 24, 13, "2026-06-30"],
  ["books", 24, 20, "2026-06-30"],
  ["books", 24, 11, "2026-07-02"],
  ["books", 24, 3, "2026-06-30"],
  ["books", 24, 2, "2026-12-20"],
  ["books", 24, 23, "2026-12-30"],
  ["books", 24, 23, "2026-12-31"],
  ["pages", 50000, 1200, "2026-02-03"],
  ["pages", 5000, 2400, "2026-06-30"],
  ["hours", 100, 1, "2026-03-01"],
  ["hours", 20000, 1, "2026-03-01"],
];

const month = (month: string, today: string, days: string[], asked?: string) => ({ month, today, days, ...(asked && { asked }) });
const states = (...all: FixDay["state"][]): FixDay[] => all.map((state, i) => ({ date: `2026-12-${17 + i}`, state }));

export const STATS_CASES: Record<string, SharedCases> = {
  "stats-day": ask(
    "src/domain/stats.ts",
    [
      day({}),
      day({ pages: 412, listenedPages: 12, percent: 90 }),
      day({ pages: 999 }),
      ...[1000, 1049, 1050, 1149, 1150, 1250, 2000, 12345].map((pages) => day({ pages })),
      day({ seconds: 2700, listenedPages: 31, percent: 8 }),
      day({ seconds: 20, percent: 0.1 }),
      day({ percent: 4.6 }),
      day({ percent: 0.2 }),
      day({ minutes: 25 }),
      day({ minutes: 0 }),
    ],
    (asked) => ({ effort: dayEffort(asked), read: readOnDay(asked), short: shortAmount(asked) }),
  ),
  "stats-amount": ask(
    "src/domain/stats.ts",
    [
      [0, 0],
      [1, 0],
      [1234, 0],
      [0, 29],
      [0, 30],
      [40, 3900],
      [0, 3600],
      [0, 35970],
      [0, 36000],
      [0, 42000],
    ] satisfies [number, number][],
    ([pages, seconds]) => ({ amount: describeAmount({ pages, seconds }), hours: formatHours(seconds) }),
  ),

  "goal-pace": ask("src/domain/stats.ts", goals, ([unit, target, done, today]) => {
    const pace = yearGoal(unit, target, done, today);
    // JSON has no -0.
    const goal = { ...pace, delta: pace.delta + 0 };
    return { goal, count: goalCount(goal), words: describeGoalPace(goal) };
  }),

  "fix-note": ask("src/domain/streak-fix.ts", [0, 1, 4], fixNote),
  "fix-error": ask("src/domain/streak-fix.ts", ["no_fixes_left", "too_old", "not_past", "P0001: too_old", "", "timeout"], fixError),
  "fix-day": ask("src/domain/streak-fix.ts", states("read", "fixed", "missed", "read"), (asked) => ({
    short: fixDayShort(asked.date),
    long: fixDayLong(asked.date),
    says: fixDayAction(asked),
  })),
  "fix-shows": ask(
    "src/domain/streak-fix.ts",
    [
      { days: states("read", "read"), hasActivity: true },
      { days: states("read", "missed"), hasActivity: true },
      { days: states("read", "fixed"), hasActivity: true },
      { days: states("missed", "missed"), hasActivity: false },
      { days: [], hasActivity: true },
    ],
    ({ days, hasActivity }) => showsStreakFix({ days, left: 1 }, hasActivity),
  ),

  "history-grid": ask("src/domain/history.ts", ["2026-12", "2026-02", "2027-02", "2028-02", "2026-06", "2026-03"], monthGrid),
  "history-months": ask(
    "src/domain/history.ts",
    [
      ["2026-12", 1],
      ["2026-01", -1],
      ["2028-02", 0],
      ["2026-05", -17],
    ] satisfies [string, number][],
    ([from, months]) => ({ month: addMonths(from, months), lastDay: lastDayOf(from) }),
  ),
  "history-day": ask(
    "src/domain/history.ts",
    [
      month("2026-12", "2026-12-24", ["2026-12-03"]),
      month("2026-11", "2026-12-24", ["2026-11-03", "2026-11-21"]),
      month("2026-11", "2026-12-24", []),
      month("2026-12", "2026-12-24", [], "2026-12-05"),
      month("2026-12", "2026-12-24", [], "2026-12-25"),
      month("2026-11", "2026-12-24", ["2026-11-03"], "2026-12-05"),
      month("2026-11", "2026-12-24", ["2026-11-03"], "2026-11-31"),
      month("2026-11", "2026-12-24", ["2026-11-03"], "2026-11"),
      month("2026-11", "2026-12-24", ["2026-11-03"], "2026-11-30"),
    ],
    ({ month, today, days, asked }) => dayToShow({ month, today, days: days.map((date) => ({ date })) } as HistoryMonth, asked),
  ),
};

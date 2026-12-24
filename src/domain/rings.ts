import { addDays, dayEffort, readOnDay, type DayActivity, type Streaks } from "./stats";

/** The default daily target, in pages (listening counts as the pages heard; see dayEffort). */
export const DEFAULT_DAILY_GOAL = 20;
export const DAILY_GOAL_MIN = 1;
export const DAILY_GOAL_MAX = 500;
/** What the Today ring counts: pages (listening as the pages heard) or minutes read and listened. */
export type DailyGoalUnit = "pages" | "minutes";
/** The default daily target in minutes, and its limits (the database checks the same). */
export const DEFAULT_DAILY_MINUTES = 30;
export const DAILY_MINUTES_MIN = 1;
export const DAILY_MINUTES_MAX = 1440;

export function isDailyGoalUnit(value: unknown): value is DailyGoalUnit {
  return value === "pages" || value === "minutes";
}
/** Reading days a week that close the week ring, unless the reader chose their own (1 to 7). */
export const DEFAULT_WEEK_DAYS_GOAL = 5;
export const WEEK_DAYS_MIN = 1;
export const WEEK_DAYS_MAX = 7;
/** Streak milestones the streak ring fills toward. */
export const STREAK_MILESTONES = [3, 7, 14, 30, 50, 100, 200, 365, 500, 1000] as const;

export type RingKey = "today" | "week" | "streak";

export interface Ring {
  key: RingKey;
  label: string;
  value: number;
  target: number;
  /** value / target, capped at 1. */
  fraction: number;
  closed: boolean;
  /** Short caption, e.g. "12 of 20 pages" or "12 of 30 min". */
  caption: string;
  /** What the ring counts, for the Today ring: "pages" or "minutes". Days for the others. */
  unit?: DailyGoalUnit;
}

/** The next milestone above a streak (the last one repeats in steps of itself). */
export function nextMilestone(streak: number): number {
  for (const m of STREAK_MILESTONES) if (streak < m) return m;
  const last = STREAK_MILESTONES[STREAK_MILESTONES.length - 1];
  return (Math.floor(streak / last) + 1) * last;
}

function ring(key: RingKey, label: string, value: number, target: number, caption: string): Ring {
  const fraction = target > 0 ? Math.min(1, Math.max(0, value / target)) : 0;
  return { key, label, value, target, fraction, closed: value >= target, caption };
}

/**
 * Three daily rings, like activity rings for reading: today's pages (or minutes, when the
 * reader counts time; `dailyGoal` is then in minutes) against a daily goal,
 * reading days in the last week against the reader's own number of days, and the streak
 * against its next milestone.
 */
export function dailyRings(
  lastSevenDays: readonly DayActivity[],
  today: string,
  streak: Streaks,
  dailyGoal: number = DEFAULT_DAILY_GOAL,
  weekDaysGoal: number = DEFAULT_WEEK_DAYS_GOAL,
  unit: DailyGoalUnit = "pages",
): Ring[] {
  const weekDays = Math.min(WEEK_DAYS_MAX, Math.max(WEEK_DAYS_MIN, Math.round(weekDaysGoal) || DEFAULT_WEEK_DAYS_GOAL));
  const minutes = unit === "minutes";
  const goal = minutes
    ? Math.min(DAILY_MINUTES_MAX, Math.max(DAILY_MINUTES_MIN, Math.round(dailyGoal) || DEFAULT_DAILY_MINUTES))
    : Math.min(DAILY_GOAL_MAX, Math.max(DAILY_GOAL_MIN, Math.round(dailyGoal) || DEFAULT_DAILY_GOAL));
  const byDate = new Map(lastSevenDays.map((d) => [d.date, d]));
  const todayDay = byDate.get(today);
  const todayValue = Math.round(minutes ? (todayDay?.minutes ?? 0) : dayEffort(todayDay));
  let readDays = 0;
  for (let i = 0; i < 7; i++) if (readOnDay(byDate.get(addDays(today, -i)))) readDays++;
  const milestone = nextMilestone(streak.current);
  const todayRing = ring("today", "Today", todayValue, goal, `${Math.min(todayValue, 9999)} of ${goal} ${minutes ? "min" : "pages"}`);
  return [
    { ...todayRing, unit },
    // Past the goal, "6 of 5 days" reads like a mistake: just say how many.
    ring(
      "week",
      "This week",
      readDays,
      weekDays,
      readDays > weekDays ? `${readDays} days` : `${readDays} of ${weekDays} ${weekDays === 1 ? "day" : "days"}`,
    ),
    ring("streak", "Streak", streak.current, milestone, `${streak.current} of ${milestone} days`),
  ];
}

/** The line under today's goal: "8 more pages to go today." */
export function describeToday(ring: Pick<Ring, "value" | "target" | "closed" | "unit">): string {
  if (ring.closed) return "Today's goal is done.";
  const left = ring.target - ring.value;
  const unit = ring.unit === "minutes" ? "minute" : "page";
  return `${left} more ${unit}${left === 1 ? "" : "s"} to go today.`;
}

/** "5 of 5 days this week": the past 7 days, like the week ring. */
export function describeWeek(ring: Pick<Ring, "caption">): string {
  return `${ring.caption} this week`;
}

import { addDays, dayEffort, type DayActivity, type Streaks } from "./stats";

/** The default daily target, in pages (listening counts as the pages heard; see dayEffort). */
export const DEFAULT_DAILY_GOAL = 20;
export const DAILY_GOAL_MIN = 1;
export const DAILY_GOAL_MAX = 500;
/** Reading days a week that close the week ring. */
export const WEEK_DAYS_GOAL = 5;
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
  /** Short caption, e.g. "12 of 20 pages". */
  caption: string;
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
 * Three daily rings, like activity rings for reading: today's pages against a daily goal,
 * reading days in the last week, and the streak against its next milestone.
 */
export function dailyRings(
  lastSevenDays: readonly DayActivity[],
  today: string,
  streak: Streaks,
  dailyGoal: number = DEFAULT_DAILY_GOAL,
): Ring[] {
  const goal = Math.min(DAILY_GOAL_MAX, Math.max(DAILY_GOAL_MIN, Math.round(dailyGoal) || DEFAULT_DAILY_GOAL));
  const byDate = new Map(lastSevenDays.map((d) => [d.date, d]));
  const todayEffort = Math.round(dayEffort(byDate.get(today)));
  let readDays = 0;
  for (let i = 0; i < 7; i++) if (dayEffort(byDate.get(addDays(today, -i))) > 0) readDays++;
  const milestone = nextMilestone(streak.current);
  return [
    ring("today", "Today", todayEffort, goal, `${Math.min(todayEffort, 9999)} of ${goal} pages`),
    // Past the goal, "6 of 5 days" reads like a mistake: just say how many.
    ring(
      "week",
      "This week",
      readDays,
      WEEK_DAYS_GOAL,
      readDays > WEEK_DAYS_GOAL ? `${readDays} days` : `${readDays} of ${WEEK_DAYS_GOAL} days`,
    ),
    ring("streak", "Streak", streak.current, milestone, `${streak.current} of ${milestone} days`),
  ];
}

/**
 * "Read a little more": raise how much you read on an average day, from what you read now to a
 * bit above it, by a day you pick. The iPhone app mirrors the words in
 * ios/Aurora/Domain/PaceGoal.swift and gets the numbers with the reading stats.
 */
import { planAmount, planDate, type DailyAverage } from "./finish-by";
import { addDays, dayEffort, daysBetween, formatCount, type DayActivity } from "./stats";

export type PaceUnit = "pages" | "minutes";

export interface PaceGoal {
  unit: PaceUnit;
  /** What they read on an average day when they set it. */
  from: number;
  target: number;
  /** YYYY-MM-DD */
  endsOn: string;
}

/** Pages and minutes on an average day of one week. */
export interface WeekAverage extends DailyAverage {
  /** The week's last day, YYYY-MM-DD. */
  endsOn: string;
}

export const PACE_MAX: Record<PaceUnit, number> = { pages: 500, minutes: 1440 };

/** The averages of the last four weeks, oldest first; the last one is the seven days up to today. */
export function weekAverages(days: ReadonlyMap<string, DayActivity>, today: string): WeekAverage[] {
  return [3, 2, 1, 0].map((back) => {
    const endsOn = addDays(today, -7 * back);
    const week = Array.from({ length: 7 }, (_, i) => days.get(addDays(endsOn, -i))).filter((d) => d !== undefined);
    const average = (of: (d: DayActivity) => number) => Math.round(week.reduce((n, d) => n + of(d), 0) / 7);
    return { endsOn, pages: average(dayEffort), minutes: average((d) => d.minutes ?? 0) };
  });
}

/** What a new goal counts: the same as the daily goal, unless only the other has been logged lately. */
export function startingUnit(usual: PaceUnit, average: DailyAverage): PaceUnit {
  const other = usual === "pages" ? "minutes" : "pages";
  return average[usual] === 0 && average[other] > 0 ? other : usual;
}

/** A fifth above what they read now, one more at least. */
export function suggestTarget(average: number, unit: PaceUnit): number {
  return Math.min(PACE_MAX[unit], Math.max(average + 1, Math.round(average * 1.2)));
}

/** The end of this month, or of the next when that is less than three weeks away. */
export function suggestEnd(today: string): string {
  const monthEnd = (day: string) => {
    const [y, m] = day.split("-").map(Number);
    return new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10);
  };
  const end = monthEnd(today);
  return daysBetween(today, end) >= 21 ? end : monthEnd(addDays(end, 1));
}

/** Why a target can't be saved, or null when it can. */
export function targetProblem(target: number, from: number, unit: PaceUnit): string | null {
  if (!Number.isInteger(target) || target <= from) return `Pick more than the ${formatCount(from)} you read now.`;
  return target > PACE_MAX[unit] ? `Pick ${formatCount(PACE_MAX[unit])} or fewer.` : null;
}

export interface PaceProgress {
  /** "21 pages a day, up from 18" */
  headline: string;
  /** "Your goal is 22 by January 31." */
  detail: string;
  reached: boolean;
  /** The day has passed: time for a new one. */
  over: boolean;
}

/** How it's going: the last seven days' average against where they started and the goal. */
export function paceProgress(goal: PaceGoal, now: number, today: string): PaceProgress {
  const amount = `${planAmount(now, goal.unit)} a day`;
  const headline =
    now > goal.from
      ? `${amount}, up from ${formatCount(goal.from)}`
      : now === goal.from
        ? `${amount}, right where you started`
        : `${amount} this past week. You started at ${formatCount(goal.from)}.`;
  const reached = now >= goal.target;
  const over = goal.endsOn < today;
  const target = formatCount(goal.target);
  const by = planDate(goal.endsOn, today);
  return {
    headline,
    reached,
    over,
    detail: reached ? `You reached your goal of ${target}.` : over ? `Your goal was ${target} by ${by}. Ready for a new one?` : `Your goal is ${target} by ${by}.`,
  };
}

/** "Dec 10", or "Now" for the week up to today. */
export function weekLabel(endsOn: string, today: string): string {
  if (endsOn >= today) return "Now";
  return new Date(`${endsOn}T00:00:00Z`).toLocaleDateString("en-US", { timeZone: "UTC", month: "short", day: "numeric" });
}

/**
 * "Finish a book by a date": what that takes a day, and whether it fits how much you read now.
 * The iPhone app mirrors this in ios/Aurora/Domain/FinishPlan.swift, and the reminder in
 * supabase/migrations/20270316000200_finish_by.sql does the same sum.
 */
import type { ReadingFormat } from "./progress";
import { addDays, dayEffort, daysBetween, formatCount, type DayActivity } from "./stats";

export type PlanUnit = "pages" | "minutes" | "percent";

/** What the reader gets through on an average day lately. */
export interface DailyAverage {
  pages: number;
  minutes: number;
}

/** A book with a day to finish it by, set by the reader or taken from a club's schedule. */
export interface FinishGoal {
  userBookId: string;
  bookId: string;
  /** YYYY-MM-DD */
  finishBy: string;
  remind: boolean;
  /** The club whose date this is; null for the reader's own date. */
  club: { id: string; name: string } | null;
}

export interface PlanCopy {
  percent: number;
  format: ReadingFormat | null;
  pages: number | null;
  seconds: number | null;
}

export interface FinishPlan {
  unit: PlanUnit;
  /** Per day, from today to the last day, both included. */
  perDay: number;
  /** "14 pages a day"; on the last day "230 pages today". */
  perDayText: string;
  /** Whether what they read now is enough. Null when there is nothing to compare with. */
  fits: boolean | null;
  /** "You read about 21 a day now, so this fits." */
  paceNote: string | null;
}

/** The days the average looks back over. */
export const AVERAGE_DAYS = 28;

/**
 * Pages (listening counts as the pages heard) and minutes on an average day of the last four
 * weeks. Someone new is averaged over the days since they started, a week at least.
 */
export function dailyAverage(days: ReadonlyMap<string, DayActivity>, today: string): DailyAverage {
  const from = addDays(today, 1 - AVERAGE_DAYS);
  const all = [...days.values()].filter((d) => d.date <= today && dayEffort(d) + (d.minutes ?? 0) > 0);
  if (all.length === 0) return { pages: 0, minutes: 0 };
  const first = all.reduce((min, d) => (d.date < min ? d.date : min), today);
  const span = first <= from ? AVERAGE_DAYS : Math.max(7, daysBetween(first, today) + 1);
  const recent = all.filter((d) => d.date >= from);
  const sum = (of: (d: DayActivity) => number) => Math.round(recent.reduce((n, d) => n + of(d), 0) / span);
  return { pages: sum(dayEffort), minutes: sum((d) => d.minutes ?? 0) };
}

/** "January 10", with the year only when it is far enough off to wonder which one. */
export function planDate(date: string, today: string): string {
  return new Date(`${date}T00:00:00Z`).toLocaleDateString("en-US", {
    timeZone: "UTC",
    month: "long",
    day: "numeric",
    ...(Math.abs(daysBetween(today, date)) < 300 ? {} : { year: "numeric" }),
  });
}

/** "14 pages", "1 minute", "3%". */
export function planAmount(count: number, unit: PlanUnit): string {
  if (unit === "percent") return `${count}%`;
  const name = unit === "pages" ? "page" : "minute";
  return `${formatCount(count)} ${name}${count === 1 ? "" : "s"}`;
}

/** What finishing by `finishBy` takes. Null once the day has passed or the book is done. */
export function finishPlan(copy: PlanCopy, finishBy: string, today: string, average: DailyAverage | null): FinishPlan | null {
  const share = (100 - copy.percent) / 100;
  if (share <= 0 || finishBy < today) return null;
  const audio = copy.format === "audiobook";
  const unit: PlanUnit = audio ? (copy.seconds ? "minutes" : "percent") : copy.pages ? "pages" : "percent";
  const left =
    unit === "pages" ? Math.max(1, Math.round(share * copy.pages!)) : unit === "minutes" ? (share * copy.seconds!) / 60 : share * 100;
  const daysLeft = daysBetween(today, finishBy) + 1;
  // Less a hair, so 28 pages over 2 days that comes out as 14.000000001 stays 14.
  const perDay = Math.max(1, Math.ceil(left / daysLeft - 1e-9));
  const now = unit === "percent" ? 0 : (average?.[unit] ?? 0);
  const fits = now > 0 ? now >= perDay : null;
  return {
    unit,
    perDay,
    perDayText: `${planAmount(perDay, unit)} ${daysLeft === 1 ? "today" : "a day"}`,
    fits,
    paceNote:
      fits === null
        ? null
        : fits
          ? `You read about ${planAmount(now, unit)} a day now, so this fits.`
          : `You read about ${planAmount(now, unit)} a day now. At that pace you'd finish by ${planDate(addDays(today, Math.ceil(left / now) - 1), today)}.`,
  };
}

/** The line under a book on the Goals page: "14 pages a day gets you there". */
export function planLine(plan: FinishPlan | null, finishBy: string, today: string): string {
  if (plan) return `${plan.perDayText} gets you there`;
  return finishBy < today ? "That day has passed. Pick a new one." : "Finished";
}

/** "By January 10", or "For Early Birds, January 14" when the date is a club's. */
export function finishByLabel(goal: Pick<FinishGoal, "finishBy" | "club">, today: string): string {
  const date = planDate(goal.finishBy, today);
  return goal.club ? `For ${goal.club.name}, ${date}` : `By ${date}`;
}

/** The latest day a plan can end on: a year out is plenty for one book. */
export function latestFinishBy(today: string): string {
  return addDays(today, 366);
}

/**
 * The books with a day to finish them by, soonest first: the reader's own dates, and for a book
 * without one, the date their club set. Only books still on the way (reading or want to read).
 */
export function mergeFinishGoals(
  shelf: readonly { id: string; book_id: string; status: string }[],
  own: readonly { user_book_id: string; finish_by: string; remind: boolean }[],
  clubs: readonly { book_id: string; finish_by: string; club: { id: string; name: string } }[],
): FinishGoal[] {
  const mine = new Map(own.map((g) => [g.user_book_id, g]));
  const goals: FinishGoal[] = [];
  for (const entry of shelf) {
    if (entry.status !== "reading" && entry.status !== "want_to_read") continue;
    const goal = mine.get(entry.id);
    if (goal) {
      goals.push({ userBookId: entry.id, bookId: entry.book_id, finishBy: goal.finish_by, remind: goal.remind, club: null });
      continue;
    }
    const club = clubs.filter((c) => c.book_id === entry.book_id).sort((a, b) => a.finish_by.localeCompare(b.finish_by))[0];
    if (club) goals.push({ userBookId: entry.id, bookId: entry.book_id, finishBy: club.finish_by, remind: false, club: club.club });
  }
  return goals.sort((a, b) => a.finishBy.localeCompare(b.finishBy));
}

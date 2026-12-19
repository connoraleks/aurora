/**
 * Fixing a missed streak day: a reader who read but forgot to log marks a day from the past
 * week as read. A fixed day keeps a streak going and counts for nothing else (no pages, no
 * reading days, rings, league or duels). Limits match public.fix_streak_day in
 * 20270305000100_private_books_streak_fixes.sql; ios/Aurora/Domain/StreakFix.swift says the same.
 */

import { addDays, daysBetween } from "./stats";

/** How many days back a day can be fixed (yesterday is 1). */
export const FIX_DAYS_BACK = 7;
/** How many fixed days any 30 days may hold. */
export const FIXES_PER_30_DAYS = 4;

export type FixDayState = "read" | "fixed" | "missed";

export interface FixDay {
  /** YYYY-MM-DD in the reader's time zone. */
  date: string;
  state: FixDayState;
}

export interface StreakFix {
  /** The past week, oldest first, ending yesterday. */
  days: FixDay[];
  /** Fixes still free over the next 30 days. */
  left: number;
}

/** Fixed days counted against the cap: those in the 30 days up to and including today. */
export function fixesLeft(fixed: Iterable<string>, today: string): number {
  let used = 0;
  for (const d of fixed) {
    const back = daysBetween(d, today);
    if (back >= 0 && back < 30) used++;
  }
  return Math.max(0, FIXES_PER_30_DAYS - used);
}

/** The week before today, each day read (logged), fixed or missed. */
export function streakFix(activeDays: ReadonlySet<string> | ReadonlyMap<string, unknown>, fixed: ReadonlySet<string>, today: string): StreakFix {
  const days: FixDay[] = [];
  for (let back = FIX_DAYS_BACK; back >= 1; back--) {
    const date = addDays(today, -back);
    days.push({ date, state: activeDays.has(date) ? "read" : fixed.has(date) ? "fixed" : "missed" });
  }
  return { days, left: fixesLeft(fixed, today) };
}

/** Whether a day may be fixed now: in the past week and not already read or fixed, with a fix left. */
export function canFix(fix: StreakFix, date: string): boolean {
  return fix.left > 0 && fix.days.some((d) => d.date === date && d.state === "missed");
}

/** The line under the week: what a fix does and how many are left. */
export function fixNote(left: number): string {
  const count = left === 0 ? "No fixes left for now" : `${left} ${left === 1 ? "fix" : "fixes"} left`;
  return `Read but forgot to log? Mark the day and your streak keeps going. It adds no pages. ${count} (up to ${FIXES_PER_30_DAYS} in any 30 days).`;
}

/** What the server's refusal means, in words. */
export function fixError(message: string | undefined): string {
  if (message?.includes("no_fixes_left")) return `You can fix up to ${FIXES_PER_30_DAYS} days in any 30.`;
  if (message?.includes("too_old")) return "You can fix a day from the past week.";
  if (message?.includes("not_past")) return "Pick a day before today.";
  return "Couldn't fix that day. Try again.";
}

const WEEKDAYS = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"];
const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];

/** "Mon 14": a day's chip. */
export function fixDayShort(date: string): string {
  const d = new Date(`${date}T00:00:00Z`);
  return `${WEEKDAYS[d.getUTCDay()].slice(0, 3)} ${d.getUTCDate()}`;
}

/** "Monday, December 14": the same day for screen readers. */
export function fixDayLong(date: string): string {
  const d = new Date(`${date}T00:00:00Z`);
  return `${WEEKDAYS[d.getUTCDay()]}, ${MONTHS[d.getUTCMonth()]} ${d.getUTCDate()}`;
}

/** What a day's chip says and does, read aloud. */
export function fixDayAction(day: FixDay): string {
  const when = fixDayLong(day.date);
  if (day.state === "read") return `${when}: read`;
  if (day.state === "fixed") return `${when}: fixed. Undo`;
  return `${when}: missed. Mark as read`;
}

/** Worth showing: a day of the past week is missed or fixed, and the reader has read before. */
export function showsStreakFix(fix: StreakFix, hasActivity: boolean): boolean {
  return hasActivity && fix.days.some((d) => d.state !== "read");
}

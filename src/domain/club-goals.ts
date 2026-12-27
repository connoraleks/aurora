import { formatCount } from "./words";
/**
 * Club reading goals: a club aims at one number for a year, in books or pages, and every
 * member's reading adds to it. Counting lives in the database
 * (supabase/migrations/20270206000700_club_goals.sql); this file says how a goal reads.
 * The iPhone app mirrors it in ios/Aurora/Clubs/ClubGoal.swift.
 */

export type ClubGoalKind = "books" | "pages";

/** One row of public.club_goal(). `target` is null when no goal is set for that year. */
export interface ClubGoalRow {
  year: number;
  kind: ClubGoalKind | null;
  target: number | null;
  progress: number;
  members: number;
  contributors: number;
  my_amount: number | null;
  completed_at: string | null;
  can_edit: boolean;
  leaders: { user_id: string; amount: number }[];
}

/** One of your clubs and its goal, for a list of them. */
export interface ClubWithGoal {
  id: string;
  name: string;
  goal: ClubGoalRow | null;
}

/** The universal link an App Store event or a share points at: it opens your club's goal. */
export const CLUB_GOAL_PATH = "/goal";
/** A club's goal screen, on the year it is about now or on the one named (a notification names its year). */
export const clubGoalPath = (clubId: string, year?: number | null) => `/clubs/${clubId}/goal${year ? `?year=${year}` : ""}`;

/** `?year=` on a goal screen's address, or null when it isn't a year a goal can have. */
export function clubGoalYearParam(value: string | string[] | undefined): number | null {
  const year = typeof value === "string" && /^\d{4}$/.test(value) ? Number(value) : 0;
  return year >= 2000 && year <= 2100 ? year : null;
}

/**
 * In December, the year a club can plan ahead for: its goal screen offers it under this year's
 * goal. Null the rest of the year. UTC, like app.club_goal_year in the database.
 */
export function nextClubGoalYear(now: Date = new Date()): number | null {
  return now.getUTCMonth() === 11 ? now.getUTCFullYear() + 1 : null;
}

export const CLUB_GOAL_LIMITS: Record<ClubGoalKind, { min: number; max: number }> = {
  books: { min: 1, max: 5000 },
  pages: { min: 100, max: 5_000_000 },
};

export const CLUB_GOAL_RULES =
  "Every member's reading counts, in any format: books finished that year, or pages read (up to 400 from one book a day, imported history left out). Members who keep their reading to friends or to themselves aren't counted.";

const unit = (kind: ClubGoalKind, count: number) => (kind === "books" ? (count === 1 ? "book" : "books") : count === 1 ? "page" : "pages");

/** A starting point for the form: a book a month each, or the monthly quest's 300 pages each. */
export function suggestedClubTarget(kind: ClubGoalKind, members: number): number {
  const people = Math.max(1, members);
  return kind === "books" ? Math.max(12, people * 12) : Math.max(1000, Math.round((people * 3600) / 500) * 500);
}

/** "60 books together in 2027". */
export function clubGoalTitle(goal: { kind: ClubGoalKind; target: number; year: number }): string {
  return `${formatCount(goal.target)} ${unit(goal.kind, goal.target)} together in ${goal.year}`;
}

/** "18 of 60 books". */
export function clubGoalProgress(goal: { kind: ClubGoalKind; target: number; progress: number }): string {
  return `${formatCount(goal.progress)} of ${formatCount(goal.target)} ${unit(goal.kind, goal.target)}`;
}

/** Next year's goal in one line, under this year's: "2027 goal: 60 books", or when it starts. */
export function clubGoalAhead(goal: { kind: ClubGoalKind | null; target: number | null; year: number }): string {
  return goal.kind && goal.target ? `${goal.year} goal: ${formatCount(goal.target)} ${unit(goal.kind, goal.target)}` : `${goal.year} starts January 1`;
}

/** "4 books from you", "1,200 pages from you". */
export function clubGoalMine(kind: ClubGoalKind, amount: number): string {
  return `${formatCount(amount)} ${unit(kind, amount)} from you`;
}

export function clubGoalFraction(goal: { target: number; progress: number }): number {
  return goal.target > 0 ? Math.max(0, Math.min(1, goal.progress / goal.target)) : 0;
}

function isLeap(year: number) {
  return (year % 4 === 0 && year % 100 !== 0) || year % 400 === 0;
}

function dayOfYear(day: string): number {
  const [y, m, d] = day.split("-").map(Number);
  return Math.round((Date.UTC(y, m - 1, d) - Date.UTC(y, 0, 1)) / 86_400_000) + 1;
}

export type ClubGoalStatus = "upcoming" | "done" | "ahead" | "on_track" | "behind" | "over";

/**
 * How the goal is going on `today` (YYYY-MM-DD in the reader's zone): against an even pace
 * through the year, like a personal goal.
 */
export function clubGoalPace(
  goal: { kind: ClubGoalKind; target: number; progress: number; year: number },
  today: string,
): { status: ClubGoalStatus; line: string } {
  const year = Number(today.slice(0, 4));
  const { kind, target, progress } = goal;
  if (progress >= target) {
    const over = progress - target;
    return { status: "done", line: over > 0 ? `Goal reached, ${formatCount(over)} ${unit(kind, over)} over.` : "Goal reached!" };
  }
  if (year < goal.year) return { status: "upcoming", line: `Starts January 1. Everything members read in ${goal.year} counts.` };
  const left = target - progress;
  if (year > goal.year) return { status: "over", line: `The year ended ${formatCount(left)} ${unit(kind, left)} short.` };

  const days = isLeap(year) ? 366 : 365;
  const doy = dayOfYear(today);
  const expected = (target * doy) / days;
  const raw = progress - expected;
  // Pages swing by hundreds in a day, so say "ahead" or "behind" only past a real margin.
  const margin = kind === "books" ? 1 : Math.max(50, target / 100);
  const monthsLeft = Math.max(0.25, ((days - doy + 1) / days) * 12);
  const perMonth = left / monthsLeft;
  const perMonthText = kind === "books" ? (Math.round(perMonth * 10) / 10).toLocaleString("en-US") : formatCount(Math.ceil(perMonth / 10) * 10);
  if (raw >= margin) {
    const ahead = kind === "books" ? Math.floor(raw) : Math.round(raw);
    return { status: "ahead", line: `${formatCount(ahead)} ${unit(kind, ahead)} ahead of pace` };
  }
  if (raw <= -margin) {
    const behind = kind === "books" ? Math.ceil(-raw) : Math.round(-raw);
    if (perMonth >= left) {
      const daysLeft = days - doy;
      return { status: "behind", line: `${formatCount(left)} to go, ${daysLeft === 0 ? "last day of the year" : `${daysLeft} ${daysLeft === 1 ? "day" : "days"} left`}.` };
    }
    return { status: "behind", line: `${formatCount(behind)} ${unit(kind, behind)} behind pace. About ${perMonthText} a month gets you there.` };
  }
  return { status: "on_track", line: `Right on track. About ${perMonthText} ${unit(kind, 2)} a month keeps it there.` };
}

/** The line people see before a goal is set. */
export function clubGoalPrompt(year: number, canEdit: boolean): string {
  return canEdit
    ? `Pick a number of books or pages for ${year} and everyone's reading adds to it.`
    : `Your club hasn't set a ${year} goal yet. The owner or an admin can set one.`;
}

/**
 * The landing page's seasonal line: from December 1 through January 31 it invites clubs to
 * set the coming (or new) year's goal. Null the rest of the year.
 */
export function clubGoalSeason(now: Date = new Date()): { year: number; line: string } | null {
  const month = now.getUTCMonth();
  if (month !== 11 && month !== 0) return null;
  const year = month === 11 ? now.getUTCFullYear() + 1 : now.getUTCFullYear();
  return {
    year,
    line:
      month === 11
        ? `New for January: set a ${year} reading goal with your club. Everyone's reading counts toward it, in any format.`
        : `This January: set a ${year} reading goal with your club. Everyone's reading counts toward it, in any format.`,
  };
}

/**
 * The words on the club's page: one line under the current book saying where you stand, and a
 * status short enough for a tile on each way into the club (Chat, Vote, Library, Meetings,
 * Wishlists, Polls). The room itself is in club-room.ts. Pure, so both the website and
 * the iPhone app (ios/Aurora/Domain/ClubHub.swift) say exactly the same thing.
 */

import { dayKey, shortDay } from "./days";
import { planDate } from "./finish-by";
import { wholePercent } from "./progress";
import { daysBetween } from "./stats";
import { counted } from "./words";

export interface StandingRow {
  user_id: string;
  progress_percent: number;
}

const pct = wholePercent;

/**
 * "You're at 42% · Ana leads at 71%". Percents round down, as everywhere. `nameOf` gives a
 * member's display name.
 */
export function clubStanding(
  rows: readonly StandingRow[],
  viewerId: string | null,
  nameOf: (id: string) => string,
): string {
  if (rows.length === 0) return "Nobody has logged progress yet";
  const sorted = [...rows].sort((a, b) => b.progress_percent - a.progress_percent);
  const leader = sorted[0];
  const mine = viewerId ? rows.find((r) => r.user_id === viewerId) : undefined;
  const leaderDone = pct(leader.progress_percent) >= 100;
  const leaderPart = leaderDone
    ? `${nameOf(leader.user_id)} has finished`
    : `${nameOf(leader.user_id)} leads at ${pct(leader.progress_percent)}%`;
  if (!mine) return leaderPart;
  const minePct = pct(mine.progress_percent);
  const minePart = minePct >= 100 ? "You've finished" : `You're at ${minePct}%`;
  // You lead (or tie the lead): no second name needed.
  if (mine.user_id === leader.user_id || minePct >= pct(leader.progress_percent)) {
    return rows.length > 1 && minePct < 100 ? `You're in the lead at ${minePct}%` : minePart;
  }
  return `${minePart} · ${leaderPart}`;
}

/**
 * "Reading since December 19 · 8 days", under the book a club is reading: the day it started,
 * where the viewer is, and how long ago that was in the roundest unit that still says something.
 */
export function readingSince(startedAt: string | null, today: string, timeZone: string): string | null {
  if (!startedAt) return null;
  const day = dayKey(startedAt, timeZone);
  const days = daysBetween(day, today);
  if (days <= 0) return "Started today";
  const long =
    days < 14
      ? counted(days, "day")
      : days < 61
        ? counted(Math.floor(days / 7), "week")
        : days < 365
          ? counted(Math.floor(days / 30.4375), "month")
          : counted(Math.floor(days / 365.25) || 1, "year");
  return `Reading since ${planDate(day, today)} · ${long}`;
}

const daysOff = (left: number) => (left === 0 ? "today" : left > 0 ? `${counted(left, "day")} left` : `${counted(-left, "day")} ago`);

/**
 * The "Finish by" line under the current book: the day the club aims to be done, and how far
 * off it is. A club that never meets can run on this and its comments alone.
 */
export function finishByStatus(finishBy: string | null, today: string): string {
  return finishBy ? `${planDate(finishBy, today)} · ${daysOff(daysBetween(today, finishBy))}` : "No date set";
}

/** The same beside the book's name in the club's room: "by Jan 1 · 5 days left". Null with no date. */
export function finishByShort(finishBy: string | null, today: string): string | null {
  return finishBy ? `by ${shortDay(finishBy)} · ${daysOff(daysBetween(today, finishBy))}` : null;
}

/** Where the date picker starts for a club that has no date yet, or one that has passed. */
export const CLUB_FINISH_DAYS = 28;

/** A club's open round, with the reader's part in it. */
export interface OpenRound {
  status: string;
  /** Their ballots in it: one, or none yet. */
  ballots: unknown[];
  /** The books they put forward themselves (`from_overlap` ones came from the wishlists). */
  nominations: { from_overlap: boolean }[];
}

/** The Vote tile. `yourTurn`: you haven't voted, or put a book forward, yet, so the tile has a badge. */
export function voteStatus(round: OpenRound | null): { line: string; yourTurn: boolean } {
  if (!round) return { line: "None open", yourTurn: false };
  if (round.status === "voting") return { line: "Voting is open", yourTurn: round.ballots.length === 0 };
  return { line: "Nominations open", yourTurn: round.nominations.every((n) => n.from_overlap) };
}

export function pollsStatus(openPolls: number): string {
  return openPolls > 0 ? `${openPolls} open` : "None open";
}

/** The Chat tile, first of them: the last thing said, or an invitation to start. */
export function chatStatus(last: string | null): string {
  return last ?? "Say hello";
}

/** The Library tile: how many free books everyone can open. */
export function libraryStatus(count: number): string {
  return count > 0 ? counted(count, "free book") : "Free books";
}

/** The Reports row, there for admins while a report is open. */
export function reportsStatus(open: number): string {
  return `${open} ${open === 1 ? "report" : "reports"} to look at`;
}

export function wishlistStatus(overlapCount: number, lists: number): string {
  if (overlapCount > 0) return `${overlapCount} in common`;
  // Nothing in common yet, but the page still shows what everyone wants to read.
  return lists > 0 ? counted(lists, "list") : "Bring yours";
}

/** The Meetings tile: the next one's day ("Jan 4"), or none. */
export function meetingsStatus(next: { starts_at: string; timezone: string } | null | undefined): string {
  return next ? shortDay(dayKey(next.starts_at, next.timezone)) : "None yet";
}

/** The line to the club's Books page: the next pick and how many the club has finished. `finished` counts up to `limit`. */
export function booksStatus(upNextTitle: string | null, finished: number, limit = 200): string {
  const parts: string[] = [];
  if (upNextTitle) parts.push(`Up next: ${upNextTitle}`);
  if (finished > 0) parts.push(`${finished >= limit ? `${limit}+` : finished} finished`);
  return parts.length ? parts.join(" · ") : "Up next and past books";
}

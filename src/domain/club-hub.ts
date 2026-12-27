/**
 * The words on the club page's hub (Connor's pick, 2026-12-19): one line under the current
 * book saying where you stand, and a short status on each row of the list under "This week"
 * (Club library, Next book vote, Polls, Wishlists, Meetings, Books, People). Pure, so both the website and
 * the iPhone app (ios/Aurora/Domain/ClubHub.swift) say exactly the same thing.
 */

import { dayKey } from "./days";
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

/**
 * The "Finish by" line under the current book: the day the club aims to be done, and how far
 * off it is. A club that never meets can run on this and its comments alone.
 */
export function finishByStatus(finishBy: string | null, today: string): string {
  if (!finishBy) return "No date set";
  const left = daysBetween(today, finishBy);
  const when =
    left === 0 ? "today" : left > 0 ? `${left} ${left === 1 ? "day" : "days"} left` : `${-left} ${left === -1 ? "day" : "days"} ago`;
  return `${planDate(finishBy, today)} · ${when}`;
}

/** Where the date picker starts for a club that has no date yet, or one that has passed. */
export const CLUB_FINISH_DAYS = 28;

/** What the club page says when no meeting is coming up. */
export function noMeetingLine(isAdmin: boolean): string {
  return isAdmin ? "Nothing scheduled. Optional." : "Nothing scheduled yet.";
}

export interface RoundLike {
  title: string;
  status: string;
}

/**
 * The vote row: what the open round is doing, and the word on its badge (none when closed).
 * With no round open but wishlists in, the page shows what the club could vote on.
 */
export function voteStatus(round: RoundLike | null | undefined, lists = 0): { line: string; badge: string | null } {
  if (!round) return { line: lists > 0 ? "No round open: see what the club wants" : "No round open", badge: null };
  if (round.status === "voting") return { line: `${round.title}: voting open`, badge: "Vote" };
  return { line: `${round.title}: nominations open`, badge: "Nominate" };
}

export function pollsStatus(openPolls: number): string {
  if (openPolls <= 0) return "Ask the club a question";
  return `${openPolls} open ${openPolls === 1 ? "poll" : "polls"}`;
}

/** The Chat row, first in the list: the last thing said, or an invitation to start. */
export function chatStatus(last: string | null): string {
  return last ?? "Say hello to the club";
}

/** The Club library row: how many free books everyone can open, and the latest one. `by` is "You" or a name, null when its reader left. */
export function libraryStatus(count: number, latest: { title: string; by: string | null } | null): string {
  if (count <= 0) return "Free books everyone can open";
  const books = `${count} free ${count === 1 ? "book" : "books"}`;
  if (!latest) return books;
  return latest.by ? `${books} · ${latest.by} added ${latest.title}` : `${books} · Latest: ${latest.title}`;
}

/** The Reports row, there for admins while a report is open. */
export function reportsStatus(open: number): string {
  return `${open} ${open === 1 ? "report" : "reports"} to look at`;
}

export function wishlistStatus(overlapCount: number, topTitle: string | null, lists: number): string {
  if (overlapCount > 0) {
    return `${overlapCount} ${overlapCount === 1 ? "book" : "books"} on 2+ lists${topTitle ? `, top: ${topTitle}` : ""}`;
  }
  if (lists <= 0) return "Bring your wishlist to find shared picks";
  // Nothing in common yet, but the page still shows what everyone wants to read.
  return lists === 1 ? "1 list brought" : `${lists} lists: see what everyone wants to read`;
}

/** `shown` is how many upcoming meetings were loaded; the club page loads three at most. */
export function meetingsStatus(shown: number, limit = 3): string {
  if (shown <= 0) return "Nothing scheduled";
  if (shown >= limit) return `${limit} or more coming up`;
  return `${shown} coming up`;
}

/** The Books row: the next pick and how many the club has finished. `finished` counts up to `limit`. */
export function booksStatus(upNextTitle: string | null, finished: number, limit = 20): string {
  const parts: string[] = [];
  if (upNextTitle) parts.push(`Up next: ${upNextTitle}`);
  if (finished > 0) parts.push(`${finished >= limit ? `${limit}+` : finished} finished`);
  return parts.length ? parts.join(" · ") : "Up next and past books";
}

export interface WeekRow {
  user_id: string;
  days_this_week: number;
}

/** The People row: members, and who read the most days this week (rows already ranked). */
export function peopleStatus(
  members: number,
  ranked: readonly WeekRow[],
  viewerId: string | null,
  nameOf: (id: string) => string,
): string {
  const count = `${members} ${members === 1 ? "member" : "members"}`;
  const top = ranked[0];
  if (!top || top.days_this_week <= 0 || members < 2) return count;
  // A tie for the most days names nobody.
  if (ranked[1] && ranked[1].days_this_week === top.days_this_week) return count;
  return `${count} · ${top.user_id === viewerId ? "You lead" : `${nameOf(top.user_id)} leads`} this week`;
}

/**
 * Words for the club cards on the Clubs list: what the club is reading, where you and the club
 * are, what's new. Pure TypeScript, mirrored by ClubCardCopy in the iPhone app.
 */

import { dayKey, formatDay, shortDay } from "./days";
import { amountPercent, percentText } from "./progress";

export interface ClubCard {
  clubId: string;
  clubBookId: string | null;
  bookId: string | null;
  bookTitle: string | null;
  bookAuthors: string[];
  coverUrl: string | null;
  /** Null when the current read isn't in your library yet. */
  myPercent: number | null;
  /** Across members whose reading you can see, you included. Null when nobody has started. */
  averagePercent: number | null;
  readers: number;
  newComments: number;
  meeting: { id: string; title: string; startsAt: string; timeZone: string } | null;
  round: { id: string; status: "nominating" | "voting"; nominations: number } | null;
}

/** How many clubs get a full card on Home before "See all". Same on the iPhone (HomeLayout.clubCards). */
export const HOME_CLUB_CARDS = 3;

export function newCommentsLabel(n: number): string {
  if (n <= 0) return "No new comments";
  return `${n} new ${n === 1 ? "comment" : "comments"}`;
}

export function myProgressLabel(percent: number | null): string {
  if (percent == null) return "You haven't started";
  if (percent >= 100) return "You finished";
  return `You ${percentText(percent)}`;
}

export function clubProgressLabel(average: number | null, readers: number): string | null {
  if (average == null || readers === 0) return null;
  return `Club average ${amountPercent(average)}%`;
}

/** "Voting is open: 3 nominations" or "Taking nominations: 2 so far". */
export function roundLine(round: NonNullable<ClubCard["round"]>): string {
  const n = round.nominations;
  if (round.status === "voting") return `Voting is open: ${n} ${n === 1 ? "nomination" : "nominations"}`;
  return n === 0 ? "Taking nominations for the next book" : `Taking nominations: ${n} so far`;
}

export function roundAction(round: NonNullable<ClubCard["round"]>): string {
  return round.status === "voting" ? "Vote" : "Nominate";
}

export interface ClubMenuLink {
  label: string;
  href: string;
}

/**
 * Where a club's card can take you when you hold it or right-click it: the card's own words,
 * so what you can see on it you can go to. Same choices in the same order as ClubMenu in the
 * iPhone app.
 */
export function clubMenuLinks(clubId: string, card: ClubCard | undefined): ClubMenuLink[] {
  const club = `/clubs/${clubId}`;
  const links: ClubMenuLink[] = [{ label: "View club", href: club }];
  if (card?.bookId) links.push({ label: "View book", href: `/books/${card.bookId}` });
  if (card?.clubBookId) links.push({ label: "Discussion", href: `${club}/books/${card.clubBookId}` });
  if (card?.round) links.push({ label: roundAction(card.round), href: `${club}/vote` });
  if (card?.meeting) links.push({ label: "Next meeting", href: `${club}/meetings/${card.meeting.id}` });
  return links;
}

/** What you can do about the club's book from its card: log it, or start it when it isn't in your library. */
export function clubMenuReading(card: ClubCard | undefined): "log" | "start" | null {
  if (!card?.bookId) return null;
  if (card.myPercent == null) return "start";
  return card.myPercent >= 100 ? null : "log";
}

/**
 * The club to show on the card of the book you're reading: one that is on it now. With several,
 * the one that meets first, then the one with the most readers. ClubCardCopy.reading on the iPhone.
 */
export function clubReading(bookId: string, cards: Iterable<ClubCard>): ClubCard | null {
  const meets = (c: ClubCard) => (c.meeting ? Date.parse(c.meeting.startsAt) : Number.MAX_SAFE_INTEGER);
  const [first] = [...cards]
    .filter((c) => c.bookId === bookId && c.clubBookId)
    .sort((a, b) => meets(a) - meets(b) || b.readers - a.readers || a.clubId.localeCompare(b.clubId));
  return first ?? null;
}

/**
 * The line under the club's faces on that card: its next meeting, or the day it wants to be done
 * by, or just which club it is. A club without meetings is a club like any other, so a missing one
 * is never mentioned. ClubCardCopy.bookCardLine on the iPhone.
 */
export function bookCardClubLine({
  clubName,
  meetingAt,
  finishBy,
  today,
  timeZone,
}: {
  clubName: string;
  meetingAt: string | null;
  finishBy: string | null;
  today: string;
  timeZone: string;
}): string {
  if (meetingAt) {
    return `Your club meets ${formatDay(dayKey(meetingAt, timeZone), { weekday: "short", month: "short", day: "numeric" })}`;
  }
  if (finishBy && finishBy >= today) return `Your club finishes by ${shortDay(finishBy)}`;
  return `With ${clubName}`;
}

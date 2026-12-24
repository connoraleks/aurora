/**
 * Words for the club cards on the Clubs list: what the club is reading, where you and the club
 * are, what's new. Pure TypeScript, mirrored by ClubCardCopy in the iPhone app.
 */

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

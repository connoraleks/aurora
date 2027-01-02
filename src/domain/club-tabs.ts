/**
 * A club's page in three tabs under one header (Connor's pick, 2027-01-01): Reading is the book
 * and what waits for you, Shelf what the club read together, Members who is in it. The header has
 * the club's books across it, as a profile has its reader's (CoverBanner). Pure. Mirrored on
 * iPhone in ios/Aurora/Domain/ClubTabs.swift.
 */

import { booksStatus } from "./club-hub";
import { MONTHS, type ReadWhen } from "./club-past-books";
import { titleKey } from "./covers";
import { BANNER_MAX, BANNER_MIN } from "./favorite-books";
import type { SpaceBook } from "./profile-space";
import type { BoardRow } from "./race";
import { counted } from "./words";

export const CLUB_TABS = [
  { id: "reading", label: "Reading" },
  { id: "shelf", label: "Shelf" },
  { id: "members", label: "Members" },
] as const;
export type ClubTab = (typeof CLUB_TABS)[number]["id"];

/** The tab an address asks for (?tab=shelf); Reading for anything else. */
export const clubTab = (raw: string | null | undefined): ClubTab => CLUB_TABS.find((t) => t.id === raw)?.id ?? "reading";

/** What waits for you on Reading, as a count on its tab while another one is open. */
export function readingWaits({ chat, yourVote, comments, reports }: { chat: number; yourVote: boolean; comments: number; reports: number }): number {
  return chat + (yourVote ? 1 : 0) + comments + reports;
}

/**
 * The covers across the header: what the club read together (latest first), the book it's reading
 * and the ones up next, then books its members have in common until it has enough of its own. Only
 * books with a cover, none twice in any edition. Empty when there are too few to fill a row.
 */
export function clubBanner({ finished, current, upNext, shared }: { finished: readonly SpaceBook[]; current: SpaceBook | null; upNext: readonly SpaceBook[]; shared: readonly SpaceBook[] }): SpaceBook[] {
  const taken = new Set<string>();
  const picked = [...finished, ...(current ? [current] : []), ...upNext, ...shared].filter((book) => {
    if (!book.cover_url || taken.has(book.id) || taken.has(titleKey(book.title))) return false;
    taken.add(book.id).add(titleKey(book.title));
    return true;
  });
  return picked.length < BANNER_MIN ? [] : picked.slice(0, BANNER_MAX).map(({ id, title, authors, cover_url }) => ({ id, title, authors, cover_url }));
}

/**
 * Since when the club reads together, when that was before it came to Book Worms: the month of the
 * first book it has a date for. No month when somebody wasn't sure of it. Null when the club itself
 * is as old. `madeOn` is the day the club was made here ("2026-12-10").
 */
export function readingTogetherSince(finished: readonly ReadWhen[], madeOn: string): ReadWhen | null {
  const year = Math.min(...finished.flatMap((b) => (b.year ? [b.year] : [])));
  if (!Number.isFinite(year)) return null;
  const months = finished.filter((b) => b.year === year).map((b) => b.month);
  const month = months.every((m) => m !== null) ? Math.min(...(months as number[])) : null;
  const made = { year: Number(madeOn.slice(0, 4)), month: Number(madeOn.slice(5, 7)) };
  return year < made.year || (year === made.year && month !== null && month < made.month) ? { year, month } : null;
}

/** The same among the club's numbers: 2024, "since March". */
export const sinceStat = ({ year, month }: ReadWhen): { value: string; label: string } => ({
  value: String(year),
  label: month ? `since ${MONTHS[month - 1]}` : "first book",
});

/** The row to the club's Books page: what's up next, or how many it has finished. */
export function booksRow(upNextTitle: string | null, finished: number): { title: string; status: string } {
  return upNextTitle ? { title: "Up next", status: upNextTitle } : { title: "Books", status: booksStatus(null, finished) };
}

/** Under Leaderboard: "Ana read on 5 days this week". `board` is ranked; `nameOf` says "You" for the viewer. */
export function leaderLine(board: readonly Pick<BoardRow, "user_id" | "days_this_week">[], nameOf: (id: string) => string): string {
  const first = board[0];
  return first && first.days_this_week > 0 ? `${nameOf(first.user_id)} read on ${counted(first.days_this_week, "day")} this week` : CLUB_TAB_WORDS.nobodyYet;
}

export const CLUB_TAB_WORDS = {
  /** The tabs themselves, for a screen reader. */
  tabs: "Club page",
  readTogether: "Read together",
  leaderboard: "Leaderboard",
  nobodyYet: "Nobody has read yet this week",
  library: "Club library",
} as const;

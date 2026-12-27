/**
 * Reading moments as pictures to share: a finished book, a reading streak, a club's pick, a
 * year in books, a month in books (the monthly wrap, src/domain/month-wrap.ts), a reader
 * portrait and a library card; and three drawn as things, a bookmark, a stack and a top shelf
 * (src/domain/reading-pictures.ts); and a vote on what to read
 * next (src/domain/pick-vote.ts), and one on what a club is choosing or has up next
 * (src/domain/club-showing.ts), and the club itself (src/domain/club-room.ts). Square for feeds or tall for stories, Night or Paper, the same sizes and looks
 * as the quote card (src/domain/quote-card.ts). The website draws them (src/lib/share-card.tsx,
 * POST /api/v1/share-card) from the reader's own data, so the numbers on a picture are the
 * ones the app shows; this module holds the wording, so the web and iPhone ask for the same
 * thing and the tests can read every line. Mirrored by ShareCard in the iPhone app.
 *
 * Each picture carries bookworms.live and the book or club it is about, never the reader's
 * name: whoever posts it is already the one sharing. The one exception is the library card,
 * which is a picture of the reader's own page: it carries their name and the address of
 * their page unless they switch the name off. A reading match (src/domain/reading-match.ts)
 * is two friends' picture: it has their first names only when the sharer switches them on.
 */

import type { ClubLook } from "./club-look";
import { shortDay } from "./days";
import { hasPortrait, portraitFacts, portraitHeadline, type ReaderPortrait } from "./reader-portrait";
import { addDays, daysBetween, formatCount, formatHours, type DayActivity, type Streaks } from "./stats";
import { counted } from "./words";

export const SHARE_CARD_KINDS = ["finished", "streak", "club_pick", "club_finish", "club_showing", "club_card", "year", "month", "portrait", "library_card", "checkout_card", "bookmark", "stack", "top_shelf", "year_color", "reading_match", "pick_vote"] as const;
export type ShareCardKind = (typeof SHARE_CARD_KINDS)[number];

/** Days of the streak picture's strip: four weeks. */
export const STREAK_STRIP_DAYS = 28;
/** Covers on a year picture, most recently finished first. */
export const YEAR_COVERS = { square: 12, tall: 10 } as const;

const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"];


// ---------------------------------------------------------------------------
// Finished book
// ---------------------------------------------------------------------------

export interface FinishedCardData {
  title: string;
  author: string | null;
  coverUrl: string | null;
  format: "physical" | "ebook" | "audiobook" | null;
  startedOn: string | null;
  finishedOn: string | null;
  /** 1 to 10 (half stars), or null when not rated. */
  rating: number | null;
  pages: number | null;
  seconds: number | null;
  /** Which finished book of its year this was (by finish date), or null without a date. */
  bookOfYear: number | null;
  /** A single comic issue: no "book of the year" line, "Read" instead of "Finished". */
  isIssue: boolean;
}

/** Whole and half stars for a 1-10 rating: 7 → 3.5. */
export function ratingStars(rating: number | null): number {
  if (rating == null || rating < 1) return 0;
  return Math.round(Math.min(10, rating)) / 2;
}

/** The small lines under a finished book, most telling first. */
export function finishedFacts(d: FinishedCardData): string[] {
  const facts: string[] = [];
  if (d.startedOn && d.finishedOn && d.finishedOn >= d.startedOn) {
    const days = daysBetween(d.startedOn, d.finishedOn) + 1;
    facts.push(days === 1 ? "Read in a day" : `Read in ${formatCount(days)} days`);
  }
  if (d.format === "audiobook" && d.seconds) facts.push(`${formatHours(d.seconds)} listened`);
  else if (d.pages) facts.push(counted(d.pages, "page"));
  if (d.bookOfYear && d.finishedOn && !d.isIssue) facts.push(`Book ${formatCount(d.bookOfYear)} of ${d.finishedOn.slice(0, 4)}`);
  return facts;
}

/** "Finished Dec 16" above the title. */
export function finishedEyebrow(d: Pick<FinishedCardData, "finishedOn" | "isIssue">): string {
  const verb = d.isIssue ? "Read" : "Finished";
  return d.finishedOn ? `${verb} ${shortDay(d.finishedOn)}` : verb;
}

// ---------------------------------------------------------------------------
// Streak
// ---------------------------------------------------------------------------

export interface StreakCardData {
  current: number;
  longest: number;
  /** Read (true) or not on each of the last STREAK_STRIP_DAYS days, oldest first, ending today. */
  strip: boolean[];
  /** Pages read and heard (listening counted as pages) across the current streak. */
  pagesInStreak: number;
  /** True while today still needs reading for the streak to go on. */
  atRisk: boolean;
}

/** The streak picture's numbers from the reader's days. Null when there's no streak to share. */
export function streakCardData(
  days: ReadonlyMap<string, DayActivity>,
  streak: Streaks,
  today: string,
  /** Days marked as read after the fact: lit on the strip, no pages. */
  fixed: ReadonlySet<string> = new Set(),
): StreakCardData | null {
  if (streak.current < 1) return null;
  const end = streak.atRisk ? addDays(today, -1) : today;
  let pages = 0;
  for (let i = 0; i < streak.current; i++) {
    const day = days.get(addDays(end, -i));
    if (day) pages += day.pages + day.listenedPages;
  }
  const strip = Array.from({ length: STREAK_STRIP_DAYS }, (_, i) => {
    const date = addDays(today, i - STREAK_STRIP_DAYS + 1);
    return days.has(date) || fixed.has(date);
  });
  return { current: streak.current, longest: Math.max(streak.longest, streak.current), strip, pagesInStreak: Math.round(pages), atRisk: streak.atRisk };
}

/** Under the big number, which reads as "23-day reading streak" either way. */
export const STREAK_LABEL = "day reading streak";

export function streakFacts(d: StreakCardData): string[] {
  const facts: string[] = [];
  if (d.longest > d.current) facts.push(`Longest: ${counted(d.longest, "day")}`);
  else if (d.current > 1) facts.push("My longest yet");
  if (d.pagesInStreak > 0) facts.push(`${counted(d.pagesInStreak, "page")} along the way`);
  return facts;
}

// ---------------------------------------------------------------------------
// Club pick
// ---------------------------------------------------------------------------

export interface ClubPickCardData {
  clubName: string;
  status: "current" | "upcoming" | "finished";
  title: string;
  author: string | null;
  coverUrl: string | null;
  finishBy: string | null;
  members: number;
  /** The club's next meeting, when it has one planned. Only its time: never the place. */
  meeting: { startsAt: string; timeZone: string } | null;
  /** The club's emblem and motto (src/domain/club-look.ts), when it has them. */
  look?: ClubLook;
}

export function clubPickEyebrow(status: ClubPickCardData["status"]): string {
  return status === "upcoming" ? "Our next pick" : status === "finished" ? "We read" : "Now reading";
}

/** "Thu, Jan 8 · 7:00 PM EST" in the organizer's zone. */
export function meetingWhen(startsAt: string, timeZone: string): string {
  const at = new Date(startsAt);
  try {
    const day = at.toLocaleDateString("en-US", { weekday: "short", month: "short", day: "numeric", timeZone });
    const time = at.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit", timeZone, timeZoneName: "short" });
    return `${day} · ${time}`;
  } catch {
    return at.toLocaleDateString("en-US", { weekday: "short", month: "short", day: "numeric", timeZone: "UTC" });
  }
}

export function clubPickFacts(d: ClubPickCardData): string[] {
  const facts: string[] = [];
  if (d.status !== "finished" && d.finishBy) facts.push(`Finish by ${shortDay(d.finishBy)}`);
  if (d.meeting) facts.push(`Meeting ${meetingWhen(d.meeting.startsAt, d.meeting.timeZone)}`);
  if (d.members > 1) facts.push(`${counted(d.members, "reader")} in the club`);
  return facts;
}

// ---------------------------------------------------------------------------
// Year in books
// ---------------------------------------------------------------------------

/** A finished book's cover for a card, with its title for when the picture won't load. */
export interface BookCover {
  title: string;
  url: string;
}

export interface YearCardData {
  year: number;
  /** Books finished in the year, imported history included. Single comic issues are apart. */
  books: number;
  issues: number;
  /** Pages in finished paper and ebook copies (and issues), hours in finished audiobooks. */
  pages: number;
  seconds: number;
  /** Covers of the year's books, most recently finished first (the drawing fetches what it can). */
  covers: BookCover[];
  /** The year's best-rated book (latest wins a tie), when any was rated. */
  topRated: { title: string; rating: number } | null;
  /** The month with the most books finished, when one stands out. */
  busiestMonth: { month: number; books: number } | null;
}

export interface YearShelfRow {
  title: string;
  /** A private book: counted, but its cover and title stay off every picture. */
  hidden?: boolean;
  coverUrl: string | null;
  status: string;
  format: "physical" | "ebook" | "audiobook" | null;
  finishedOn: string | null;
  rating: number | null;
  pages: number | null;
  seconds: number | null;
  isIssue: boolean;
}

/**
 * The year picture's numbers from the shelf: every book marked finished with a finish date in
 * the year, wherever the date came from (logged here or brought in by an import). Null when
 * nothing was finished that year.
 */
export function yearCardData(rows: readonly YearShelfRow[], year: number): YearCardData | null {
  const from = `${year}-01-01`;
  const to = `${year}-12-31`;
  const done = rows
    .filter((r) => r.status === "finished" && r.finishedOn && r.finishedOn >= from && r.finishedOn <= to)
    .sort((a, b) => (a.finishedOn! < b.finishedOn! ? 1 : a.finishedOn! > b.finishedOn! ? -1 : 0));
  const books = done.filter((r) => !r.isIssue);
  if (!books.length && !done.length) return null;

  let pages = 0;
  let seconds = 0;
  const byMonth = Array.from({ length: 12 }, () => 0);
  for (const r of done) {
    if (r.format === "audiobook" && !r.isIssue) seconds += r.seconds ?? 0;
    else pages += r.pages ?? 0;
    if (!r.isIssue) byMonth[Number(r.finishedOn!.slice(5, 7)) - 1]++;
  }
  // Newest first, so the latest of equal ratings wins.
  const rated = books.filter((r) => r.rating != null && !r.hidden);
  const best = rated.reduce<YearShelfRow | null>((top, r) => (!top || r.rating! > top.rating! ? r : top), null);
  const most = Math.max(...byMonth);
  const month = byMonth.indexOf(most);
  return {
    year,
    books: books.length,
    issues: done.length - books.length,
    pages,
    seconds,
    covers: books.flatMap((r) => (r.coverUrl && !r.hidden ? [{ title: r.title, url: r.coverUrl }] : [])),
    topRated: best ? { title: best.title, rating: best.rating! } : null,
    // Only worth a line when a month had a few and stood above the rest.
    busiestMonth: most >= 2 && byMonth.filter((n) => n === most).length === 1 ? { month, books: most } : null,
  };
}

/** "books" under the big number. */
export function yearLabel(d: YearCardData): string {
  return d.books === 1 ? "book finished" : "books finished";
}

export function yearFacts(d: YearCardData): string[] {
  const facts: string[] = [];
  const amounts = [d.pages > 0 && counted(d.pages, "page"), d.seconds > 0 && `${formatHours(d.seconds)} listened`].filter(Boolean);
  if (amounts.length) facts.push(amounts.join(" · "));
  if (d.issues > 0) facts.push(`and ${counted(d.issues, "comic issue")}`);
  if (d.busiestMonth) facts.push(`Most in ${MONTHS[d.busiestMonth.month]}: ${counted(d.busiestMonth.books, "book")}`);
  if (d.topRated) facts.push(`Top rated: ${d.topRated.title.length > 44 ? `${d.topRated.title.slice(0, 43).trimEnd()}…` : d.topRated.title}`);
  return facts;
}

// ---------------------------------------------------------------------------
// Reader portrait
// ---------------------------------------------------------------------------

export interface PortraitCardData {
  /** "Night-owl fantasy reader" */
  headline: string;
  /** Finished books behind the portrait. */
  books: number;
  /** "Top genres" / "Fantasy, Mystery, Romance", in the order the profile shows them. */
  facts: { label: string; value: string }[];
}

/** The portrait picture's words: the same as on the reader's profile. Null before three books. */
export function portraitCardData(portrait: ReaderPortrait | null): PortraitCardData | null {
  if (!hasPortrait(portrait)) return null;
  return {
    headline: portraitHeadline(portrait),
    books: portrait.books,
    facts: portraitFacts(portrait).map(({ label, value }) => ({ label, value })),
  };
}

/** Under the headline. */
export function portraitCardLine(d: PortraitCardData): string {
  return `From ${counted(d.books, "book")} read`;
}

// ---------------------------------------------------------------------------
// Library card
// ---------------------------------------------------------------------------

/** Covers on a library card: the reader's Top 8. */
export const LIBRARY_CARD_COVERS = 8;
export const LIBRARY_CARD_EYEBROW = "Library card";
/** The title of a card that doesn't name its reader and has no portrait to lead with. */
export const LIBRARY_CARD_NAMELESS = "Book Worms reader";

export interface LibraryCardData {
  /** The reader's name and handle, drawn unless they switch the name off. */
  name: string;
  username: string;
  /** The year they joined. */
  since: number;
  /** "Night-owl fantasy reader", once there's a portrait. */
  headline: string | null;
  /** Books finished, all time. */
  books: number;
  /** Their Top 8, in order. A book whose cover is missing or won't load is drawn as its title. */
  favorites: LibraryCardBook[];
}

export interface LibraryCardBook {
  title: string;
  coverUrl: string | null;
}

/** The big line: the reader's name, or their portrait's headline on a card without a name. */
export function libraryCardTitle(d: LibraryCardData, named: boolean): string {
  return named ? d.name : (d.headline ?? LIBRARY_CARD_NAMELESS);
}

/** Under the title: the handle and the headline on a named card, then since when and how many. */
export function libraryCardFacts(d: LibraryCardData, named: boolean): string[] {
  const facts: string[] = [];
  if (named) facts.push(`@${d.username}`);
  if (named && d.headline) facts.push(d.headline);
  facts.push(`Reader since ${d.since}`);
  if (d.books > 0) facts.push(`${counted(d.books, "book")} read`);
  return facts;
}

/** Above the books: "Top 8" for a full row, "Favorites" for fewer. */
export function libraryCardShelfLabel(books: number): string {
  return books >= LIBRARY_CARD_COVERS ? "Top 8" : "Favorites";
}

/** The address at the foot of the card: the reader's page, or the site on a card without a name. */
export function libraryCardAddress(d: Pick<LibraryCardData, "username">, named: boolean): string {
  return named ? `bookworms.live/people/${d.username}` : "bookworms.live";
}

/** The page sent along with the picture, so chats show a link people can tap. */
export function libraryCardLinkPath(username: string, named: boolean): string {
  return named ? `/people/${username}` : "/";
}

/** Sharing your page's plain link, under the library card: the line and its button. */
export const PROFILE_LINK_PROMPT = "Or send only the link to your page.";
export const PROFILE_LINK_LABEL = "Share my profile";

/** Under the picture, where it's made. */
export function libraryCardNote(named: boolean): string {
  return named
    ? "The card shows your name, your @handle, your bookplate, your Top 8 and your reader portrait's headline. Switch off your name to share it without."
    : "The card shows your bookplate, your Top 8 and your reader portrait's headline. It doesn't name you.";
}

// ---------------------------------------------------------------------------
// Files
// ---------------------------------------------------------------------------

function slug(text: string): string {
  return text
    .normalize("NFKD")
    .replace(/[^\w\s-]/g, "")
    .trim()
    .toLowerCase()
    .replace(/[\s_-]+/g, "-")
    .slice(0, 40)
    .replace(/^-+|-+$/g, "");
}

/** "frankenstein-finished.png", "reading-streak.png", "the-night-owls-pick.png", "the-night-owls-ratings.png", "the-night-owls-next-book.png", "the-night-owls-club-card.png", "2026-in-books.png", "november-2026-in-books.png", "reader-portrait.png", "library-card.png", "checkout-card.png", "bookmark.png", "book-stack.png", "top-shelf.png", "help-me-pick.png" */
export function shareCardFileName(kind: ShareCardKind, name: string | number = ""): string {
  switch (kind) {
    case "finished":
      return `${slug(String(name)) || "book"}-finished.png`;
    case "streak":
      return "reading-streak.png";
    case "club_pick":
      return `${slug(String(name)) || "club"}-pick.png`;
    case "club_finish":
      return `${slug(String(name)) || "club"}-ratings.png`;
    case "club_showing":
      return `${slug(String(name)) || "club"}-next-book.png`;
    case "club_card":
      return `${slug(String(name)) || "club"}-club-card.png`;
    case "year":
      return `${name || "year"}-in-books.png`;
    case "month":
      // The month's title: "November 2026".
      return `${slug(String(name)) || "month"}-in-books.png`;
    case "portrait":
      return "reader-portrait.png";
    case "library_card":
      return "library-card.png";
    case "checkout_card":
      return "checkout-card.png";
    case "bookmark":
      return "bookmark.png";
    case "stack":
      return "book-stack.png";
    case "top_shelf":
      return "top-shelf.png";
    case "year_color":
      return `${name || "year"}-in-color.png`;
    case "reading_match":
      return "reading-match.png";
    case "pick_vote":
      return "help-me-pick.png";
  }
}

/** What a reader is told when there's nothing to draw yet. */
/** Why a private book's picture isn't made. */
export const SHARE_CARD_PRIVATE = "This book is private, so it stays off pictures. Make it shared on its page first.";

export const SHARE_CARD_EMPTY: Record<ShareCardKind, string> = {
  finished: "Finish the book to share it as a picture.",
  streak: "Read today to start a streak you can share.",
  club_pick: "That book isn't on the club's list anymore.",
  club_finish: "Two of you need to rate it first. Rate it on the book's page.",
  club_showing: "There are no books to show yet.",
  club_card: "The club card couldn't be made. Try again.",
  year: "Nothing finished that year yet.",
  month: "Nothing was logged or finished that month.",
  portrait: "Finish three books to get your reader portrait.",
  library_card: "Your library card couldn't be made. Try again.",
  checkout_card: "Finish a book, with its date, to get your first stamp.",
  bookmark: "Log some reading today to get your bookmark.",
  stack: "Finish a book to start your stack.",
  top_shelf: "Rate three finished books to fill your top shelf.",
  year_color: "Nothing was logged or finished that year.",
  reading_match: "You need three books you've both rated. Rate a few your friend has read.",
  pick_vote: "Start a vote first, then share it as a picture.",
};

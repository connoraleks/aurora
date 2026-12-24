/**
 * A reading match: a picture for two friends, with how close their ratings are, the books they
 * both loved and the one they're furthest apart on. This scores it and holds its words;
 * src/lib/reading-pictures.tsx draws it. Words mirrored on iPhone in
 * ios/Aurora/Domain/ReadingMatch.swift.
 *
 * It is only made between friends, from ratings the person sharing can already see in the app,
 * and never from a private book. It leaves the app with someone else's ratings on it, so it
 * says "Me" and "A friend" unless the person sharing switches names on.
 */

import { keysFor } from "./discovery";

/** One reader's rating of one book. */
export interface RatedCopy {
  bookId: string;
  openLibraryId: string | null;
  title: string;
  authors: string[];
  coverUrl: string | null;
  /** 1 to 10 (half stars). */
  rating: number;
  /** A single comic issue: twenty of one series would drown out the books. */
  isIssue: boolean;
  /** The reader's own private book. */
  hidden: boolean;
}

export interface MatchedBook {
  title: string;
  coverUrl: string | null;
  /** 1 to 10. */
  mine: number;
  theirs: number;
}

export interface ReadingMatchData {
  /** Display names. Drawn only when names are switched on. */
  me: string;
  friend: string;
  /** 0 to 100, rounded down. */
  percent: number;
  /** Books both have rated. */
  books: number;
  loved: { title: string; books: Pick<MatchedBook, "title" | "coverUrl">[] } | null;
  /** The book they're furthest apart on, when that is a star or more. */
  argument: MatchedBook | null;
}

/** Fewer than this says more about luck than about two readers. */
export const MATCH_MIN_BOOKS = 3;
/** Covers of the books both loved. */
export const MATCH_COVERS = 4;
/** Three stars apart or more is no match at all. */
const FAR = 6;
/** A star apart: less than that isn't an argument. */
const ARGUES = 2;
const FIVE_STARS = 10;
const LOVED = 8;

/** The books both have rated, whichever edition each of them has, best liked by both first. The covers are mine. */
export function matchedBooks(mine: readonly RatedCopy[], theirs: readonly RatedCopy[]): MatchedBook[] {
  const counts = (c: RatedCopy) => !c.isIssue && !c.hidden;
  const keys = (c: RatedCopy) => [c.bookId, ...keysFor(c.openLibraryId, c.title, c.authors)];
  const byKey = new Map<string, RatedCopy>();
  for (const copy of theirs.filter(counts)) for (const key of keys(copy)) if (!byKey.has(key)) byKey.set(key, copy);
  const taken = new Set<RatedCopy>();
  return mine
    .filter(counts)
    .flatMap((copy) => {
      const same = keys(copy).flatMap((key) => byKey.get(key) ?? []).find((c) => !taken.has(c));
      if (!same) return [];
      taken.add(same);
      return [{ title: copy.title, coverUrl: copy.coverUrl ?? same.coverUrl, mine: copy.rating, theirs: same.rating }];
    })
    .sort((a, b) => b.mine + b.theirs - (a.mine + a.theirs));
}

/** Each book counts in full when they gave it the same stars, down to nothing at three stars apart. */
export function matchPercent(books: readonly Pick<MatchedBook, "mine" | "theirs">[]): number {
  const points = books.reduce((sum, b) => sum + (FAR - Math.min(FAR, Math.abs(b.mine - b.theirs))), 0);
  return Math.floor((points * 100) / (FAR * books.length));
}

/** Null until there are enough books both have rated. */
export function readingMatchData(people: { me: string; friend: string }, books: readonly MatchedBook[]): ReadingMatchData | null {
  if (books.length < MATCH_MIN_BOOKS) return null;
  const both = (least: number) => books.filter((b) => b.mine >= least && b.theirs >= least);
  const fives = both(FIVE_STARS);
  const loved = fives.length ? fives : both(LOVED);
  const apart = (b: MatchedBook) => Math.abs(b.mine - b.theirs);
  const furthest = books.reduce((most, b) => (apart(b) > apart(most) ? b : most));
  return {
    ...people,
    percent: matchPercent(books),
    books: books.length,
    loved: loved.length ? { title: fives.length ? READING_MATCH.fives : READING_MATCH.loved, books: loved.slice(0, MATCH_COVERS).map(({ title, coverUrl }) => ({ title, coverUrl })) } : null,
    argument: apart(furthest) >= ARGUES ? furthest : null,
  };
}

/** Who is on each half: first names, or nobody's. */
export function matchNames(d: Pick<ReadingMatchData, "me" | "friend">, named: boolean): { me: string; friend: string } {
  const first = (name: string) => name.trim().split(/\s+/)[0];
  return named ? { me: first(d.me), friend: first(d.friend) } : { me: "Me", friend: "A friend" };
}

export const matchBooksLine = (books: number) => `from ${books} books`;

export const READING_MATCH = {
  /** On the picture. */
  match: "reading match",
  fives: "We both gave five stars to",
  loved: "We both loved",
  argument: "Our biggest argument",
  peace: "No arguments yet",
  peaceLine: "We've never been a full star apart on a book.",
} as const;

export const READING_MATCH_SHARE = {
  /** On its button. */
  label: "Reading match",
  /** The switch. */
  names: "Show our first names",
  /** Under the picture. */
  note: "Shows how close your ratings are on books you've both rated, never private ones. It says \"Me\" and \"A friend\" unless you show your names.",
  noteNamed: "Shows both your first names and how close your ratings are on books you've both rated, never private ones. Check that your friend is happy to be named.",
  alt: "How well your ratings match your friend's, on a picture to share",
} as const;

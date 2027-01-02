/**
 * The books a club read together, in the app or before it: when it read one, which is its
 * favorite, and which books members have in common might be one it forgot to say. The database
 * keeps them (supabase/migrations/20270417000100_club_past_books.sql). Pure: it opens in the
 * browser. Mirrored on iPhone in ios/Aurora/Domain/ClubPastBooks.swift.
 */

import type { SharedBook } from "./club-shared-books";
import type { SpaceBook } from "./profile-space";
import { bookKey } from "./search";
import { counted, formatCount } from "./words";

/** The month and year a club read a book. Nobody has to remember either. */
export interface ReadWhen {
  year: number | null;
  month: number | null;
}

export const MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"] as const;

/** "Mar 2024", or "2024" when that's all anyone remembers. Null when it's not known. `long` spells the month out. */
export function readWhen({ year, month }: ReadWhen, long = false): string | null {
  if (!year) return null;
  const name = month ? MONTHS[month - 1] : undefined;
  return name ? `${long ? name : name.slice(0, 3)} ${year}` : String(year);
}

/** How far back the years to pick from go. */
export const YEARS_BACK = 60;

/** The years to pick from, this one first. */
export const pastYears = (today: string): number[] => Array.from({ length: YEARS_BACK + 1 }, (_, i) => Number(today.slice(0, 4)) - i);

/** The months of `year` to pick from, 1 to 12: this year's only up to now. */
export const pastMonths = (year: number, today: string): number[] =>
  MONTHS.map((_, i) => i + 1).filter((m) => year < Number(today.slice(0, 4)) || m <= Number(today.slice(5, 7)));

/** Most books to add at once. */
export const PAST_AT_ONCE = 50;
/** Most ideas to show. */
export const PAST_IDEAS = 20;

/** One book in any edition: its title and first author, so two books that share a title stay two. */
export const pastBookKey = (b: { title: string; authors: readonly string[] }): string => bookKey(b.title, b.authors[0]);

/** Books several members finished that the club doesn't have yet, in any edition: it may have read them together. */
export function pastBookIdeas(shared: readonly SharedBook[], has: readonly Pick<SpaceBook, "id" | "title" | "authors">[]): SharedBook[] {
  const taken = new Set(has.flatMap((b) => [b.id, pastBookKey(b)]));
  return shared.filter((b) => !taken.has(b.id) && !taken.has(pastBookKey(b))).slice(0, PAST_IDEAS);
}

/** Under an idea: "3 of you have read it". */
export const readByLine = (readers: number): string => (readers === 2 ? "Two of you have read it" : `${formatCount(readers)} of you have read it`);

export const PAST_WORDS = {
  title: "Add past books",
  /** On a book to pick, and once it is. */
  pick: "Pick",
  taken: "Picked",
  unpick: "Leave out",
  /** On a book the club has already. */
  onShelf: "On the shelf",
  reading: "Reading now",
  intro: "Books the club read before Book Worms, or outside it. They go on the club's shelf, and nobody gets an alert.",
  ideas: "Several of you have read these. Was it as a club?",
  picked: "On their way to the shelf",
  pickedHint: "Say when the club read each one, if you remember.",
  add: (n: number): string => (n > 0 ? `Add ${counted(n, "book")}` : "Add books"),
  /** On the way out with books picked. */
  leave: (n: number): string => `Leave without adding ${n === 1 ? "this book" : "these books"}?`,
  notAdded: "Couldn't add them. Try again.",
  tooMany: `That's ${PAST_AT_ONCE} books. Add these first, then pick more.`,
  /** Under the finished books, before there is one. */
  none: "Nothing yet. Add what the club read before Book Worms, and it goes on the club's shelf.",
  /** About one book. */
  edit: "Change",
  details: "On the club's shelf",
  year: "Year",
  month: "Month",
  save: "Save",
  when: "When the club read it",
  noYear: "Not sure",
  noMonth: "Just the year",
  favorite: "Club favorite",
  favoriteHint: "The favorite always has a place on the club's shelf, with a star.",
  remove: "Take off the shelf",
  removeAsk: (title: string): string => `Take ${title} off the club's shelf?`,
  removeDetail: "Its discussion goes with it, for everyone.",
} as const;

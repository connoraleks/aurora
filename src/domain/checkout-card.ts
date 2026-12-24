/**
 * The checkout card: the back of the library card. An old library's card in its pocket, with a
 * line for each of the reader's latest finishes: the day it was finished, stamped in, the title
 * and their stars. This holds its words; src/lib/reading-pictures.tsx draws it. Mirrored on
 * iPhone in ios/Aurora/Domain/CheckoutCard.swift (the words only).
 *
 * Like the front, it carries the reader's name and their page's address unless they switch the
 * name off. Private books stay off it.
 */

import { formatCount } from "./stats";

/** Lines on the card. A reader with fewer finishes has blank ones left to fill. */
export const CHECKOUT_LINES = { square: 7, tall: 10 } as const;

export interface CheckoutCardData {
  name: string;
  username: string;
  /** Books finished, all time: the card's number. */
  books: number;
  /** The latest finishes, newest first. */
  entries: CheckoutEntry[];
}

export interface CheckoutEntry {
  title: string;
  /** YYYY-MM-DD */
  finishedOn: string;
  /** 1 to 10, or null when they haven't rated it. */
  rating: number | null;
}

interface FinishedRow {
  title: string;
  finishedOn: string | null;
  rating: number | null;
  hidden?: boolean;
  isIssue: boolean;
}

/** Null when there's nothing to stamp. Single comic issues have no line, as on the stack. */
export function checkoutCardData(rows: readonly FinishedRow[], reader: Pick<CheckoutCardData, "name" | "username" | "books">): CheckoutCardData | null {
  const entries = rows.flatMap((r) => (r.finishedOn && !r.hidden && !r.isIssue ? [{ title: r.title, finishedOn: r.finishedOn, rating: r.rating }] : [])).slice(0, CHECKOUT_LINES.tall);
  // The count can lag behind or fail to load; the card never claims fewer books than it lists.
  return entries.length ? { ...reader, books: Math.max(reader.books, entries.length), entries } : null;
}

const MONTHS = ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"];

/** "DEC 07", and "DEC 07 '25" for a year before the newest line's. */
export function stampDate(finishedOn: string, newest: string): string {
  const [year, month, day] = finishedOn.split("-");
  return `${MONTHS[Number(month) - 1]} ${day}${year === newest.slice(0, 4) ? "" : ` '${year.slice(2)}`}`;
}

export const CHECKOUT_HOLDER = "Checked out by";
export const CHECKOUT_COLUMNS = ["Finished", "Title", "Rating"] as const;

/** "Sam Reader", or on a card that names nobody "a Book Worms reader". */
export const checkoutHolder = (d: Pick<CheckoutCardData, "name">, named: boolean) => (named ? d.name : "a Book Worms reader");

/** "No. 0055" */
export const checkoutNumber = (books: number) => `No. ${String(books).padStart(4, "0")}`;

/** On the pocket. */
export const checkoutCount = (books: number) => `${formatCount(books)} ${books === 1 ? "book" : "books"} on this card`;

export const CHECKOUT_CARD = {
  /** The two sides, where the picture is made. */
  front: "Front",
  back: "Back",
  sides: "Side of the card",
  /** Under the picture. */
  note: "The back shows your name, your page's address and your latest finishes, each with its date and your stars. Private books stay off. Switch off your name to share it without.",
  noteNameless: "The back shows your latest finishes, each with its date and your stars. Private books stay off, and it doesn't name you.",
  alt: "The back of your library card, with your latest finishes stamped in, on a picture to share",
} as const;

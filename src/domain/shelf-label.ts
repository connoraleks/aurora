/**
 * The labels on a bookcase's shelf edge: what each one says, under a book, a stack, an empty
 * series slot or a keepsake. Every label has two lines, so none is left half empty: a name, then
 * your stars, how far you are, or the author when there's neither. Only shelves with a style have
 * them (without one there's no edge to put them on), and only in the covers view: a spine
 * already carries its title. ios/Aurora/Domain/ShelfLabel.swift says the same, and the tests on
 * both sides use the same cases. Pure TypeScript.
 */

import { countLabel } from "./bookcase";
import { percentText } from "./progress";
import { KEEPSAKE_INFO, keepsakeStampName, type Keepsake } from "./shelf-look";
import { firstName } from "./words";

export interface ShelfLabel {
  /** The book's number in its series ("#2"), before the title. */
  number: string | null;
  title: string;
  /** The second line: stars (1 to 10 halves), a place in the book (0 to 100), or words. */
  second: { kind: "stars"; rating: number } | { kind: "progress"; percent: number } | { kind: "text"; text: string };
  /** A small note at the end of the second line: the year a stacked book was read. */
  end: string | null;
  /** The person a lent or borrowed book is with, drawn small before the second line. */
  who?: { display_name: string; avatar_url: string | null } | null;
}

/** A lent or borrowed book's second line in words, where it isn't on a shelf's edge: "With Ana, 34%". */
export function labelWords({ second, who }: ShelfLabel): string {
  if (second.kind !== "progress") return second.kind === "text" ? second.text : "";
  const percent = percentText(second.percent);
  return who ? `With ${firstName(who.display_name)}, ${percent}` : percent;
}

export function bookShelfLabel(book: {
  title: string;
  author?: string | null;
  status: string;
  percent: number;
  /** 1 to 10, in half stars. */
  rating?: number | null;
  /** Its number in the series, where the shelf shows them. */
  number?: number | null;
  /** The year it was read, where the shelf reaches over several. */
  year?: string | null;
}): ShelfLabel {
  return {
    number: book.number != null ? `#${book.number}` : null,
    title: book.title,
    second:
      book.status === "reading"
        ? { kind: "progress", percent: book.percent }
        : book.rating != null
          ? { kind: "stars", rating: book.rating }
          : { kind: "text", text: book.author ?? "" },
    end: book.year ?? null,
  };
}

/** `years` is when its books were read, over more than one year ("2024–26"). */
export function stackShelfLabel(name: string, count: number, years: string | null = null): ShelfLabel {
  return { number: null, title: name, second: { kind: "text", text: countLabel(count) }, end: years };
}

/**
 * The stars under a stack on a thin edge (1 to 10 halves): the average of the ratings its books
 * have, to the nearest half star. Null when none is rated.
 */
export function stackRating(ratings: readonly (number | null | undefined)[]): number | null {
  const rated = ratings.filter((r) => r != null);
  return rated.length > 0 ? Math.round(rated.reduce((sum, r) => sum + r, 0) / rated.length) : null;
}

/** A book of a series that isn't in the library. */
export function missingShelfLabel(title: string, position: number | null = null): ShelfLabel {
  return { number: position != null ? `#${position}` : null, title, second: { kind: "text", text: "Not in your library" }, end: null };
}

/** A keepsake: its name and the stamp it came with. */
export function keepsakeShelfLabel(keepsake: Keepsake): ShelfLabel {
  return { number: null, title: KEEPSAKE_INFO[keepsake].name, second: { kind: "text", text: keepsakeStampName(keepsake) }, end: null };
}

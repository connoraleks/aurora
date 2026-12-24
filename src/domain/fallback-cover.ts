import type { BookCandidate } from "./book-search";
import { hardcoverCandidates } from "./cover-art";
import { titleKey } from "./covers";
import { bookTitleKey } from "./discovery";

/**
 * A cover for a book Open Library has no picture of (new and small-press books, mostly): the
 * same book's picture at Hardcover, else Google Books. A wrong cover is worse than none, so a
 * match needs the book's own ISBN, or its full title and author. Pure functions; the lookups
 * are in src/lib/fallback-cover.ts.
 */

type Picture = { url?: unknown; width?: unknown; height?: unknown } | null;
export interface HardcoverEdition {
  image?: Picture;
  book?: { image?: Picture } | null;
}

/** Hardcover's picture of the edition itself, else of the book it belongs to. */
export function hardcoverCover(editions: HardcoverEdition[] | null | undefined): string | null {
  const own = hardcoverCandidates(editions)[0];
  if (own) return own.url;
  return hardcoverCandidates((editions ?? []).map((e) => ({ image: e.book?.image })))[0]?.url ?? null;
}

const surname = (authors: string[]) => bookTitleKey("", authors).slice(1);

/** The full title counts: "Mistborn: The Final Empire" is not "Mistborn: the Wax and Wayne Series". */
function sameBook(found: BookCandidate, book: { title: string; authors: string[]; isbn13: string | null }): boolean {
  if (book.isbn13 && found.isbn13 === book.isbn13) return true;
  const author = surname(book.authors);
  if (!author || surname(found.authors) !== author) return false;
  const want = titleKey(book.title);
  return !!want && [found.title, `${found.title} ${found.subtitle ?? ""}`].some((t) => titleKey(t) === want);
}

/** Google Books' picture of this book, without the page curl it draws in the corner. */
export function googleCover(found: BookCandidate[], book: { title: string; authors: string[]; isbn13: string | null }): string | null {
  const hit = found.find((c) => c.coverUrl?.startsWith("https://books.google.com/") && sameBook(c, book));
  return hit?.coverUrl?.replace(/&edge=curl\b/, "") ?? null;
}

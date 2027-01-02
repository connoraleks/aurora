import "server-only";

import { printEditions, printIsbn, workOfIsbn } from "@/domain/print-edition";
import { openLibraryJson } from "@/lib/open-library";

const OPEN_LIBRARY = "https://openlibrary.org";
/** Editions come out seldom, and a reader is waiting: an answer is kept for a month. */
const OPTIONS = { timeoutMs: 5000, revalidate: 30 * 86_400 };

/**
 * The ISBN of a printed edition of this book that an American shop sells, null when there is none,
 * undefined when Open Library couldn't be asked. `PRINT_BOOK_LINKS=off` takes the print book away
 * everywhere, with no new app.
 */
export async function findPrintIsbn(book: { title: string; isbn13: string | null; open_library_id: string | null }): Promise<string | null | undefined> {
  if (process.env.PRINT_BOOK_LINKS?.trim().toLowerCase() === "off") return null;
  try {
    const work = book.open_library_id && /^OL\d+W$/.test(book.open_library_id) ? book.open_library_id : await workOf(book.isbn13);
    if (!work) return null;
    const editions = printEditions(await openLibraryJson(`${OPEN_LIBRARY}/works/${work}/editions.json?limit=200`, OPTIONS));
    return printIsbn(book, editions, new Date().getFullYear());
  } catch (error) {
    console.warn("Print edition: Open Library lookup failed", error);
    return undefined;
  }
}

async function workOf(isbn: string | null): Promise<string | null> {
  if (!isbn || !/^97[89]\d{10}$/.test(isbn)) return null;
  return workOfIsbn(await openLibraryJson(`${OPEN_LIBRARY}/api/books?bibkeys=ISBN:${isbn}&format=json&jscmd=details`, OPTIONS), isbn);
}

import "server-only";

import { printEditions, printIsbn, workOfIsbn } from "@/domain/print-edition";
import { openLibraryJson } from "@/lib/open-library";

const OPEN_LIBRARY = "https://openlibrary.org";
/** Editions come out seldom: an answer is kept for a month. */
const KEPT = 30 * 86_400;
/** A reader is waiting, and it can take several questions. */
const [ONE_MS, ALL_MS] = [5000, 8000];
/** The most Open Library gives at once. */
const PAGE = 200;
/** A classic has thousands of editions. Of the first thousand some will do. */
const MOST = 1000;

type Ask = (path: string) => Promise<unknown>;

/**
 * The ISBN of a printed edition of this book that an American shop sells, null when there is none,
 * undefined when Open Library couldn't be asked. `PRINT_BOOK_LINKS=off` takes the print book away
 * everywhere, with no new app.
 */
export async function findPrintIsbn(book: { title: string; isbn13: string | null; open_library_id: string | null }): Promise<string | null | undefined> {
  if (process.env.PRINT_BOOK_LINKS?.trim().toLowerCase() === "off") return null;
  const until = Date.now() + ALL_MS;
  const ask: Ask = (path) => openLibraryJson(`${OPEN_LIBRARY}${path}`, { timeoutMs: Math.max(1, Math.min(ONE_MS, until - Date.now())), revalidate: KEPT });
  try {
    const work = book.open_library_id && /^OL\d+W$/.test(book.open_library_id) ? book.open_library_id : await workOf(book.isbn13, ask);
    if (!work) return null;
    const { entries, missing } = await editionsOf(work, ask);
    const isbn = printIsbn(book, printEditions({ entries }), new Date().getFullYear());
    if (isbn === null && missing !== undefined) throw missing;
    return isbn;
  } catch (error) {
    console.warn("Print edition: Open Library lookup failed", error);
    return undefined;
  }
}

/** What's listed for a work, and why some of it is missing when it is. */
async function editionsOf(work: string, ask: Ask): Promise<{ entries: unknown[]; missing?: unknown }> {
  const path = `/works/${work}/editions.json?limit=${PAGE}`;
  const first = (await ask(path)) as { size?: unknown; entries?: unknown } | null;
  const size = Math.min(typeof first?.size === "number" ? first.size : 0, MOST);
  const offsets = Array.from({ length: Math.max(0, Math.ceil(size / PAGE) - 1) }, (_, page) => (page + 1) * PAGE);
  const others = await Promise.allSettled(offsets.map((offset) => ask(`${path}&offset=${offset}`)));
  return {
    entries: [first, ...others.map((other) => (other.status === "fulfilled" ? (other.value as typeof first) : null))].flatMap((page) => (Array.isArray(page?.entries) ? page.entries : [])),
    missing: others.find((other) => other.status === "rejected")?.reason,
  };
}

async function workOf(isbn: string | null, ask: Ask): Promise<string | null> {
  if (!isbn || !/^97[89]\d{10}$/.test(isbn)) return null;
  return workOfIsbn(await ask(`/api/books?bibkeys=ISBN:${isbn}&format=json&jscmd=details`), isbn);
}

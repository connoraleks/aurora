import "server-only";

import { parseGoogleBooks, toIsbn13 } from "@/domain/book-search";
import { googleCover, hardcoverCover, type HardcoverEdition } from "@/domain/fallback-cover";
import { call } from "@/lib/hardcover";
import { catalogUserAgent } from "@/lib/open-library";

const TIMEOUT_MS = 5000;

const QUERY = `query EditionCover($isbn: String!) {
  editions(where: {isbn_13: {_eq: $isbn}}, limit: 5) {
    image { url width height }
    book { image { url width height } }
  }
}`;

interface Book {
  title: string;
  authors: string[];
  isbn13: string | null;
}

async function fromHardcover(isbn: string | null): Promise<string | null> {
  const token = process.env.HARDCOVER_API_TOKEN?.trim();
  if (!token || !isbn) return null;
  let timer: ReturnType<typeof setTimeout> | undefined;
  try {
    const data = await Promise.race([
      call<{ editions: HardcoverEdition[] }>(token, QUERY, { isbn }),
      new Promise<never>((_, reject) => {
        timer = setTimeout(() => reject(new Error("timeout")), TIMEOUT_MS);
      }),
    ]);
    return hardcoverCover(data.editions);
  } finally {
    clearTimeout(timer);
  }
}

async function fromGoogle(book: Book): Promise<string | null> {
  const queries = [
    book.isbn13 ? `isbn:${book.isbn13}` : null,
    book.authors[0] ? `intitle:"${book.title.replace(/"/g, " ")}" inauthor:"${book.authors[0].replace(/"/g, " ")}"` : null,
  ];
  for (const q of queries) {
    if (!q) continue;
    const params = new URLSearchParams({ q, maxResults: "5", printType: "books" });
    const key = process.env.GOOGLE_BOOKS_API_KEY?.trim();
    if (key) params.set("key", key);
    const res = await fetch(`https://www.googleapis.com/books/v1/volumes?${params}`, {
      signal: AbortSignal.timeout(TIMEOUT_MS),
      headers: { Accept: "application/json", "User-Agent": catalogUserAgent() },
      cache: "no-store",
    });
    if (!res.ok) throw new Error(`Google Books responded ${res.status}`);
    const url = googleCover(parseGoogleBooks(await res.json()), book);
    if (url) return url;
  }
  return null;
}

/**
 * A cover from Hardcover, else Google Books, for a book Open Library has no picture of. Never
 * throws: a source that is down is skipped, and the book is looked up again later
 * (catchUpCovers in src/lib/covers.ts).
 */
export async function fallbackCover(book: Book): Promise<string | null> {
  const exact = { ...book, isbn13: toIsbn13(book.isbn13) };
  for (const [name, look] of [
    ["Hardcover", () => fromHardcover(exact.isbn13)],
    ["Google Books", () => fromGoogle(exact)],
  ] as const) {
    try {
      const url = await look();
      if (url) return url;
    } catch (error) {
      console.warn(`${name} cover lookup failed`, (error as Error).message);
    }
  }
  return null;
}

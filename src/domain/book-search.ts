import { cleanAuthors } from "./authors";
import { localTitle, searchResultEdition } from "./covers";

/**
 * Book metadata lookup: turns Open Library and Google Books search responses into one
 * shape. Pure functions, so they are unit-tested without the network.
 * Metadata only; nothing here ever points at a book file.
 */

export interface BookCandidate {
  title: string;
  subtitle: string | null;
  authors: string[];
  coverUrl: string | null;
  publishedYear: number | null;
  pageCount: number | null;
  isbn13: string | null;
  openLibraryId: string | null;
  googleBooksId: string | null;
}

const clean = (value: unknown, max: number): string | null => {
  if (typeof value !== "string") return null;
  const trimmed = value.replace(/\s+/g, " ").trim();
  return trimmed ? trimmed.slice(0, max) : null;
};

const positiveInt = (value: unknown): number | null =>
  typeof value === "number" && Number.isInteger(value) && value > 0 && value < 100_000 ? value : null;

/** ISBN-10 or ISBN-13 (with or without hyphens) to a valid ISBN-13, or null. */
export function toIsbn13(raw: string | null | undefined): string | null {
  if (!raw) return null;
  const digits = raw.replace(/[^0-9Xx]/g, "").toUpperCase();
  if (/^97[89]\d{10}$/.test(digits)) {
    return isbn13CheckDigit(digits.slice(0, 12)) === digits[12] ? digits : null;
  }
  if (/^\d{9}[\dX]$/.test(digits)) {
    const sum = digits
      .split("")
      .reduce((total, ch, i) => total + (ch === "X" ? 10 : Number(ch)) * (10 - i), 0);
    if (sum % 11 !== 0) return null;
    const stem = `978${digits.slice(0, 9)}`;
    return stem + isbn13CheckDigit(stem);
  }
  return null;
}

function isbn13CheckDigit(first12: string): string {
  const sum = first12.split("").reduce((total, ch, i) => total + Number(ch) * (i % 2 === 0 ? 1 : 3), 0);
  return String((10 - (sum % 10)) % 10);
}

function firstIsbn13(list: unknown): string | null {
  if (!Array.isArray(list)) return null;
  // Prefer a real 13-digit ISBN, then convert a 10-digit one.
  for (const pass of [13, 10]) {
    for (const item of list) {
      if (typeof item !== "string") continue;
      const digits = item.replace(/[^0-9Xx]/g, "");
      if (digits.length !== pass) continue;
      const isbn = toIsbn13(digits);
      if (isbn) return isbn;
    }
  }
  return null;
}

const httpsUrl = (url: unknown): string | null =>
  typeof url === "string" && /^https?:\/\//.test(url) ? url.replace(/^http:\/\//, "https://") : null;

// https://openlibrary.org/dev/docs/api/search
// With `lang` and the editions.* fields, each work comes with its best edition in the
// reader's language; its cover and ISBN beat the work's, which can be a translation's.
export function parseOpenLibrary(json: unknown, lang = "eng"): BookCandidate[] {
  const docs = (json as { docs?: unknown[] } | null)?.docs;
  if (!Array.isArray(docs)) return [];
  return docs.flatMap((doc) => {
    const d = doc as Record<string, unknown>;
    const workTitle = clean(d.title, 500);
    if (!workTitle) return [];
    const key = typeof d.key === "string" ? d.key.replace(/^\/works\//, "") : null;
    const authors = Array.isArray(d.author_name)
      ? cleanAuthors(d.author_name.map((a) => clean(a, 200)).filter((a): a is string => !!a), lang)
      : [];
    const edition = searchResultEdition(d, lang);
    const title = localTitle(workTitle, clean(edition.title, 500));
    return [
      {
        title,
        subtitle: clean(d.subtitle, 500),
        authors,
        coverUrl: edition.coverId ? `https://covers.openlibrary.org/b/id/${edition.coverId}-L.jpg` : null,
        publishedYear: positiveInt(d.first_publish_year),
        pageCount: positiveInt(d.number_of_pages_median),
        isbn13: edition.isbn13 ?? firstIsbn13(d.isbn),
        openLibraryId: key,
        googleBooksId: null,
      },
    ];
  });
}

// https://developers.google.com/books/docs/v1/reference/volumes
export function parseGoogleBooks(json: unknown, lang = "eng"): BookCandidate[] {
  const items = (json as { items?: unknown[] } | null)?.items;
  if (!Array.isArray(items)) return [];
  return items.flatMap((item) => {
    const it = item as { id?: unknown; volumeInfo?: Record<string, unknown> };
    const v = it.volumeInfo ?? {};
    const title = clean(v.title, 500);
    if (!title || typeof it.id !== "string") return [];
    const ids = Array.isArray(v.industryIdentifiers)
      ? (v.industryIdentifiers as { type?: string; identifier?: string }[])
      : [];
    const isbn =
      toIsbn13(ids.find((x) => x.type === "ISBN_13")?.identifier) ?? toIsbn13(ids.find((x) => x.type === "ISBN_10")?.identifier);
    const year = typeof v.publishedDate === "string" ? Number.parseInt(v.publishedDate.slice(0, 4), 10) : NaN;
    const images = (v.imageLinks ?? {}) as Record<string, unknown>;
    return [
      {
        title,
        subtitle: clean(v.subtitle, 500),
        authors: Array.isArray(v.authors)
          ? cleanAuthors(v.authors.map((a) => clean(a, 200)).filter((a): a is string => !!a), lang)
          : [],
        coverUrl: httpsUrl(images.thumbnail ?? images.smallThumbnail),
        publishedYear: positiveInt(year),
        pageCount: positiveInt(v.pageCount),
        isbn13: isbn,
        openLibraryId: null,
        googleBooksId: it.id,
      },
    ];
  });
}

/** Drop near-duplicates (same ISBN, or same title and first author), keeping the first. */
export function dedupeCandidates(list: BookCandidate[]): BookCandidate[] {
  const seen = new Set<string>();
  return list.filter((c) => {
    const keys = [
      c.isbn13 && `isbn:${c.isbn13}`,
      `ta:${c.title.toLowerCase()}|${(c.authors[0] ?? "").toLowerCase()}`,
    ].filter(Boolean) as string[];
    if (keys.some((k) => seen.has(k))) return false;
    keys.forEach((k) => seen.add(k));
    return true;
  });
}

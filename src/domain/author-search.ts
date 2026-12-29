/**
 * Authors in Search and on the author page. Books keep their authors as plain names, so an
 * author is "the same" when the names read the same once case, accents and punctuation are
 * taken off (authorKey). The iPhone app mirrors this in its Domain folder.
 */
import { matchScore, searchWords } from "./search";

export interface Author {
  name: string;
  /** Open Library's id for the author ("OL23919A"), when the catalog knows them. */
  openLibraryKey: string | null;
  /** "1947–", "1835–1910"; null when the catalog has no dates. */
  years: string | null;
  /** The book the catalog knows them best for. */
  topWork: string | null;
  /** May answer 404 when there's no photo: show initials then. */
  photoUrl: string | null;
  /** How many of the catalog's readers shelved their books, when Search asked: tells a known author from a namesake. */
  reads?: number;
}

/** An author with how many of their books are in your library (0 for a catalog-only author). */
export interface AuthorResult extends Author {
  libraryCount: number;
}

const AUTHOR_KEY = /^OL\d+A$/;

export function isOpenLibraryAuthorKey(value: unknown): value is string {
  return typeof value === "string" && AUTHOR_KEY.test(value);
}

/** "J.R.R. Tolkien" and "j r r tolkien" are one author. */
export function authorKey(name: string): string {
  return searchWords(name).join(" ");
}

/** The author's page. The catalog id rides along when known, so the page asks for the right person. */
export function authorHref(name: string, openLibraryKey?: string | null): string {
  const path = `/authors/${encodeURIComponent(name.trim())}`;
  return isOpenLibraryAuthorKey(openLibraryKey) ? `${path}?key=${openLibraryKey}` : path;
}

/**
 * How well what you typed fits an author's name, 0 when it doesn't. Same rule as the rest of
 * Search, plus initials typed together: "jk rowling" finds J. K. Rowling.
 */
export function authorMatch(query: string, name: string): number {
  const score = matchScore(query, name);
  if (score > 0) return score;
  const q = searchWords(query).join("");
  return q.length >= 2 && searchWords(name).join("").startsWith(q) ? 1 : 0;
}

const year = (text: unknown): string | null => (typeof text === "string" ? (text.match(/\b(\d{4})\b/)?.[1] ?? null) : null);

/** "1947–" for someone living, "1835–1910" otherwise; null without a birth year. */
export function authorYears(birth: unknown, death: unknown): string | null {
  const born = year(birth);
  if (!born) return null;
  return `${born}–${year(death) ?? ""}`;
}

export function authorPhotoUrl(openLibraryKey: string): string {
  return `https://covers.openlibrary.org/a/olid/${openLibraryKey}-M.jpg?default=false`;
}

/**
 * The portrait in an author's own Open Library record (/authors/<key>.json), large enough for a
 * profile: the first of its photos (a taken-down one is -1). Null when the record has none.
 */
export function authorPortraitUrl(record: unknown): string | null {
  const photos = (record as { photos?: unknown } | null)?.photos;
  const id = Array.isArray(photos) ? photos.find((p) => typeof p === "number" && Number.isInteger(p) && p > 0) : undefined;
  return id ? `https://covers.openlibrary.org/a/id/${id}-L.jpg` : null;
}

/**
 * Open Library's author search (/search/authors.json) to the authors that fit what was typed,
 * the exact name first, then the most read (the catalog's own order isn't by popularity:
 * "tolkien" lists J.R.R. third; and "king" should find Stephen King before King Publishing). The catalog often has several records for one person; the one with the
 * most books stands for them, and records with no books are left out.
 */
export function parseOpenLibraryAuthors(json: unknown, query: string, limit = 8): Author[] {
  const docs = (json as { docs?: unknown } | null)?.docs;
  if (!Array.isArray(docs)) return [];
  const best = new Map<string, { author: Author; score: number; works: number; reads: number }>();
  for (const raw of docs) {
    const doc = raw as Record<string, unknown>;
    const name = typeof doc.name === "string" ? doc.name.trim() : "";
    const key = typeof doc.key === "string" ? doc.key.replace(/^\/authors\//, "") : "";
    const works = typeof doc.work_count === "number" ? doc.work_count : 0;
    if (!name || !isOpenLibraryAuthorKey(key) || works < 1) continue;
    const score = authorMatch(query, name);
    if (score === 0) continue;
    const id = authorKey(name);
    const seen = best.get(id);
    if (seen && seen.works >= works) continue;
    const reads = Math.max(typeof doc.readinglog_count === "number" ? doc.readinglog_count : 0, seen?.reads ?? 0);
    best.set(id, {
      score: Math.max(score, seen?.score ?? 0),
      works,
      reads,
      author: {
        name,
        openLibraryKey: key,
        years: authorYears(doc.birth_date, doc.death_date),
        topWork: typeof doc.top_work === "string" && doc.top_work.trim() ? doc.top_work.trim().slice(0, 200) : null,
        photoUrl: authorPhotoUrl(key),
        reads,
      },
    });
  }
  return [...best.values()]
    .sort((a, b) => Number(b.score === 4) - Number(a.score === 4) || b.reads - a.reads || b.works - a.works)
    .slice(0, limit)
    .map((x) => x.author);
}

interface Shelved {
  book: { authors: string[] };
}

/**
 * The first authors of your own books that fit what you typed, with how many of their books
 * you have: best fit first, then whoever you have more of.
 */
export function libraryAuthors<T extends Shelved>(query: string, entries: T[], limit = 12): AuthorResult[] {
  const found = new Map<string, { name: string; count: number; score: number }>();
  for (const e of entries) {
    const name = e.book.authors[0]?.trim();
    if (!name) continue;
    const id = authorKey(name);
    const seen = found.get(id);
    if (seen) {
      seen.count += 1;
      continue;
    }
    const score = authorMatch(query, name);
    if (score > 0) found.set(id, { name, count: 1, score });
  }
  return [...found.values()]
    .sort((a, b) => b.score - a.score || b.count - a.count)
    .slice(0, limit)
    .map(({ name, count }) => ({ name, openLibraryKey: null, years: null, topWork: null, photoUrl: null, libraryCount: count }));
}

/**
 * Your authors first, then the catalog's that aren't already listed. A catalog record for one
 * of your authors fills in their photo, dates and id.
 */
export function mergeAuthors(mine: AuthorResult[], catalog: Author[], limit: number): AuthorResult[] {
  const byKey = new Map(catalog.map((a) => [authorKey(a.name), a]));
  const listed = new Set(mine.map((a) => authorKey(a.name)));
  return [
    ...mine.map((a) => ({ ...a, ...pickKnown(byKey.get(authorKey(a.name))) })),
    ...catalog.filter((a) => !listed.has(authorKey(a.name))).map((a) => ({ ...a, libraryCount: 0 })),
  ].slice(0, limit);
}

function pickKnown(a: Author | undefined): Partial<Author> {
  return a ? { openLibraryKey: a.openLibraryKey, years: a.years, topWork: a.topWork, photoUrl: a.photoUrl, reads: a.reads } : {};
}

/** The muted line under an author's name: "1947– · 3 books in your library", "1835–1910 · Wrote Tom Sawyer". */
export function authorLine(author: Pick<AuthorResult, "years" | "topWork" | "libraryCount">): string {
  const n = author.libraryCount;
  const what = n > 0 ? `${n} ${n === 1 ? "book" : "books"} in your library` : author.topWork ? `Wrote ${author.topWork}` : null;
  return [author.years, what].filter(Boolean).join(" · ");
}

/** Your books by this author (any of a book's authors counts), in the order they came. */
export function booksByAuthor<T extends Shelved>(entries: T[], name: string): T[] {
  const id = authorKey(name);
  return id ? entries.filter((e) => e.book.authors.some((a) => authorKey(a) === id)) : [];
}

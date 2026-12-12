import { parseOpenLibrary, type BookCandidate } from "./book-search";

/**
 * Discover: suggestion rows for the Library tab. Pure helpers (keys, parsing, ranking), so
 * they're unit-tested without the network. Network and database calls are in
 * src/lib/discovery.ts.
 */

export type RowId = "friends" | "loved" | "clubs" | "trending";

export interface OutsideRating {
  average: number;
  count: number;
  source: "Open Library" | "Google Books" | "Book Worms";
}

export interface SuggestionPerson {
  username: string;
  displayName: string;
  avatarUrl: string | null;
  /** 1-10, half stars. */
  rating: number;
}

export interface Suggestion {
  /** 'ol:OL45804W' or 'tx:<title key>': what "Not for me" stores. */
  key: string;
  /** The catalog book, when Book Worms already has it. */
  bookId: string | null;
  /** What "Want to read" adds when the book isn't in the catalog yet. */
  candidate: BookCandidate;
  /** One line on why it's here: "Maya rated it 4.5★". */
  reason: string;
  people: SuggestionPerson[];
  rating: OutsideRating | null;
  pages: number | null;
  moods: string[];
}

export interface SuggestionRow {
  id: RowId;
  title: string;
  /** Small print under the title, such as the source. */
  note: string | null;
  items: Suggestion[];
}

// ---------------------------------------------------------------------------
// Keys: the same rules as app.book_title_key / app.book_match_key in SQL
// ---------------------------------------------------------------------------

/** "The Name of the Wind: Kingkiller Chronicle" by "Patrick Rothfuss" -> "nameofthewind|rothfuss" */
export function bookTitleKey(title: string, authors: string[]): string {
  const t = title
    .trim()
    .toLowerCase()
    .replace(/\s*[:([].*$/, "")
    .replace(/^(the|a|an)\s+/, "")
    .replace(/[^\p{L}\p{N}]+/gu, "");
  const first = (authors[0] ?? "").trim();
  const surname = first.includes(",") ? first.split(",")[0] : first.replace(/^.*\s/, "");
  return `${t}|${surname.toLowerCase().replace(/[^\p{L}\p{N}]+/gu, "")}`;
}

const WORK_ID = /^OL\d+W$/;

/** The key one book has across editions: its Open Library work, else title + author. */
export function matchKey(openLibraryId: string | null | undefined, title: string, authors: string[]): string {
  return openLibraryId && WORK_ID.test(openLibraryId) ? `ol:${openLibraryId}` : `tx:${bookTitleKey(title, authors)}`;
}

/** Every key a book could be known by, so a shelf copy in another edition still matches. */
export function keysFor(openLibraryId: string | null | undefined, title: string, authors: string[]): string[] {
  const keys = [`tx:${bookTitleKey(title, authors)}`];
  if (openLibraryId && WORK_ID.test(openLibraryId)) keys.unshift(`ol:${openLibraryId}`);
  return keys;
}

// ---------------------------------------------------------------------------
// Open Library
// ---------------------------------------------------------------------------

/** Search fields for suggestion lists: the book search's, plus ratings and reading-log counts. */
export const OPEN_LIBRARY_DISCOVER_FIELDS =
  "key,title,subtitle,author_name,first_publish_year,isbn,cover_i,number_of_pages_median," +
  "ratings_average,ratings_count,want_to_read_count,already_read_count";

export interface OpenLibraryWork {
  candidate: BookCandidate;
  rating: OutsideRating | null;
  wantToRead: number | null;
}

const count = (v: unknown): number | null =>
  typeof v === "number" && Number.isFinite(v) && v >= 0 ? Math.round(v) : null;

/** Ratings need a few votes before they mean much; below this we leave the chip off. */
export const MIN_OUTSIDE_RATINGS = 10;

export function openLibraryRating(doc: Record<string, unknown>): OutsideRating | null {
  const average = typeof doc.ratings_average === "number" ? doc.ratings_average : null;
  const n = count(doc.ratings_count);
  if (average === null || n === null || n < MIN_OUTSIDE_RATINGS || average <= 0 || average > 5) return null;
  return { average: Math.round(average * 10) / 10, count: n, source: "Open Library" };
}

/**
 * Open Library search results (/search.json) or trending lists (/trending/weekly.json, whose
 * entries are under `works`) to works with their rating.
 */
export function parseOpenLibraryWorks(json: unknown): OpenLibraryWork[] {
  const body = json as { docs?: unknown; works?: unknown } | null;
  const docs = Array.isArray(body?.docs) ? body.docs : Array.isArray(body?.works) ? body.works : [];
  return docs.flatMap((raw) => {
    const doc = raw as Record<string, unknown>;
    const [candidate] = parseOpenLibrary({ docs: [doc] });
    if (!candidate?.openLibraryId || !WORK_ID.test(candidate.openLibraryId)) return [];
    return [{ candidate, rating: openLibraryRating(doc), wantToRead: count(doc.want_to_read_count) }];
  });
}

// ---------------------------------------------------------------------------
// Google Books
// ---------------------------------------------------------------------------

export interface GoogleRating extends OutsideRating {
  /** The book's Google Books page; Google asks apps to link back next to its data. */
  url: string | null;
}

export function parseGoogleRating(json: unknown): GoogleRating | null {
  const items = (json as { items?: unknown[] } | null)?.items;
  if (!Array.isArray(items)) return null;
  for (const item of items) {
    const v = ((item as { volumeInfo?: Record<string, unknown> }).volumeInfo ?? {}) as Record<string, unknown>;
    const average = typeof v.averageRating === "number" ? v.averageRating : null;
    const n = count(v.ratingsCount);
    if (average === null || n === null || n < 1 || average <= 0 || average > 5) continue;
    const link =
      typeof v.infoLink === "string" && /^https?:\/\//.test(v.infoLink) ? v.infoLink.replace(/^http:/, "https:") : null;
    return { average: Math.round(average * 10) / 10, count: n, source: "Google Books", url: link };
  }
  return null;
}

// ---------------------------------------------------------------------------
// Ranking and wording
// ---------------------------------------------------------------------------

export const stars = (rating10: number) => `${(rating10 / 2).toFixed(rating10 % 2 ? 1 : 0)}★`;

/** "Maya rated it 4.5★", "Maya and Sam loved this", "Maya, Sam and 2 others loved this". */
export function friendsReason(people: { displayName: string; rating: number }[]): string {
  if (people.length === 0) return "Loved by your friends";
  const first = people[0].displayName.split(/\s+/)[0];
  if (people.length === 1) return `${first} rated it ${stars(people[0].rating)}`;
  const second = people[1].displayName.split(/\s+/)[0];
  if (people.length === 2) return `${first} and ${second} loved this`;
  const rest = people.length - 2;
  return `${first}, ${second} and ${rest} ${rest === 1 ? "other" : "others"} loved this`;
}

/**
 * Removes what the reader has or dismissed, repeats across rows (first row wins), and
 * authors they've turned down twice or more.
 */
export function filterSuggestions(
  items: Suggestion[],
  known: Set<string>,
  mutedAuthors: Set<string>,
  seen: Set<string>,
): Suggestion[] {
  return items.filter((s) => {
    const keys = keysFor(s.candidate.openLibraryId, s.candidate.title, s.candidate.authors);
    if (keys.some((k) => known.has(k) || seen.has(k))) return false;
    const author = (s.candidate.authors[0] ?? "").toLowerCase();
    if (author && mutedAuthors.has(author)) return false;
    keys.forEach((k) => seen.add(k));
    return true;
  });
}

/** Authors the reader said "Not for me" to at least twice. */
export function mutedAuthors(dismissals: { authors: string[] }[]): Set<string> {
  const counts = new Map<string, number>();
  for (const d of dismissals) {
    const a = (d.authors[0] ?? "").toLowerCase().trim();
    if (a) counts.set(a, (counts.get(a) ?? 0) + 1);
  }
  return new Set([...counts].filter(([, n]) => n >= 2).map(([a]) => a));
}

/** Better-rated, more-read books first, without letting a 5.0 from 11 votes win. */
export function bayesianScore(r: OutsideRating | null, wantToRead: number | null = null): number {
  const prior = 3.8;
  const weight = 50;
  const base = r ? (r.average * r.count + prior * weight) / (r.count + weight) : prior - 0.3;
  return base + Math.log10(1 + (wantToRead ?? 0)) * 0.05;
}

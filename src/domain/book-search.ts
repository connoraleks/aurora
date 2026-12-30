import { cleanAuthors } from "./authors";
import { localTitle, searchResultEdition, titleKey } from "./covers";
import { workSubtitle } from "./work-language";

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
  /** Set by search when the book is already in Book Worms: the reader's own shelf status. */
  shelf?: string | null;
  /** Set by search: how many people the reader can see (friends, club members) have it. */
  knownReaders?: number;
}

/** One catalog result, told apart from the others in a list. */
export const candidateKey = (b: Pick<BookCandidate, "openLibraryId" | "googleBooksId" | "isbn13" | "title">): string => `${b.openLibraryId ?? b.googleBooksId ?? ""}-${b.isbn13 ?? b.title}`;

const clean = (value: unknown, max: number): string | null => {
  if (typeof value !== "string") return null;
  const trimmed = value.replace(/\s+/g, " ").trim();
  return trimmed ? trimmed.slice(0, max) : null;
};

const positiveInt = (value: unknown): number | null =>
  typeof value === "number" && Number.isInteger(value) && value > 0 && value < 100_000 ? value : null;

/**
 * The shortest a book can be: one folded sheet. Catalogs count an audiobook's discs or a set's
 * volumes as "pages", so anything under this is no page count. The database holds its catalog
 * to the same (books_clean_catalog_fields); comics aside, which don't come through here.
 */
export const MIN_BOOK_PAGES = 8;

/** A catalog's page count, or null when it can't be a book's pages. */
export function bookPages(value: unknown): number | null {
  const pages = positiveInt(value);
  return pages != null && pages >= MIN_BOOK_PAGES ? pages : null;
}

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
        subtitle: clean(workSubtitle(d, title, lang), 500),
        authors,
        coverUrl: edition.coverId ? `https://covers.openlibrary.org/b/id/${edition.coverId}-L.jpg` : null,
        publishedYear: positiveInt(d.first_publish_year),
        pageCount: bookPages(d.number_of_pages_median),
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
        pageCount: bookPages(v.pageCount),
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

/** How well known a search result is: readers who shelved the work on Open Library. */
export interface Popularity {
  readers: number;
  editions: number;
  /** The work's own title: search may show an edition's ("Nineteen Eighty-Four" for "1984"). */
  title: string;
  /** Readers on Hardcover, when its search knew the book (see addHardcoverReaders). */
  hardcover?: number;
}

/** Reader and edition counts from an Open Library search response, by work id. */
export function openLibraryPopularity(json: unknown): Map<string, Popularity> {
  const docs = (json as { docs?: unknown[] } | null)?.docs;
  const out = new Map<string, Popularity>();
  if (!Array.isArray(docs)) return out;
  for (const doc of docs) {
    const d = doc as Record<string, unknown>;
    if (typeof d.key !== "string") continue;
    const count = (v: unknown) => (typeof v === "number" && v > 0 ? Math.floor(v) : 0);
    out.set(d.key.replace(/^\/works\//, ""), {
      readers: count(d.readinglog_count),
      editions: count(d.edition_count),
      title: typeof d.title === "string" ? d.title : "",
    });
  }
  return out;
}

/** A book already in Book Worms, as the person searching sees it. */
export interface KnownBook {
  /** Their own shelf status, or null when it isn't in their Library. */
  shelf: string | null;
  /** Other readers they can see (friends, club members) who have it. */
  readers: number;
  /** The book their own copy is of, when they have one. */
  bookId?: string;
}

/** The tag a search result shows when it's already in Book Worms, or null. Mirrored in BookCandidate.knownLabel (iOS). */
export function knownLabel(c: Pick<BookCandidate, "shelf" | "knownReaders">): string | null {
  if (c.shelf) return "In your Library";
  const n = c.knownReaders ?? 0;
  if (n <= 0) return null;
  return n === 1 ? "1 person you know has this" : `${n} people you know have this`;
}

/** The ids a candidate can be recognised by, for the `known` map of cleanSearchResults. */
export function candidateKeys(c: Pick<BookCandidate, "openLibraryId" | "isbn13" | "googleBooksId">): string[] {
  return [c.openLibraryId && `ol:${c.openLibraryId}`, c.isbn13 && `isbn:${c.isbn13}`, c.googleBooksId && `gb:${c.googleBooksId}`].filter(
    (k): k is string => !!k,
  );
}

// Books about a book: summaries, study guides, workbooks. Catalogs are full of them, and a
// search for "Project Hail Mary" used to be more than half these.
const STUDY_AID =
  /\bsummary\s*(of|and|&|:|-)|^summary\b|\bstudy guide\b|sparknotes|spark notes|cliffs?notes|\bworkbook\b|\banalysis of\b|\btrivia\b|\bquiz(zes)?\b|conversation starters|discussion questions|reader'?s guide|\bsidekick\b|supersummary/i;
const STUDY_AID_AUTHOR = /supersummary|sparknotes|spark publishing|cliffs ?notes|bookhabits|bookrags|instaread|readtrepreneur|quick ?read|summary/i;
// Several books sold as one: fine to find, but below the single books.
const BUNDLE = /\bbox(ed)? set\b|\bcollection\b|\bomnibus\b|\btrilogy\b|\bcomplete series\b|\b\d+[- ]books?\b|\bbooks? \d+\s*[-–&]\s*\d+|\(series\)| \/ /i;
// A publisher or studio where the author should be: a stray catalog record, not another book.
const NOT_AN_AUTHOR = /\b(publishing|publishers?|press|media|entertainment|bros|studios?|books|out of print|staff|editors?|entangled|anonymous|unknown)\b/i;
const SMALL_WORDS = new Set(["a", "an", "and", "the", "of", "in", "to"]);

/**
 * titleKey with apostrophes dropped instead of splitting the word, the way people type:
 * "Assassin's Apprentice" is "assassins apprentice", not "assassin s apprentice", so a search
 * typed without the apostrophe still matches it (and matches "Assassins' Apprentice" too).
 */
function wordKey(text: string): string {
  return titleKey(text.replace(/['’ʼ‘`´]/g, ""));
}

/** "Fourth Wing (Special Edition)" and "Project Hail Mary: A Novel" are the plain title. */
function baseTitleKey(title: string): string {
  const plain = title.replace(/\s*[([][^)\]]*[)\]]\s*$/g, "").replace(/\s*[:\-–]\s*a novel\s*$/i, "");
  const key = wordKey(plain) || wordKey(title);
  // "Pride & Prejudice" is "Pride and Prejudice".
  return key.split(" ").filter((t) => !SMALL_WORDS.has(t)).join(" ") || key;
}

const surnameKey = (author: string | undefined) => titleKey(author ?? "").split(" ").filter(Boolean).pop() ?? "";

/** The words of a search that a result has to contain ("Pride & Prejudice" matches "pride and prejudice"). */
const queryTokens = (query: string) => wordKey(query).split(" ").filter((t) => t && !SMALL_WORDS.has(t));

/** Whether a result contains every word that was typed (as the start of a word), in its titles or authors. */
function matchesQuery(tokens: readonly string[], c: BookCandidate, workTitle = ""): boolean {
  const haystack = ` ${wordKey([c.title, workTitle, c.subtitle ?? "", ...c.authors].join(" "))} `;
  return tokens.length > 0 && tokens.every((t) => haystack.includes(` ${t}`));
}

/**
 * The same search with its last word treated as the start of a word, for search-as-you-type:
 * catalogs match whole words only, so "doctor slee" finds nothing until "sleep" is finished.
 * Null when the last word is complete (a trailing space), when it's all there is and too short,
 * or the search is an ISBN. Open Library (Solr) syntax, built only from letters and digits.
 */
export function prefixQuery(query: string): string | null {
  if (toIsbn13(query) || /\s$/.test(query)) return null;
  const words = titleKey(query).split(" ").filter(Boolean);
  const last = words[words.length - 1];
  if (!last || !/\p{L}/u.test(last)) return null;
  // One or two letters are too few for the catalog to expand ("doctor sl*" times out): search
  // the finished words, and let cleanSearchResults keep the titles with a word starting "sl".
  if (last.length < 3) return words.length > 1 ? words.slice(0, -1).join(" ") : null;
  return `title:(${[...words.slice(0, -1), `${last}*`].join(" ")})`;
}

/** Two result lists as one, taking turns, without repeating a work. */
export function interleaveCandidates(a: readonly BookCandidate[], b: readonly BookCandidate[]): BookCandidate[] {
  const out: BookCandidate[] = [];
  const seen = new Set<string>();
  for (let i = 0; i < Math.max(a.length, b.length); i++) {
    for (const c of [a[i], b[i]]) {
      if (!c) continue;
      const key = c.openLibraryId ?? c.googleBooksId ?? `${c.title}|${c.authors[0] ?? ""}`;
      if (seen.has(key)) continue;
      seen.add(key);
      out.push(c);
    }
  }
  return out;
}

/** Whether any result contains every word that was typed. */
export function anyMatch(query: string, candidates: readonly BookCandidate[], popularity: ReadonlyMap<string, Popularity> = new Map()): boolean {
  const tokens = queryTokens(query);
  return candidates.some((c) => matchesQuery(tokens, c, c.openLibraryId ? popularity.get(c.openLibraryId)?.title : ""));
}

/**
 * Whether a result holds every word that was typed, the last one as a whole word. While the
 * last word may still be half-typed, "roadside pic" matching "Roadside Pics & Picks" doesn't
 * mean the exact search found the book: the as-you-type search (Roadside Picnic) is the one
 * to wait for. A trailing space means the word is finished, so anyMatch is enough then.
 */
export function wholeWordMatch(
  query: string,
  candidates: readonly BookCandidate[],
  popularity: ReadonlyMap<string, Popularity> = new Map(),
): boolean {
  const tokens = queryTokens(query);
  const last = tokens[tokens.length - 1];
  if (!last) return false;
  return candidates.some((c) => {
    const workTitle = c.openLibraryId ? popularity.get(c.openLibraryId)?.title : "";
    if (!matchesQuery(tokens, c, workTitle)) return false;
    const haystack = ` ${wordKey([c.title, workTitle ?? "", c.subtitle ?? "", ...c.authors].join(" "))} `;
    return haystack.includes(` ${last} `);
  });
}

/** A book from Hardcover's search: used to cross-check, never shown as a result itself. */
export interface HardcoverHit {
  title: string;
  authors: string[];
  isbns: string[];
  /** Readers who shelved it on Hardcover. */
  readers: number;
}

/**
 * The documents in Hardcover's `search { results }`. The shape isn't documented beyond "result
 * objects from Typesense", so this accepts a JSON string or object, a `hits` list or a plain
 * list, and documents wrapped in `document` or not.
 */
export function hardcoverDocuments(results: unknown): Record<string, unknown>[] {
  let value = results;
  if (typeof value === "string") {
    try {
      value = JSON.parse(value);
    } catch {
      return [];
    }
  }
  const list = Array.isArray(value) ? value : (value as { hits?: unknown } | null)?.hits;
  if (!Array.isArray(list)) return [];
  return list.flatMap((item) => {
    const wrapped = (item as { document?: unknown } | null)?.document;
    const d = (wrapped && typeof wrapped === "object" ? wrapped : item) as Record<string, unknown> | null;
    return d && typeof d === "object" ? [d] : [];
  });
}

/** Hardcover's book search as hits. */
export function parseHardcoverSearch(results: unknown): HardcoverHit[] {
  const strings = (v: unknown) => (Array.isArray(v) ? v.filter((x): x is string => typeof x === "string" && !!x.trim()) : []);
  return hardcoverDocuments(results).flatMap((d) => {
    const title = clean(d.title, 500);
    if (!title) return [];
    return [
      {
        title,
        authors: strings(d.author_names).slice(0, 5),
        isbns: strings(d.isbns).flatMap((i) => toIsbn13(i) ?? []),
        readers: typeof d.users_count === "number" && d.users_count > 0 ? Math.floor(d.users_count) : 0,
      },
    ];
  });
}

const sameBook = (c: BookCandidate, hit: HardcoverHit) =>
  (!!c.isbn13 && hit.isbns.includes(c.isbn13)) ||
  (baseTitleKey(c.title) === baseTitleKey(hit.title) && !!surnameKey(c.authors[0]) && hit.authors.some((a) => surnameKey(a) === surnameKey(c.authors[0])));

/**
 * Cross-check results against Hardcover: a result Hardcover's readers shelved gets that count
 * (in place, on `popularity`), which lifts the book people actually read above lookalikes.
 */
export function addHardcoverReaders(candidates: readonly BookCandidate[], popularity: Map<string, Popularity>, hits: readonly HardcoverHit[]) {
  for (const c of candidates) {
    if (!c.openLibraryId) continue;
    const hit = hits.find((h) => sameBook(c, h));
    if (!hit?.readers) continue;
    const p = popularity.get(c.openLibraryId) ?? { readers: 0, editions: 0, title: "" };
    popularity.set(c.openLibraryId, { ...p, hardcover: Math.max(p.hardcover ?? 0, hit.readers) });
  }
}

/** Below this many Hardcover readers a hit is too obscure to trust as "what they meant". */
const CORRECTION_READERS = 20;

/**
 * A better search to run when nothing matched what was typed (a typo: "hary poter"):
 * the title and author of the book Hardcover's typo-tolerant search thinks they meant.
 * Null when the results already match, for an ISBN, or when Hardcover has nothing well known.
 */
export function correctedQuery(query: string, candidates: readonly BookCandidate[], popularity: ReadonlyMap<string, Popularity>, hits: readonly HardcoverHit[]): string | null {
  if (toIsbn13(query)) return null;
  if (anyMatch(query, candidates, popularity)) return null;
  const top = hits[0];
  if (!top || top.readers < CORRECTION_READERS) return null;
  const fixed = `${top.title} ${top.authors[0] ?? ""}`.trim();
  return titleKey(fixed) === titleKey(query) ? null : fixed;
}

/** Tag results with what the reader and the people they know already have (see KnownBook). */
export function tagKnownBooks(results: readonly BookCandidate[], known: ReadonlyMap<string, KnownBook>): BookCandidate[] {
  return results.map((c) => {
    for (const key of candidateKeys(c)) {
      const k = known.get(key);
      if (k) return { ...c, shelf: k.shelf, knownReaders: k.readers };
    }
    return c;
  });
}

/** The key a search is saved under: what was typed, tidied, per language. Null when not worth saving. */
export function searchCacheKey(query: string, lang: string): string | null {
  const q = query.toLowerCase().replace(/\s+/g, " ").trimStart().slice(0, 120);
  if (q.trim().length < 2) return null;
  return `${lang}|${q}`;
}

/** What was typed, as the title index compares it: lower-case letters and digits. Null when too short. */
export function indexQueryKey(query: string): string | null {
  if (toIsbn13(query)) return null;
  const key = titleKey(query).slice(0, 120);
  return key.replace(/ /g, "").length >= 2 ? key : null;
}

/** A row of our own title index (table book_titles). */
export interface TitleIndexRow {
  key: string;
  lang: string;
  title: string;
  subtitle: string | null;
  authors: string[];
  cover_url: string | null;
  published_year: number | null;
  page_count: number | null;
  isbn13: string | null;
  open_library_id: string | null;
  google_books_id: string | null;
  readers: number;
  search_key: string;
}

/** Fewer readers than this and a book isn't worth suggesting ahead of the catalog. */
const INDEX_MIN_READERS = 5;

/**
 * The rows a search answer adds to the title index: catalog books with an author that people
 * actually read. Everything else stays findable through the full search.
 */
export function titleIndexRows(results: readonly BookCandidate[], popularity: ReadonlyMap<string, Popularity>, lang: string): TitleIndexRow[] {
  return results.flatMap((c) => {
    if (!c.openLibraryId || !/^OL\d+W$/.test(c.openLibraryId) || !c.authors.length) return [];
    const p = popularity.get(c.openLibraryId);
    const readers = (p?.readers ?? 0) + (p?.hardcover ?? 0);
    if (readers < INDEX_MIN_READERS) return [];
    if (STUDY_AID.test(`${c.title} ${c.subtitle ?? ""}`) || c.authors.some((a) => STUDY_AID_AUTHOR.test(a))) return [];
    return [
      {
        key: `${lang}|ol:${c.openLibraryId}`,
        lang,
        title: c.title,
        subtitle: c.subtitle,
        authors: c.authors,
        cover_url: c.coverUrl?.startsWith("https://") ? c.coverUrl : null,
        published_year: c.publishedYear,
        page_count: c.pageCount,
        isbn13: c.isbn13,
        open_library_id: c.openLibraryId,
        google_books_id: null,
        readers: Math.min(readers, 2_000_000_000),
        search_key: titleKey(`${c.title} ${c.authors.join(" ")}`).slice(0, 1200),
      },
    ];
  });
}

/** Rows of the title index as search results, one per title and author. */
export function parseTitleIndexRows(rows: unknown): BookCandidate[] {
  if (!Array.isArray(rows)) return [];
  const seen = new Set<string>();
  return rows.flatMap((row) => {
    const r = row as Partial<TitleIndexRow> | null;
    const title = clean(r?.title, 500);
    if (!r || !title) return [];
    const authors = Array.isArray(r.authors) ? r.authors.filter((a): a is string => typeof a === "string" && !!a.trim()) : [];
    const same = `${baseTitleKey(title)}|${surnameKey(authors[0])}`;
    if (seen.has(same)) return [];
    seen.add(same);
    return [
      {
        title,
        subtitle: clean(r.subtitle, 500),
        authors,
        coverUrl: typeof r.cover_url === "string" && r.cover_url.startsWith("https://") ? r.cover_url : null,
        publishedYear: positiveInt(r.published_year),
        pageCount: bookPages(r.page_count),
        isbn13: toIsbn13(r.isbn13),
        openLibraryId: clean(r.open_library_id, 40),
        googleBooksId: clean(r.google_books_id, 40),
      },
    ];
  });
}

/**
 * Turn raw catalog results into a list a reader can pick from:
 * - books about a book (summaries, study guides) are left out unless that's what was typed;
 * - one row per book: catalogs hold stray copies of popular books (no author, a publisher as
 *   author, a special edition), and each would save as a separate book, splitting a club.
 *   The copy already in Book Worms wins (so everyone lands on the same book), then the one
 *   the most readers shelved;
 * - best-known first, by readers (Open Library's, Hardcover's, and the people you know);
 *   loose hits that don't match what was typed are dropped when something does match;
 * - coverless rows nobody has shelved are dropped when there are real matches.
 * An ISBN search is left alone: the reader asked for that exact edition.
 */
export function cleanSearchResults(
  query: string,
  results: readonly BookCandidate[],
  options: { popularity?: ReadonlyMap<string, Popularity>; known?: ReadonlyMap<string, KnownBook>; limit?: number } = {},
): BookCandidate[] {
  const { popularity = new Map<string, Popularity>(), known = new Map<string, KnownBook>(), limit = 12 } = options;
  const knownOf = (c: BookCandidate): KnownBook | null => {
    for (const key of candidateKeys(c)) {
      const k = known.get(key);
      if (k) return k;
    }
    return null;
  };
  const tag = (c: BookCandidate): BookCandidate => {
    const k = knownOf(c);
    return k ? { ...c, shelf: k.shelf, knownReaders: k.readers } : c;
  };
  if (toIsbn13(query)) return dedupeCandidates([...results]).slice(0, limit).map(tag);

  const wantsAid = STUDY_AID.test(query);
  const wantsBundle = BUNDLE.test(query);
  const queryKey = titleKey(query);
  const tokens = queryTokens(query);
  const pop = (c: BookCandidate) => (c.openLibraryId ? popularity.get(c.openLibraryId) : undefined);

  // Exact repeats go first, keeping the copy already in Book Worms; each keeps the catalog's rank.
  const position = new Map(results.map((c, i) => [c, i]));
  const inAppFirst = [...results].sort((a, b) => Number(!!knownOf(b)) - Number(!!knownOf(a)));
  const rows = dedupeCandidates(inAppFirst)
    .sort((a, b) => position.get(a)! - position.get(b)!)
    .filter((c) => wantsAid || !(STUDY_AID.test(`${c.title} ${c.subtitle ?? ""}`) || c.authors.some((a) => STUDY_AID_AUTHOR.test(a))))
    .map((c, rank) => {
      const p = pop(c);
      const matches = matchesQuery(tokens, c, p?.title);
      const readers = p?.readers ?? 0;
      const k = knownOf(c);
      const bundle = !wantsBundle && BUNDLE.test(c.title);
      return {
        c,
        readers,
        matches,
        // In Book Worms already, or a book Hardcover's readers know: never clutter.
        inApp: !!k,
        trusted: !!k || (p?.hardcover ?? 0) > 0,
        key: baseTitleKey(c.title),
        score:
          (matches ? 3 : 0) +
          Math.log10(readers + 1) +
          0.5 * Math.log10((p?.hardcover ?? 0) + 1) +
          (k ? 0.5 : 0) -
          rank * 0.05 -
          (bundle ? 1.5 : 0),
      };
    });

  // One row per title: keep the copy already in Book Worms, else the one the most readers
  // shelved, and another book that happens to share the title (a different author with
  // readers of their own).
  type Row = (typeof rows)[number];
  const beats = (a: Row, b: Row) => (a.inApp !== b.inApp ? a.inApp : a.readers > b.readers);
  const best = new Map<string, Row>();
  for (const row of rows) {
    const top = best.get(row.key);
    if (!top || beats(row, top)) best.set(row.key, row);
  }
  const kept = rows.filter((row) => {
    const top = best.get(row.key)!;
    if (row === top) return true;
    const author = row.c.authors[0];
    if (!author || NOT_AN_AUTHOR.test(author)) return false;
    const surname = surnameKey(author);
    if (surname === surnameKey(top.c.authors[0])) return false;
    // Typed the author's name: they want this one, however obscure.
    if (surname && ` ${queryKey} `.includes(` ${surname} `)) return true;
    return row.readers >= 3 && row.readers >= top.readers * 0.01;
  });

  // When something matches what was typed, the catalog's loose full-text hits (a study guide's
  // subject, a word in a description) go; other books by a matching author stay (sequels).
  const matchAuthors = new Set(kept.filter((row) => row.matches).map((row) => surnameKey(row.c.authors[0])).filter(Boolean));
  const relevant = kept.some((row) => row.matches)
    ? kept.filter((row) => row.matches || matchAuthors.has(surnameKey(row.c.authors[0])))
    : kept;

  relevant.sort((a, b) => b.score - a.score);
  // Next to a book people know, a coverless record nobody shelved is catalog clutter.
  const someKnown = relevant.some((row) => row.readers >= 20 || row.trusted);
  return relevant
    .filter((row) => !someKnown || row.trusted || row.readers >= 3 || !!row.c.coverUrl)
    .slice(0, limit)
    .map((row) => tag(row.c));
}

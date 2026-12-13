import { cleanAuthors } from "./authors";
import { localTitle, searchResultEdition, titleKey } from "./covers";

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

/** How well known a search result is: readers who shelved the work on Open Library. */
export interface Popularity {
  readers: number;
  editions: number;
  /** The work's own title: search may show an edition's ("Nineteen Eighty-Four" for "1984"). */
  title: string;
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

/** "Fourth Wing (Special Edition)" and "Project Hail Mary: A Novel" are the plain title. */
function baseTitleKey(title: string): string {
  const plain = title.replace(/\s*[([][^)\]]*[)\]]\s*$/g, "").replace(/\s*[:\-–]\s*a novel\s*$/i, "");
  const key = titleKey(plain) || titleKey(title);
  // "Pride & Prejudice" is "Pride and Prejudice".
  return key.split(" ").filter((t) => !SMALL_WORDS.has(t)).join(" ") || key;
}

const surnameKey = (author: string | undefined) => titleKey(author ?? "").split(" ").filter(Boolean).pop() ?? "";

/**
 * Turn raw catalog results into a list a reader can pick from:
 * - books about a book (summaries, study guides) are left out unless that's what was typed;
 * - one row per book: catalogs hold stray copies of popular books (no author, a publisher as
 *   author, a special edition), and each would save as a separate book, splitting a club;
 * - best-known first, by readers; loose hits that don't match what was typed are dropped
 *   when something does match;
 * - coverless rows nobody has shelved are dropped when there are real matches.
 * An ISBN search is left alone: the reader asked for that exact edition.
 */
export function cleanSearchResults(
  query: string,
  results: readonly BookCandidate[],
  popularity: ReadonlyMap<string, Popularity> = new Map(),
  limit = 12,
): BookCandidate[] {
  if (toIsbn13(query)) return dedupeCandidates([...results]).slice(0, limit);

  const wantsAid = STUDY_AID.test(query);
  const wantsBundle = BUNDLE.test(query);
  const queryKey = titleKey(query);
  // "Pride & Prejudice" matches "pride and prejudice".
  const tokens = queryKey.split(" ").filter((t) => t && !SMALL_WORDS.has(t));
  const readersOf = (c: BookCandidate) => (c.openLibraryId ? popularity.get(c.openLibraryId)?.readers ?? 0 : 0);

  const rows = dedupeCandidates([...results])
    .filter((c) => wantsAid || !(STUDY_AID.test(`${c.title} ${c.subtitle ?? ""}`) || c.authors.some((a) => STUDY_AID_AUTHOR.test(a))))
    .map((c, position) => {
      const workTitle = c.openLibraryId ? popularity.get(c.openLibraryId)?.title ?? "" : "";
      const haystack = ` ${titleKey([c.title, workTitle, c.subtitle ?? "", ...c.authors].join(" "))} `;
      const matches = tokens.length > 0 && tokens.every((t) => haystack.includes(` ${t}`));
      const readers = readersOf(c);
      const bundle = !wantsBundle && BUNDLE.test(c.title);
      return {
        c,
        readers,
        matches,
        key: baseTitleKey(c.title),
        score: (matches ? 3 : 0) + Math.log10(readers + 1) - position * 0.05 - (bundle ? 1.5 : 0),
      };
    });

  // One row per title: keep the copy the most readers shelved, and another book that happens
  // to share the title (a different author with readers of their own).
  const best = new Map<string, (typeof rows)[number]>();
  for (const row of rows) {
    const top = best.get(row.key);
    if (!top || row.readers > top.readers) best.set(row.key, row);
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
  const known = (relevant[0]?.readers ?? 0) >= 20 || relevant.some((row) => row.readers >= 20);
  return relevant
    .filter((row) => !known || row.readers >= 3 || !!row.c.coverUrl)
    .slice(0, limit)
    .map((row) => row.c);
}

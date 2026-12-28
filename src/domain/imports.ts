// Reading history imports: export files turned into rows the database's import_book() takes.
// Pure, so it's unit-tested without the network; src/lib/imports.ts does the matching.

import { cleanAuthors, nameKey } from "./authors";
import type { BookCandidate } from "./book-search";
import { MIN_BOOK_PAGES, toIsbn13 } from "./book-search";
import { titleKey } from "./covers";
import { csvRecords, CsvTooLargeError } from "./csv";

export type ImportSource = "goodreads" | "storygraph" | "hardcover" | "audible";
export type ImportPace = "slow" | "medium" | "fast";
export type ImportStatus = "want_to_read" | "reading" | "finished" | "did_not_finish";
export type ImportFormat = "physical" | "ebook" | "audiobook";

/** One book from an export, in Book Worms' terms. */
export interface ImportRow {
  /** The source's own book id (Goodreads "Book Id", "Hardcover Book ID"), when it has one. */
  sourceId: string | null;
  title: string;
  authors: string[];
  isbn13: string | null;
  pageCount: number | null;
  publishedYear: number | null;
  seriesName: string | null;
  seriesPosition: number | null;
  status: ImportStatus;
  /** 1–10 (half stars). */
  rating: number | null;
  startedOn: string | null;
  finishedOn: string | null;
  readCount: number | null;
  format: ImportFormat | null;
  review: string | null;
  reviewHasSpoilers: boolean;
  /** The reader's own shelves or tags, to become Book Worms custom shelves. */
  shelves: string[];
  /** The reader's moods and pace for the book (StoryGraph), in Book Worms' own words. */
  moods?: string[];
  pace?: ImportPace | null;
  /** Audible's id for the audiobook (Audible imports). */
  asin?: string | null;
  /** The audiobook's length (Audible imports). */
  audioSeconds?: number | null;
  /** How far through a book still being listened to (Audible imports). */
  progressPercent?: number | null;
}

export interface ParsedExport {
  source: ImportSource;
  rows: ImportRow[];
  /** Lines that had no title (or weren't books). */
  skipped: number;
}

export class ImportFileError extends Error {}

/** Which site an export came from, by its header row (any order, any case). */
export function detectSource(headers: readonly string[]): ImportSource | null {
  const seen = new Set(headers.map((h) => h.trim().toLowerCase()));
  const has = (h: string) => seen.has(h);
  if (has("book id") && has("exclusive shelf")) return "goodreads";
  if (has("read status") && (has("isbn/uid") || has("star rating"))) return "storygraph";
  // Hardcover's export and its own "custom import" file share one set of columns.
  if (has("title") && has("status") && (has("hardcover book id") || has("review slate") || (has("date finished") && has("lists")))) return "hardcover";
  return null;
}

export function parseExport(text: string): ParsedExport {
  let parsed: ReturnType<typeof csvRecords>;
  try {
    parsed = csvRecords(text);
  } catch (error) {
    if (error instanceof CsvTooLargeError) {
      throw new ImportFileError(`That file is bigger than any export we know (${error.message}). Choose the file Goodreads, StoryGraph, Hardcover or Amazon gave you.`);
    }
    throw error;
  }
  const { headers, records } = parsed;
  const source = detectSource(headers);
  if (source === "goodreads") return { source, ...goodreadsRows(records) };
  if (source === "hardcover") return { source, ...hardcoverRows(records) };
  if (source === "storygraph") return { source, ...storygraphRows(records) };
  throw new ImportFileError(NOT_AN_EXPORT);
}

export const NOT_AN_EXPORT =
  "That file doesn't look like a Goodreads, StoryGraph, Hardcover or Audible export. Choose the file one of them gave you.";

// ---------------------------------------------------------------------------
// Goodreads
// ---------------------------------------------------------------------------

const BUILT_IN_SHELVES = new Set(["read", "currently-reading", "to-read"]);
const DNF_SHELF = /^(did[-_ ]?not[-_ ]?finish(ed)?|dnf|abandoned|gave[-_ ]?up|unfinished|not[-_ ]?finished)$/i;
const PAUSED_SHELF = /^(paused|on[-_ ]?hold)$/i;

/** Goodreads wraps ISBNs as ="0441172717" so spreadsheets keep the zeros. */
const unwrap = (value: string | undefined) => (value ?? "").trim().replace(/^="?/, "").replace(/"$/, "").trim();

const toInt = (value: string | undefined, min: number, max: number): number | null => {
  const n = Number.parseInt(unwrap(value), 10);
  return Number.isFinite(n) && n >= min && n <= max ? n : null;
};

/** "2023/05/14", "2023-05-14" or "2023/5/4" to ISO, or null. */
export function exportDate(value: string | undefined): string | null {
  const m = /^(\d{4})[/-](\d{1,2})[/-](\d{1,2})/.exec((value ?? "").trim());
  if (!m) return null;
  const [y, mo, d] = [Number(m[1]), Number(m[2]), Number(m[3])];
  const date = new Date(Date.UTC(y, mo - 1, d));
  if (date.getUTCFullYear() !== y || date.getUTCMonth() !== mo - 1 || date.getUTCDate() !== d) return null;
  return date.toISOString().slice(0, 10);
}

/** "Leviathan Wakes (The Expanse, #1)" → title "Leviathan Wakes", series "The Expanse", 1. */
export function splitSeries(title: string): { title: string; seriesName: string | null; seriesPosition: number | null } {
  const m = /^(.*\S)\s*\(([^()]+?),?\s*#\s*([\d.]+)(?:-[\d.]+)?\)\s*$/.exec(title);
  if (!m) return { title: title.trim(), seriesName: null, seriesPosition: null };
  const position = Number.parseFloat(m[3]);
  return {
    title: m[1].trim(),
    seriesName: m[2].trim() || null,
    seriesPosition: Number.isFinite(position) && position >= 0 && position < 10000 ? position : null,
  };
}

// Free samples shelved as their own editions: "SAMPLER ONLY: Catching Fire", "Catching Fire (Sampler)".
const SAMPLE_PREFIX = /^(?:sampler only|sampler|free sampler|free preview|preview|excerpt|sneak peek)\s*[:\-–—]\s*/i;
const SAMPLE_SUFFIX = /\s*[([](?:free\s+)?(?:sampler|sample|preview|excerpt|sneak peek)(?:\s+edition)?[)\]]\s*$/i;

/** The title without a sample-edition label, and whether there was one. */
export function stripSampleLabel(title: string): { title: string; sample: boolean } {
  const cleaned = title.replace(SAMPLE_PREFIX, "").replace(SAMPLE_SUFFIX, "").trim();
  return cleaned && cleaned !== title.trim() ? { title: cleaned, sample: true } : { title: title.trim(), sample: false };
}

/**
 * How a book was read, from the edition it's shelved under. A paper edition says nothing: these
 * sites shelve the paperback for a book heard or read on a phone too, so it's left open for the
 * reader to say. An ebook or audiobook edition is one somebody picked.
 */
export function formatFromBinding(binding: string | undefined): ImportFormat | null {
  const b = (binding ?? "").toLowerCase();
  if (!b) return null;
  if (/audio|audible|mp3|\bcd\b|cassette/.test(b)) return "audiobook";
  if (/kindle|ebook|e-book|nook|kobo|digital|epub|electronic/.test(b)) return "ebook";
  return null;
}

/** Goodreads reviews are HTML-ish: <br/> for line breaks, entities, the odd tag. */
export function cleanReview(html: string | undefined): string | null {
  // Cut first: only 5000 characters are kept, and the patterns below must never see a huge cell.
  const text = (html ?? "")
    .slice(0, 20_000)
    .replace(/<br\s*\/?>/gi, "\n")
    .replace(/<\/p>\s*<p[^>]*>/gi, "\n\n")
    .replace(/<\/div>\s*<div[^>]*>/gi, "\n")
    .replace(/<[^<>]*>/g, "")
    .replace(/&nbsp;/g, " ")
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">")
    .replace(/&#(\d+);/g, (_, n: string) => String.fromCodePoint(Number(n)))
    .replace(/&amp;/g, "&")
    .replace(/[ \t]+\n/g, "\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
  return text ? text.slice(0, 5000) : null;
}

/** "fantasy, to-read, favourites" minus the built-in and status shelves. */
function customShelves(value: string | undefined, exclusive: string): string[] {
  return [
    ...new Set(
      (value ?? "")
        .split(",")
        .map((s) => s.trim())
        .filter((s) => s && s.length <= 60 && !BUILT_IN_SHELVES.has(s) && s !== exclusive && !DNF_SHELF.test(s) && !PAUSED_SHELF.test(s)),
    ),
  ].slice(0, 20);
}

export function goodreadsRows(records: Record<string, string>[]): { rows: ImportRow[]; skipped: number } {
  const rows: ImportRow[] = [];
  let skipped = 0;
  for (const r of records) {
    const rawTitle = (r["Title"] ?? "").replace(/\s+/g, " ").trim();
    if (!rawTitle) {
      skipped += 1;
      continue;
    }
    // A sample edition's ISBN and page count are the sample's: match the real book by title instead.
    const { title: unlabeled, sample } = stripSampleLabel(rawTitle);
    const { title, seriesName, seriesPosition } = splitSeries(unlabeled);
    const exclusive = (r["Exclusive Shelf"] ?? "").trim();
    const status: ImportStatus =
      exclusive === "read"
        ? "finished"
        : exclusive === "currently-reading" || PAUSED_SHELF.test(exclusive)
          ? "reading"
          : DNF_SHELF.test(exclusive)
            ? "did_not_finish"
            : "want_to_read";
    const shelves = customShelves(r["Bookshelves"], exclusive);
    // A custom exclusive shelf ("owned-unread") also becomes a shelf of its own.
    if (exclusive && !BUILT_IN_SHELVES.has(exclusive) && !DNF_SHELF.test(exclusive) && !PAUSED_SHELF.test(exclusive) && exclusive.length <= 60 && !shelves.includes(exclusive)) {
      shelves.unshift(exclusive);
    }
    const stars = toInt(r["My Rating"], 1, 5);
    const author = (r["Author"] ?? "").replace(/\s+/g, " ").trim();
    const format = formatFromBinding(r["Binding"]);
    const pages = sample ? null : toInt(r["Number of Pages"], MIN_BOOK_PAGES, 50_000);
    const readCount = toInt(r["Read Count"], 0, 1000);
    const review = cleanReview(r["My Review"]);
    const sourceId = /^\d{1,15}$/.test((r["Book Id"] ?? "").trim()) ? r["Book Id"].trim() : null;
    rows.push({
      sourceId,
      title: title.slice(0, 500),
      authors: author ? cleanAuthors([author]) : [],
      isbn13: sample ? null : (toIsbn13(unwrap(r["ISBN13"])) ?? toIsbn13(unwrap(r["ISBN"]))),
      pageCount: pages,
      publishedYear: toInt(r["Original Publication Year"], 1, 3000) ?? toInt(r["Year Published"], 1, 3000),
      seriesName,
      seriesPosition,
      status,
      rating: stars ? stars * 2 : null,
      startedOn: null,
      finishedOn: status === "finished" ? exportDate(r["Date Read"]) : null,
      readCount: status === "finished" ? Math.max(readCount ?? 1, 1) : readCount || null,
      format,
      review,
      reviewHasSpoilers: review ? /^true$/i.test((r["Spoiler"] ?? "").trim()) : false,
      shelves,
    });
  }
  return { rows, skipped };
}

// ---------------------------------------------------------------------------
// Hardcover and StoryGraph
// ---------------------------------------------------------------------------

/** A record's cells by lower-cased header, so a column still reads if its capitals change. */
function cells(record: Record<string, string>): (name: string) => string {
  const byKey = new Map(Object.entries(record).map(([k, v]) => [k.trim().toLowerCase(), v]));
  return (name) => (byKey.get(name.toLowerCase()) ?? "").trim();
}

const NAME_SUFFIX = /^(jr|sr|ii|iii|iv|ph\.?d|m\.?d|esq)\.?$/i;
const WRITER_ROLE = /author|writer|creator/i;

/**
 * "Hanne Soberg, Lea Marchetti (Illustrator)" → ["Hanne Soberg"]. Narrators, translators and
 * other credits are dropped unless nobody else is named; "King, Jr." stays one name.
 */
export function splitAuthors(value: string): string[] {
  const names: string[] = [];
  for (const part of value.split(",").map((p) => p.replace(/\s+/g, " ").trim()).filter(Boolean)) {
    if (names.length && NAME_SUFFIX.test(part)) names[names.length - 1] += `, ${part}`;
    else names.push(part);
  }
  const credited = names.map((n) => {
    const m = /^(.*\S)\s*\(([^()]+)\)$/.exec(n);
    return m ? { name: m[1], writer: WRITER_ROLE.test(m[2]) } : { name: n, writer: true };
  });
  const writers = credited.filter((c) => c.writer);
  return cleanAuthors((writers.length ? writers : credited).map((c) => c.name.slice(0, 200))).slice(0, 10);
}

/** Every date in a cell ("2020-01-05,2024-02-20", "2023/05/01-2023/05/14"), in order, as ISO. */
function datesIn(value: string): string[] {
  return (value.match(/\d{4}[/-]\d{1,2}[/-]\d{1,2}/g) ?? []).map((d) => exportDate(d)).filter((d): d is string => d !== null);
}

/** A 0.25–5 star rating as Book Worms' 1–10 half stars. */
function starRating(value: string): number | null {
  const stars = Number.parseFloat(value);
  if (!Number.isFinite(stars) || stars <= 0 || stars > 5) return null;
  return Math.min(10, Math.max(1, Math.round(stars * 2)));
}

/** Lists or tags ("Owned, Favourites (#3)") as shelf names, with "Owned" added for owned copies. */
function shelfNames(value: string, owned: boolean): string[] {
  const names = value
    .split(",")
    .map((s) => s.replace(/\s*\(#\s*[\d.]+\)\s*$/, "").replace(/\s+/g, " ").trim())
    .filter((s) => s && s.length <= 60);
  if (owned && !names.some((n) => n.toLowerCase() === "owned")) names.push("Owned");
  const seen = new Set<string>();
  return names.filter((n) => !seen.has(n.toLowerCase()) && seen.add(n.toLowerCase())).slice(0, 20);
}

const yes = (value: string) => /^(true|yes|y|1)$/i.test(value);

const HARDCOVER_STATUS: Record<string, ImportStatus> = {
  read: "finished",
  "currently reading": "reading",
  reading: "reading",
  paused: "reading",
  "want to read": "want_to_read",
  "did not finish": "did_not_finish",
  dnf: "did_not_finish",
};

/** Hardcover's "Harbour Lights (#2.0)": the first series named, and the book's place in it. */
function hardcoverSeries(value: string): { seriesName: string | null; seriesPosition: number | null } {
  const m = /^\s*(.+?)\s*\(#\s*([\d.]+)\)/.exec(value);
  if (!m) return { seriesName: value.replace(/\s+/g, " ").trim().slice(0, 300) || null, seriesPosition: null };
  const position = Number.parseFloat(m[2]);
  return { seriesName: m[1].slice(0, 300), seriesPosition: Number.isFinite(position) && position >= 0 && position < 10000 ? position : null };
}

function hardcoverFormat(media: string, binding: string): ImportFormat | null {
  const m = media.toLowerCase();
  if (/audio/.test(m)) return "audiobook";
  if (/e-?book|digital/.test(m)) return "ebook";
  return formatFromBinding(binding);
}

/**
 * Hardcover's library export (Title, Author, Series, Status, … Review Slate). Every read is a
 * pair in "Date Started" / "Date Finished"; the latest is the one kept, and the pairs are counted.
 */
export function hardcoverRows(records: Record<string, string>[]): { rows: ImportRow[]; skipped: number } {
  const rows: ImportRow[] = [];
  let skipped = 0;
  for (const record of records) {
    const cell = cells(record);
    const { title: unlabeled, sample } = stripSampleLabel(cell("Title").replace(/\s+/g, " "));
    const statusText = cell("Status").toLowerCase();
    // "None" and "Ignored" books sit in lists without being on a shelf: nothing to bring.
    if (!unlabeled || !statusText || statusText === "none" || statusText === "ignored") {
      skipped += 1;
      continue;
    }
    const status = HARDCOVER_STATUS[statusText] ?? "want_to_read";
    const started = cell("Date Started").split(",").map((d) => exportDate(d.trim()));
    const finished = cell("Date Finished").split(",").map((d) => exportDate(d.trim()));
    const reads = finished.filter((d): d is string => d !== null);
    const finishedOn = status === "finished" && reads.length ? reads.reduce((a, b) => (a > b ? a : b)) : null;
    // The start that goes with that finish; for a book still being read, the latest start.
    let startedOn = finishedOn ? (started[finished.indexOf(finishedOn)] ?? null) : null;
    if (status !== "finished") startedOn = started.filter((d): d is string => d !== null).pop() ?? null;
    if (startedOn && finishedOn && startedOn > finishedOn) startedOn = null;
    const format = hardcoverFormat(cell("Media"), cell("Binding"));
    const review = cleanReview(cell("Review").replace(/\\n/g, "\n"));
    const id = cell("Hardcover Book ID");
    rows.push({
      sourceId: /^\d{1,12}$/.test(id) ? id : null,
      title: unlabeled.slice(0, 500),
      authors: splitAuthors(cell("Author")),
      isbn13: sample ? null : (toIsbn13(unwrap(cell("ISBN 13"))) ?? toIsbn13(unwrap(cell("ISBN 10")))),
      pageCount: sample ? null : toInt(cell("Pages"), MIN_BOOK_PAGES, 50_000),
      publishedYear: toInt(cell("Publish Date").slice(0, 4), 1, 3000),
      ...hardcoverSeries(cell("Series")),
      status,
      rating: starRating(cell("Rating")),
      startedOn,
      finishedOn,
      readCount: status === "finished" ? Math.max(reads.length, 1) : reads.length || null,
      format,
      review,
      reviewHasSpoilers: review ? yes(cell("Review Contains Spoilers")) : false,
      shelves: shelfNames(cell("Lists"), yes(cell("Owned"))),
    });
  }
  return { rows, skipped };
}

const STORYGRAPH_STATUS: Record<string, ImportStatus> = {
  read: "finished",
  "currently-reading": "reading",
  paused: "reading",
  "did-not-finish": "did_not_finish",
  dnf: "did_not_finish",
  "to-read": "want_to_read",
};

export const MOODS = [
  "adventurous", "challenging", "dark", "emotional", "funny", "hopeful", "informative",
  "inspiring", "lighthearted", "mysterious", "reflective", "relaxing", "sad", "tense",
] as const;

/**
 * StoryGraph's library export (Title, Authors, ISBN/UID, Format, Read Status, … Owned?).
 * "Dates Read" lists every read as start-end; ratings come in quarter stars.
 */
export function storygraphRows(records: Record<string, string>[]): { rows: ImportRow[]; skipped: number } {
  const rows: ImportRow[] = [];
  let skipped = 0;
  for (const record of records) {
    const cell = cells(record);
    const { title: unlabeled, sample } = stripSampleLabel(cell("Title").replace(/\s+/g, " "));
    if (!unlabeled) {
      skipped += 1;
      continue;
    }
    const { title, seriesName, seriesPosition } = splitSeries(unlabeled);
    const status = STORYGRAPH_STATUS[cell("Read Status").toLowerCase().replace(/[\s_]+/g, "-")] ?? "want_to_read";
    // Each read is "start-end", or one date when only the end (or, mid-read, the start) is known.
    const reads = cell("Dates Read").split(",").map(datesIn).filter((r) => r.length > 0);
    const ends = reads.map((r) => r[r.length - 1]);
    let finishedOn: string | null = null;
    let startedOn: string | null = null;
    if (status === "finished") {
      finishedOn = exportDate(cell("Last Date Read")) ?? (ends.length ? ends.reduce((a, b) => (a > b ? a : b)) : null);
      const read = reads.find((r) => r.length > 1 && r[r.length - 1] === finishedOn);
      startedOn = read ? read[0] : null;
    } else {
      startedOn = reads.length ? reads[reads.length - 1][0] : null;
    }
    if (startedOn && finishedOn && startedOn > finishedOn) startedOn = null;
    const readCount = toInt(cell("Read Count"), 0, 1000);
    const review = cleanReview(cell("Review"));
    const moods = cell("Moods").toLowerCase().split(",").map((m) => m.trim());
    const pace = cell("Pace").toLowerCase();
    rows.push({
      sourceId: null,
      title: title.slice(0, 500),
      authors: splitAuthors(cell("Authors")),
      isbn13: sample ? null : toIsbn13(unwrap(cell("ISBN/UID"))),
      pageCount: null,
      publishedYear: null,
      seriesName,
      seriesPosition,
      status,
      rating: starRating(cell("Star Rating")),
      startedOn,
      finishedOn,
      readCount: status === "finished" ? Math.max(readCount ?? 1, 1) : readCount || null,
      format: formatFromBinding(cell("Format")),
      review,
      reviewHasSpoilers: false,
      shelves: shelfNames(cell("Tags"), yes(cell("Owned?"))),
      moods: MOODS.filter((m) => moods.includes(m)).slice(0, 5),
      pace: pace === "slow" || pace === "medium" || pace === "fast" ? pace : null,
    });
  }
  return { rows, skipped };
}

// ---------------------------------------------------------------------------
// Summary and options
// ---------------------------------------------------------------------------

export interface ExportSummary {
  total: number;
  finished: number;
  reading: number;
  wantToRead: number;
  didNotFinish: number;
  reviews: number;
  shelves: number;
}

export function summarize(rows: readonly ImportRow[]): ExportSummary {
  return {
    total: rows.length,
    finished: rows.filter((r) => r.status === "finished").length,
    reading: rows.filter((r) => r.status === "reading").length,
    wantToRead: rows.filter((r) => r.status === "want_to_read").length,
    didNotFinish: rows.filter((r) => r.status === "did_not_finish").length,
    reviews: rows.filter((r) => r.review).length,
    shelves: new Set(rows.flatMap((r) => r.shelves.map((s) => s.toLowerCase()))).size,
  };
}

export interface ImportOptions {
  wantToRead: boolean;
  reviews: boolean;
}

/** The rows to send, with the reader's choices applied. */
export function applyOptions(rows: readonly ImportRow[], options: ImportOptions): ImportRow[] {
  return rows
    .filter((r) => options.wantToRead || r.status !== "want_to_read")
    .map((r) => (options.reviews ? r : { ...r, review: null, reviewHasSpoilers: false }));
}

// ---------------------------------------------------------------------------
// Matching by title and author
// ---------------------------------------------------------------------------

const ARTICLE = /^(the|a|an) /;

/** Title without subtitle, series note, punctuation or a leading article. */
export function matchTitle(title: string): string {
  return titleKey(splitSeries(title).title.split(/[:(]/)[0].replace(/&/g, " and ")).replace(ARTICLE, "");
}

function surname(name: string): string {
  const parts = nameKey(name).split(" ").filter(Boolean);
  return parts[parts.length - 1] ?? "";
}

/** 0–1: how alike two titles are. Subtitle and series differences barely count. */
export function titleSimilarity(a: string, b: string): number {
  const x = matchTitle(a);
  const y = matchTitle(b);
  if (!x || !y) return 0;
  if (x === y) return 1;
  if (x.startsWith(`${y} `) || y.startsWith(`${x} `)) return 0.85;
  const xs = new Set(x.split(" "));
  const ys = new Set(y.split(" "));
  const shared = [...xs].filter((w) => ys.has(w)).length;
  return shared / new Set([...xs, ...ys]).size;
}

/** 0–1: 1 when any author's surname matches, 0.5 when the row has no author to compare. */
export function authorSimilarity(rowAuthors: readonly string[], candidateAuthors: readonly string[]): number {
  if (rowAuthors.length === 0) return 0.5;
  if (candidateAuthors.length === 0) return 0.3;
  const theirs = new Set(candidateAuthors.map(surname).filter(Boolean));
  return rowAuthors.some((a) => theirs.has(surname(a))) ? 1 : 0;
}

export const SURE = 0.9;
export const MAYBE = 0.65;

export function matchScore(row: Pick<ImportRow, "title" | "authors">, c: Pick<BookCandidate, "title" | "authors">): number {
  return titleSimilarity(row.title, c.title) * 0.65 + authorSimilarity(row.authors, c.authors) * 0.35;
}

export type MatchKind = "isbn" | "sure" | "unsure" | "own";

/** The best candidate and how sure we are; "own" means keep the export's details. */
export function pickMatch(row: ImportRow, candidates: readonly BookCandidate[]): { kind: MatchKind; candidate: BookCandidate | null } {
  let best: BookCandidate | null = null;
  let bestScore = 0;
  for (const c of candidates) {
    const score = matchScore(row, c);
    if (score > bestScore) {
      best = c;
      bestScore = score;
    }
  }
  if (!best || bestScore < MAYBE) return { kind: "own", candidate: null };
  return { kind: bestScore >= SURE ? "sure" : "unsure", candidate: best };
}

/** import_book()'s row: the export's reading details with the matched book's catalog details. */
export function toImportPayload(row: ImportRow, match: { kind: MatchKind; candidate: BookCandidate | null }, source: ImportSource) {
  const c = match.candidate;
  // A title match lends its ids, cover and year, but the name stays the reader's own: catalogs
  // can hold an edition in another script or casing ("Death's end" by 刘慈欣 for Death's End by Cixin Liu).
  return {
    title: row.title,
    authors: row.authors.length ? row.authors : (c?.authors ?? []),
    isbn13: c ? (c.isbn13 ?? null) : row.isbn13,
    goodreads_id: source === "goodreads" ? row.sourceId : null,
    hardcover_id: source === "hardcover" ? row.sourceId : null,
    open_library_id: c?.openLibraryId ?? null,
    google_books_id: c?.googleBooksId ?? null,
    cover_url: c?.coverUrl ?? null,
    page_count: c?.pageCount ?? row.pageCount,
    published_year: c?.publishedYear ?? row.publishedYear,
    series_name: row.seriesName,
    series_position: row.seriesPosition,
    external_id: row.sourceId ?? row.asin ?? null,
    audible_asin: row.asin ?? null,
    audio_seconds: row.audioSeconds ?? null,
    progress_percent: row.progressPercent ?? null,
    status: row.status,
    rating: row.rating,
    started_on: row.startedOn,
    finished_on: row.finishedOn,
    read_count: row.readCount,
    format: row.format,
    total_pages: row.format === "audiobook" ? null : row.pageCount,
    review: row.review,
    review_has_spoilers: row.reviewHasSpoilers,
    shelves: row.shelves,
    moods: row.moods ?? [],
    pace: row.pace ?? null,
    needs_check: match.kind === "unsure",
    original: { title: row.title, authors: row.authors, pages: row.pageCount },
  };
}

export const SOURCE_LABEL: Record<ImportSource, string> = {
  goodreads: "Goodreads",
  storygraph: "StoryGraph",
  hardcover: "Hardcover",
  audible: "Audible",
};

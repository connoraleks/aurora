// The Audible part of Amazon's "Request your data" download, turned into import rows.
//
// Amazon emails a zip (Audible.zip, sometimes saved as "File_000" with no extension) that holds
// a library list (Library.csv: title, authors, series, length, purchase date, finished…) and a
// listening log (Listening History.csv: one row per stretch of listening, with the day, time
// spent, positions and ASIN). Amazon doesn't document the columns and they have shifted between
// exports, so columns are found by name with several spellings, and each file works alone.
// Pure, so it's unit-tested without the network.

import { ASIN } from "./audible";
import { CSV_LIMITS, csvRecords, CsvTooLargeError } from "./csv";
import { ImportFileError, splitAuthors, stripSampleLabel, type ImportRow, type ParsedExport } from "./imports";
import { decodeText, isZip, readZip, ZipError } from "./zip";

/** The shelf every imported Audible book joins, so the reader can still see what they own there. */
export const AUDIBLE_SHELF = "Audible library";
/** Started long ago and never finished: kept out of "Reading" so it doesn't fill up. */
export const STARTED_SHELF = "Started on Audible";
/** A book last heard more than this long before the newest listen in the file isn't "Reading". */
const STALE_DAYS = 120;
/** A listening log is far longer than a library list. */
const MAX_LISTENING_ROWS = 300_000;

/** "Is Finished" → "isfinished": columns compared without case, spaces or punctuation. */
const key = (header: string) => header.toLowerCase().replace(/[^a-z0-9]/g, "");

type Cols = Record<string, string[]>;

const LIBRARY: Cols = {
  title: ["title", "producttitle", "productname", "booktitle", "name", "itemtitle"],
  subtitle: ["subtitle", "productsubtitle"],
  authors: ["authors", "author", "authorname", "authornames", "authorsname", "contributors"],
  asin: ["asin", "productasin", "itemasin", "parentasin", "productid"],
  finished: ["isfinished", "finished", "markedasfinished", "markasfinished", "finishedstatus", "listeningstatus", "status", "readstatus"],
  // Read for completeness of detection only: buying a book isn't starting it.
  added: ["purchasedate", "dateadded", "dateacquired", "acquireddate", "acquisitiondate", "orderdate", "purchasedatetime", "dateaddedtolibrary", "libraryadddate", "purchasedon", "dateofpurchase"],
  series: ["series", "seriesname", "seriestitle", "seriesprimary"],
  seriesPosition: ["seriesposition", "seriessequence", "seriesnumber", "sequence", "booknumber", "seriesorder"],
  length: ["lengthminutes", "lengthinminutes", "runtimeminutes", "runtimelengthmin", "runtime", "length", "duration", "totallength", "productlength"],
  rating: ["rating", "myrating", "yourrating", "overallrating", "ratingoverall", "customerrating", "ratingvalue"],
  percent: ["percentcomplete", "percentcompleted", "percentfinished", "progress", "progresspercent", "percentlistened", "listeningprogress"],
  type: ["ownershiptype", "contenttype", "producttype", "audiotype", "contentdeliverytype", "deliverytype", "itemtype", "type"],
};

const LISTENING: Cols = {
  title: LIBRARY.title,
  asin: LIBRARY.asin,
  day: ["startdate", "listeningdate", "date", "eventdate", "startdatetime", "starttime", "starttimestamp", "eventstarttime", "eventtimestamp", "sessiondate", "day", "eventdatetime"],
  duration: ["eventdurationmilliseconds", "durationmilliseconds", "durationinmilliseconds", "durationms", "listeningdurationmilliseconds", "listeningdurationms", "durationseconds", "durationminutes", "listeningduration", "timespent", "timelistened", "listeningtime", "duration", "eventduration"],
  start: ["startpositionmilliseconds", "startpositionms", "startpositionseconds", "startposition", "positionstart"],
  end: ["endpositionmilliseconds", "endpositionms", "endpositionseconds", "endposition", "positionend", "lastposition", "position"],
  type: LIBRARY.type,
};

/** For each field, the real header that holds it (first spelling found wins). */
function resolve(headers: readonly string[], cols: Cols): Record<string, string | null> {
  const byKey = new Map(headers.map((h) => [key(h), h]));
  return Object.fromEntries(Object.entries(cols).map(([field, names]) => [field, names.map((n) => byKey.get(n)).find(Boolean) ?? null]));
}

export type AudibleFileKind = "library" | "listening";

/** Which Audible file a CSV is, by its name and columns; null when it isn't one we read. */
export function audibleFileKind(name: string, headers: readonly string[]): AudibleFileKind | null {
  const keys = new Set(headers.map(key));
  const has = (cols: string[]) => cols.some((c) => keys.has(c));
  const base = (name.split("/").pop() ?? "").toLowerCase();
  const titled = has(LIBRARY.title) || has(LIBRARY.asin);
  if (!titled) return null;
  const listening = (has(LISTENING.start) || has(LISTENING.end) || has(LISTENING.duration)) && has(LISTENING.day);
  if (/listen/.test(base)) return listening || has(LISTENING.day) ? "listening" : null;
  if (/librar/.test(base)) return "library";
  if (listening) return "listening";
  // A bare library list: an ASIN with a title, or the library's own columns.
  if (has(LIBRARY.asin) && has(LIBRARY.title)) return "library";
  if (has(LIBRARY.title) && (has(LIBRARY.authors) || has(LIBRARY.added)) && (has(LIBRARY.finished) || has(LIBRARY.length))) return "library";
  return null;
}

/** A day as ISO: "2024-05-14", "2024-05-14T08:00:00Z", "2024-05-14 08:00", "05/14/2024". */
export function audibleDay(value: string | undefined): string | null {
  const text = (value ?? "").trim();
  let y: number, m: number, d: number;
  const iso = /^(\d{4})-(\d{1,2})-(\d{1,2})/.exec(text) ?? /^(\d{4})\/(\d{1,2})\/(\d{1,2})/.exec(text);
  const us = /^(\d{1,2})\/(\d{1,2})\/(\d{4})/.exec(text);
  if (iso) [y, m, d] = [Number(iso[1]), Number(iso[2]), Number(iso[3])];
  else if (us) [y, m, d] = [Number(us[3]), Number(us[1]), Number(us[2])];
  else if (/^\d{12,13}$/.test(text)) {
    // Milliseconds since 1970.
    const date = new Date(Number(text));
    return Number.isNaN(date.getTime()) ? null : date.toISOString().slice(0, 10);
  } else return null;
  const date = new Date(Date.UTC(y, m - 1, d));
  if (y < 1995 || date.getUTCFullYear() !== y || date.getUTCMonth() !== m - 1 || date.getUTCDate() !== d) return null;
  return date.toISOString().slice(0, 10);
}

/**
 * A length or position in seconds. Clock forms ("10:05:00"), words ("10 hrs and 5 mins") and
 * bare numbers, whose unit comes from the column's name (…Milliseconds, …Minutes) or, failing
 * that, `fallback`.
 */
export function audibleSeconds(value: string | undefined, header: string | null, fallback: "ms" | "min"): number | null {
  const text = (value ?? "").trim().toLowerCase();
  if (!text) return null;
  const clock = /^(\d+):(\d{1,2})(?::(\d{1,2}))?(?:\.\d+)?$/.exec(text);
  if (clock) {
    const [a, b, c] = [Number(clock[1]), Number(clock[2]), clock[3] === undefined ? null : Number(clock[3])];
    return c === null ? a * 60 + b : a * 3600 + b * 60 + c;
  }
  const hours = /(\d+(?:\.\d+)?)\s*(?:h|hr|hrs|hour|hours)\b/.exec(text);
  const minutes = /(\d+(?:\.\d+)?)\s*(?:m|min|mins|minute|minutes)\b/.exec(text);
  const secs = /(\d+(?:\.\d+)?)\s*(?:s|sec|secs|second|seconds)\b/.exec(text);
  if (hours || minutes || secs) {
    return Math.round(Number(hours?.[1] ?? 0) * 3600 + Number(minutes?.[1] ?? 0) * 60 + Number(secs?.[1] ?? 0));
  }
  const n = Number(text.replace(/,/g, ""));
  if (!Number.isFinite(n) || n < 0) return null;
  const k = key(header ?? "");
  if (/milli|ms$/.test(k)) return Math.round(n / 1000);
  if (/second|secs?$/.test(k)) return Math.round(n);
  if (/minute|min$/.test(k)) return Math.round(n * 60);
  if (/hour|hrs?$/.test(k)) return Math.round(n * 3600);
  return Math.round(fallback === "ms" ? n / 1000 : n * 60);
}

const NOT_A_BOOK = /sample|preview|trailer|podcast|episode|^ad$|advert/i;

/** "Project Hail Mary (Unabridged)" → "Project Hail Mary". Part labels stay; the ASIN joins parts. */
function cleanTitle(value: string): { title: string; sample: boolean } {
  const { title, sample } = stripSampleLabel(value.replace(/\s+/g, " "));
  return { title: title.replace(/\s*[([](un)?abridged[)\]]\s*$/i, "").trim(), sample };
}

const asinOf = (value: string | undefined) => {
  const v = (value ?? "").trim().toUpperCase();
  return ASIN.test(v) ? v : null;
};

const truthy = (value: string) => /^(true|yes|y|1|finished|complete|completed|done)$/i.test(value.trim());

interface Book {
  asin: string | null;
  title: string;
  authors: string[];
  seriesName: string | null;
  seriesPosition: number | null;
  seconds: number | null;
  finished: boolean;
  percent: number | null;
  rating: number | null;
  firstDay: string | null;
  lastDay: string | null;
  furthest: number;
  heard: number;
}

const blank = (asin: string | null, title: string): Book => ({
  asin,
  title,
  authors: [],
  seriesName: null,
  seriesPosition: null,
  seconds: null,
  finished: false,
  percent: null,
  rating: null,
  firstDay: null,
  lastDay: null,
  furthest: 0,
  heard: 0,
});

/** Books keyed by ASIN, or by title when a row has none. */
type Books = Map<string, Book>;
const bookKey = (asin: string | null, title: string) => asin ?? `t:${title.toLowerCase()}`;

function addLibrary(books: Books, records: Record<string, string>[]): number {
  if (!records.length) return 0;
  const col = resolve(Object.keys(records[0]), LIBRARY);
  const get = (r: Record<string, string>, field: string) => (col[field] ? (r[col[field]!] ?? "").trim() : "");
  let skipped = 0;
  for (const r of records) {
    const { title, sample } = cleanTitle(get(r, "title"));
    const asin = asinOf(get(r, "asin"));
    if ((!title && !asin) || sample || NOT_A_BOOK.test(get(r, "type"))) {
      skipped += 1;
      continue;
    }
    const k = bookKey(asin, title);
    const book = books.get(k) ?? blank(asin, title);
    if (title && !book.title) book.title = title;
    if (!book.authors.length) book.authors = splitAuthors(get(r, "authors").replace(/\s*[;|]\s*/g, ", "));
    const series = get(r, "series");
    if (series && !book.seriesName) {
      // "The Expanse, Book 1" or "The Expanse #1" in one cell, or the number in its own column.
      const m = /^(.*?)[,\s]*(?:book|#|no\.?)\s*([\d.]+)\s*$/i.exec(series);
      book.seriesName = (m ? m[1] : series).trim().slice(0, 300) || null;
      const pos = Number.parseFloat(get(r, "seriesPosition") || (m ? m[2] : ""));
      book.seriesPosition = Number.isFinite(pos) && pos >= 0 && pos < 10000 ? pos : null;
    }
    book.seconds ??= audibleSeconds(get(r, "length"), col.length, "min");
    const finished = get(r, "finished");
    if (finished && truthy(finished)) book.finished = true;
    const percent = Number.parseFloat(get(r, "percent").replace("%", ""));
    if (Number.isFinite(percent) && percent >= 0) book.percent = Math.min(100, percent <= 1 && /\./.test(get(r, "percent")) ? percent * 100 : percent);
    const stars = Number.parseFloat(get(r, "rating"));
    if (Number.isFinite(stars) && stars > 0 && stars <= 5) book.rating = Math.min(10, Math.max(1, Math.round(stars * 2)));
    books.set(k, book);
  }
  return skipped;
}

function addListening(books: Books, records: Record<string, string>[]): number {
  if (!records.length) return 0;
  const col = resolve(Object.keys(records[0]), LISTENING);
  const get = (r: Record<string, string>, field: string) => (col[field] ? (r[col[field]!] ?? "").trim() : "");
  let skipped = 0;
  for (const r of records) {
    const { title, sample } = cleanTitle(get(r, "title"));
    const asin = asinOf(get(r, "asin"));
    const day = audibleDay(get(r, "day"));
    if ((!title && !asin) || sample || NOT_A_BOOK.test(get(r, "type"))) {
      skipped += 1;
      continue;
    }
    const k = bookKey(asin, title);
    const book = books.get(k) ?? blank(asin, title);
    if (title && !book.title) book.title = title;
    const heard = audibleSeconds(get(r, "duration"), col.duration, "ms") ?? 0;
    const end = audibleSeconds(get(r, "end"), col.end, "ms") ?? 0;
    const start = audibleSeconds(get(r, "start"), col.start, "ms") ?? 0;
    book.heard += heard;
    book.furthest = Math.max(book.furthest, end, start);
    if (day && (heard > 0 || end > start)) {
      if (!book.firstDay || day < book.firstDay) book.firstDay = day;
      if (!book.lastDay || day > book.lastDay) book.lastDay = day;
    }
    books.set(k, book);
  }
  return skipped;
}

const daysBetween = (a: string, b: string) => (Date.parse(b) - Date.parse(a)) / 86_400_000;

/** A book's import row: finished, reading (heard lately), or want to read (owned, not started). */
function toRow(book: Book, newestDay: string | null): ImportRow {
  const share = book.seconds && book.furthest ? (book.furthest / book.seconds) * 100 : null;
  const percent = book.percent ?? share;
  const finished = book.finished || (percent !== null && percent >= 98);
  const started = book.heard >= 60 || book.furthest >= 60 || (percent ?? 0) >= 1;
  const recent = !!book.lastDay && !!newestDay && daysBetween(book.lastDay, newestDay) <= STALE_DAYS;
  const status = finished ? "finished" : started && recent ? "reading" : "want_to_read";
  const shelves = [AUDIBLE_SHELF];
  if (!finished && started && !recent) shelves.push(STARTED_SHELF);
  const finishedOn = finished ? book.lastDay : null;
  const startedOn = status === "want_to_read" ? null : book.firstDay;
  return {
    sourceId: null,
    asin: book.asin,
    title: book.title.slice(0, 500),
    authors: book.authors,
    isbn13: null,
    pageCount: null,
    publishedYear: null,
    seriesName: book.seriesName,
    seriesPosition: book.seriesPosition,
    status,
    rating: book.rating,
    startedOn: startedOn && finishedOn && startedOn > finishedOn ? null : startedOn,
    finishedOn,
    readCount: finished ? 1 : null,
    format: "audiobook",
    review: null,
    reviewHasSpoilers: false,
    shelves,
    audioSeconds: book.seconds && book.seconds > 0 && book.seconds < 1_000_000 ? book.seconds : null,
    progressPercent: status === "reading" && percent !== null ? Math.max(0, Math.min(99, Math.floor(percent))) : null,
  };
}

/** Library and listening CSVs (either may be missing) as one list of books. */
export function audibleRows(files: { kind: AudibleFileKind; records: Record<string, string>[] }[]): { rows: ImportRow[]; skipped: number } {
  const books: Books = new Map();
  let skipped = 0;
  // The library first, so its titles and authors name the books the log refers to.
  for (const f of files.filter((f) => f.kind === "library")) skipped += addLibrary(books, f.records);
  for (const f of files.filter((f) => f.kind === "listening")) skipped += addListening(books, f.records);
  const days = [...books.values()].map((b) => b.lastDay).filter((d): d is string => d !== null);
  const newest = days.length ? days.reduce((a, b) => (a > b ? a : b)) : null;
  const rows = [...books.values()].filter((b) => b.title || b.asin).map((b) => toRow({ ...b, title: b.title || b.asin! }, newest));
  return { rows, skipped };
}

export const NOT_AUDIBLE = "That zip doesn't hold Audible's library or listening history. Choose the Audible file Amazon sent you.";

function records(text: string, maxRows: number) {
  try {
    return csvRecords(text, maxRows);
  } catch (error) {
    if (error instanceof CsvTooLargeError) throw new ImportFileError(`That file is bigger than any export we know (${error.message}).`);
    throw error;
  }
}

/** One CSV on its own: Audible's library or listening history, or null when it's neither. */
export function audibleCsv(name: string, text: string): ParsedExport | null {
  const firstLine = text.slice(0, 4000).split(/\r?\n/, 1)[0] ?? "";
  const headers = records(firstLine, 0).headers;
  const kind = audibleFileKind(name, headers);
  if (!kind) return null;
  const parsed = records(text, kind === "listening" ? MAX_LISTENING_ROWS : CSV_LIMITS.rows);
  return { source: "audible", ...audibleRows([{ kind, records: parsed.records }]) };
}

/** Amazon's Audible zip (or a bigger Amazon zip with Audible's inside). */
export async function audibleZip(bytes: Uint8Array, depth = 0): Promise<ParsedExport> {
  let entries;
  try {
    entries = await readZip(bytes, (name) => /\.(csv|zip)$/i.test(name) && !/(^|\/)__macosx\//i.test(name));
  } catch (error) {
    if (error instanceof ZipError) throw new ImportFileError(error.message);
    throw error;
  }
  const files: { kind: AudibleFileKind; records: Record<string, string>[] }[] = [];
  for (const entry of entries) {
    if (/\.zip$/i.test(entry.name)) {
      // Amazon's full download nests each service's zip; only Audible's is any use.
      if (depth === 0 && /audible/i.test(entry.name) && isZip(entry.bytes)) return audibleZip(entry.bytes, 1);
      continue;
    }
    const text = decodeText(entry.bytes);
    const kind = audibleFileKind(entry.name, records(text.split(/\r?\n/, 1)[0] ?? "", 0).headers);
    if (!kind) continue;
    files.push({ kind, records: records(text, kind === "listening" ? MAX_LISTENING_ROWS : CSV_LIMITS.rows).records });
  }
  if (!files.length) throw new ImportFileError(NOT_AUDIBLE);
  return { source: "audible", ...audibleRows(files) };
}

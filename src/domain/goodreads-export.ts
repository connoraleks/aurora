// A reader's library as a Goodreads-format CSV, the file Goodreads' own import takes (and
// StoryGraph and Hardcover accept too). Pure, so it's unit-tested without the database.

export interface ExportEntry {
  status: "want_to_read" | "reading" | "finished" | "did_not_finish";
  format: "physical" | "ebook" | "audiobook" | null;
  /** 1–10 half stars. */
  rating: number | null;
  review: string | null;
  review_has_spoilers: boolean;
  finished_on: string | null;
  created_at: string;
  read_count: number | null;
  total_pages: number | null;
  book: {
    title: string;
    authors: string[];
    isbn13: string | null;
    goodreads_id: string | null;
    page_count: number | null;
    published_year: number | null;
    series_name: string | null;
    series_position: number | string | null;
  };
  /** Names of the reader's custom shelves this book is on. */
  shelves: string[];
}

export const GOODREADS_COLUMNS = [
  "Book Id",
  "Title",
  "Author",
  "Author l-f",
  "Additional Authors",
  "ISBN",
  "ISBN13",
  "My Rating",
  "Average Rating",
  "Publisher",
  "Binding",
  "Number of Pages",
  "Year Published",
  "Original Publication Year",
  "Date Read",
  "Date Added",
  "Bookshelves",
  "Bookshelves with positions",
  "Exclusive Shelf",
  "My Review",
  "Spoiler",
  "Private Notes",
  "Read Count",
  "Owned Copies",
] as const;

const EXCLUSIVE: Record<ExportEntry["status"], string> = {
  finished: "read",
  reading: "currently-reading",
  want_to_read: "to-read",
  did_not_finish: "did-not-finish",
};

const BINDING: Record<NonNullable<ExportEntry["format"]>, string> = {
  physical: "Paperback",
  ebook: "Kindle Edition",
  audiobook: "Audiobook",
};

/**
 * Text from the catalog or a reader, made safe to open in a spreadsheet: a cell that starts
 * with =, +, -, @, a tab or a carriage return would run as a formula, so it gets a leading '.
 */
export function plainText(value: string): string {
  return /^[=+\-@\t\r]/.test(value) ? `'${value}` : value;
}

/** One CSV cell, quoted when it has to be. */
export function csvCell(value: string | number | null | undefined): string {
  const s = value == null ? "" : String(value);
  return /[",\r\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}

const slash = (iso: string | null) => (iso && /^\d{4}-\d{2}-\d{2}/.test(iso) ? iso.slice(0, 10).replace(/-/g, "/") : "");

/** "Brandon Sanderson" → "Sanderson, Brandon" (last word as the surname). */
function lastFirst(name: string): string {
  const parts = name.trim().split(/\s+/);
  return parts.length < 2 ? name.trim() : `${parts[parts.length - 1]}, ${parts.slice(0, -1).join(" ")}`;
}

/** Goodreads shelf names are lowercase with dashes. */
export function shelfSlug(name: string): string {
  return name
    .trim()
    .toLowerCase()
    .replace(/[^\p{L}\p{N}]+/gu, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 60);
}

function titleWithSeries(b: ExportEntry["book"]): string {
  if (!b.series_name) return b.title;
  const n = b.series_position == null ? null : Number(b.series_position);
  return n != null && Number.isFinite(n) && n > 0 ? `${b.title} (${b.series_name}, #${n})` : b.title;
}

export function goodreadsRow(e: ExportEntry): string[] {
  const b = e.book;
  const exclusive = EXCLUSIVE[e.status];
  const shelves = [...new Set([exclusive, ...e.shelves.map(shelfSlug).filter(Boolean)])];
  const author = b.authors[0] ?? "";
  const review = e.review ? e.review.replace(/\r?\n/g, "<br/>") : "";
  return [
    plainText(b.goodreads_id ?? ""),
    plainText(titleWithSeries(b)),
    plainText(author),
    plainText(author ? lastFirst(author) : ""),
    plainText(b.authors.slice(1).join(", ")),
    "",
    // Goodreads' own ="…" form, so spreadsheets keep the leading digits. Only ever 13 digits.
    b.isbn13 && /^\d{13}$/.test(b.isbn13) ? `="${b.isbn13}"` : '=""',
    // Goodreads takes whole stars; a half star rounds up.
    e.rating ? String(Math.ceil(e.rating / 2)) : "0",
    "",
    "",
    e.format ? BINDING[e.format] : "",
    String(e.total_pages ?? b.page_count ?? ""),
    String(b.published_year ?? ""),
    String(b.published_year ?? ""),
    e.status === "finished" ? slash(e.finished_on) : "",
    slash(e.created_at),
    plainText(shelves.join(", ")),
    plainText(shelves.map((s, i) => `${s} (#${i + 1})`).join(", ")),
    exclusive,
    plainText(review),
    e.review && e.review_has_spoilers ? "true" : "",
    "",
    String(e.read_count ?? (e.status === "finished" ? 1 : 0)),
    "0",
  ];
}

export function toGoodreadsCsv(entries: readonly ExportEntry[]): string {
  const lines = [GOODREADS_COLUMNS.join(","), ...entries.map((e) => goodreadsRow(e).map(csvCell).join(","))];
  return `${lines.join("\r\n")}\r\n`;
}

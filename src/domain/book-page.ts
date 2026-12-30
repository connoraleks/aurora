import { percentText } from "./progress";
import { counted, firstName, listed, listedShort } from "./words";

// The book page: shared rules for the website and the iPhone app
// (ios/Aurora/Domain/BookPage.swift mirrors these).

const MAX_DESCRIPTION = 4000;

/**
 * Tidies a catalog description into plain paragraphs. Open Library descriptions carry
 * markdown links, source notes ("([source][1])") and "Also contained in" trailers; Google
 * Books ones carry HTML tags. Returns null when nothing readable is left.
 */
export function cleanDescription(raw: unknown): string | null {
  const text = typeof raw === "string" ? raw : raw && typeof raw === "object" && typeof (raw as { value?: unknown }).value === "string" ? (raw as { value: string }).value : null;
  if (!text) return null;
  let s = text.replace(/\r\n?/g, "\n");
  // Google Books: paragraphs and line breaks become new lines, every other tag goes.
  s = s.replace(/<\s*(br|\/p|\/div|\/li)\s*\/?>/gi, "\n").replace(/<[^>]{1,200}>/g, "");
  s = s
    .replace(/&amp;/g, "&")
    .replace(/&quot;/g, '"')
    .replace(/&#0?39;|&apos;/g, "'")
    .replace(/&nbsp;/g, " ")
    .replace(/&lt;/g, "<")
    .replace(/&gt;/g, ">");
  // Open Library: everything after a rule is notes ("Also contained in", link lists).
  s = s.split(/\n\s*(?:-{4,}|_{4,}|\*{4,})\s*(?:\n|$)/)[0];
  s = s
    .split("\n")
    // Reference definitions ("[1]: https://…") and source lines.
    .filter((line) => !/^\s*\[[^\]]{1,40}\]:\s*\S+/.test(line) && !/^\s*\(?\s*\[?source\b/i.test(line))
    .join("\n");
  s = s
    .replace(/\(\s*\[source\]\[\d+\]\s*\)/gi, "")
    .replace(/\[([^\]]{1,300})\]\((?:https?:\/\/)[^)\s]{1,500}\)/g, "$1")
    .replace(/\[([^\]]{1,300})\]\[\d*\]/g, "$1")
    .replace(/(\*\*|__)(.+?)\1/g, "$2")
    .replace(/(^|[\s(])[*_]([^*_\n]{1,300})[*_](?=[\s).,;:!?]|$)/g, "$1$2");
  s = s
    .split("\n")
    .map((line) => line.replace(/[ \t]+/g, " ").trim())
    .join("\n")
    .replace(/\n{3,}/g, "\n\n")
    .trim();
  if (s.length < 20) return null;
  if (s.length <= MAX_DESCRIPTION) return s;
  // Cut at the last sentence that fits.
  const cut = s.slice(0, MAX_DESCRIPTION);
  const end = Math.max(cut.lastIndexOf(". "), cut.lastIndexOf(".\n"), cut.lastIndexOf("! "), cut.lastIndexOf("? "));
  return (end > MAX_DESCRIPTION * 0.6 ? cut.slice(0, end + 1) : cut.trimEnd() + "…").trim();
}

/** Small words English leans on, without the ones other languages also have ("in", "is", "a", "for", "her", "as", "he"). */
const ENGLISH_WORDS = new Set(
  "the and of to with from his she it its this that they their you your who whose which when what where by be are but not have been will at than about into my our we him two after before only can could would how were if".split(" "),
);

/**
 * Whether a description is written in English, the app's language. Catalogs keep one text for
 * all of a book's editions, in whatever language it was typed. Even a short English blurb full
 * of names has two of these words, and they are a twelfth of it or more; other languages stay
 * near none.
 */
export function isEnglish(text: string): boolean {
  const words = text.toLowerCase().match(/\p{L}+/gu) ?? [];
  const known = words.filter((w) => ENGLISH_WORDS.has(w));
  return new Set(known).size > 1 && known.length > words.length * 0.05;
}

/**
 * The English description among a work's editions at Open Library (editions.json): the
 * reader's own edition's, else the fullest. Null when no edition has one.
 */
export function editionDescription(json: unknown, isbn13: string | null): string | null {
  const entries = (json as { entries?: unknown } | null)?.entries;
  if (!Array.isArray(entries)) return null;
  let best: string | null = null;
  for (const entry of entries as ({ description?: unknown; isbn_13?: unknown } | null)[]) {
    const text = cleanDescription(entry?.description);
    if (!text || !isEnglish(text)) continue;
    if (isbn13 && Array.isArray(entry?.isbn_13) && entry.isbn_13.includes(isbn13)) return text;
    if (text.length > (best?.length ?? 0)) best = text;
  }
  return best;
}

export type DescriptionSource = "open_library" | "google_books";

export const DESCRIPTION_SOURCE_LABEL: Record<DescriptionSource, string> = {
  open_library: "Open Library",
  google_books: "Google Books",
};

/**
 * This book's own page at the catalog its description came from, for the credit under
 * "About this book". Google's terms ask for a link to the book on Google Books beside
 * anything of theirs we show; Open Library gets the same courtesy.
 */
export function descriptionSourceUrl(
  source: DescriptionSource,
  book: { title: string; authors: readonly string[]; isbn13: string | null; openLibraryId: string | null; googleBooksId: string | null },
): string {
  if (source === "google_books") {
    if (book.googleBooksId) return `https://books.google.com/books?id=${encodeURIComponent(book.googleBooksId)}`;
    if (book.isbn13) return `https://books.google.com/books?vid=ISBN${book.isbn13}`;
    const q = [book.title, book.authors[0]].filter(Boolean).join(" ");
    return `https://www.google.com/search?tbm=bks&q=${encodeURIComponent(q)}`;
  }
  const id = book.openLibraryId ?? "";
  if (/^OL\d+W$/.test(id)) return `https://openlibrary.org/works/${id}`;
  if (/^OL\d+M$/.test(id)) return `https://openlibrary.org/books/${id}`;
  if (book.isbn13) return `https://openlibrary.org/isbn/${book.isbn13}`;
  return "https://openlibrary.org";
}

/** 950 → "950", 12431 → "12.4k", 1250000 → "1.3M". */
export function compactCount(n: number): string {
  if (n < 1000) return String(Math.max(0, Math.round(n)));
  if (n < 999_950) {
    const k = n / 1000;
    return `${k < 100 ? (Math.round(k * 10) / 10).toString() : Math.round(k)}k`;
  }
  return `${Math.round(n / 100_000) / 10}M`;
}

export interface HeadlineRating {
  average: number;
  count: number;
  source: "Book Worms" | "Open Library" | "Google Books";
}

interface RatingSources {
  bookWorms: { average: number | null; ratingsCount: number } | null;
  openLibrary: { average: number; count: number } | null;
  google: { average: number; count: number } | null;
}

/**
 * The one rating shown beside the title: the outside source with the most ratings, or Book
 * Worms readers' own when no outside source knows the book.
 */
export function headlineRating(r: RatingSources): HeadlineRating | null {
  const outside: HeadlineRating[] = [];
  if (r.openLibrary && r.openLibrary.count > 0) outside.push({ average: r.openLibrary.average, count: r.openLibrary.count, source: "Open Library" });
  if (r.google && r.google.count > 0) outside.push({ average: r.google.average, count: r.google.count, source: "Google Books" });
  if (outside.length > 0) return outside.sort((a, b) => b.count - a.count)[0];
  if (r.bookWorms?.average != null) return { average: r.bookWorms.average, count: r.bookWorms.ratingsCount, source: "Book Worms" };
  return null;
}

export type PersonStatus = "want_to_read" | "reading" | "finished" | "did_not_finish";

export interface BookPerson {
  user_id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
  status: PersonStatus;
  progress_percent: number;
  format: "physical" | "ebook" | "audiobook";
  /** 1–10 (half stars), or null. */
  rating: number | null;
  is_friend: boolean;
  updated_at: string;
}

const STATUS_ORDER: Record<PersonStatus, number> = { reading: 0, finished: 1, want_to_read: 2, did_not_finish: 3 };

/** Reading now first (furthest along first), then finished (rated first), want to read, didn't finish. Friends before clubmates within each. */
export function sortPeople<T extends BookPerson>(people: readonly T[]): T[] {
  return [...people].sort(
    (a, b) =>
      STATUS_ORDER[a.status] - STATUS_ORDER[b.status] ||
      (a.status === "reading" ? b.progress_percent - a.progress_percent : 0) ||
      (a.status === "finished" ? Number(b.rating != null) - Number(a.rating != null) : 0) ||
      Number(b.is_friend) - Number(a.is_friend) ||
      b.updated_at.localeCompare(a.updated_at) ||
      a.user_id.localeCompare(b.user_id),
  );
}

const FORMAT_NOTE: Record<BookPerson["format"], string> = { physical: "on paper", ebook: "ebook", audiobook: "audiobook" };

/** What a person is doing with the book, after their name: "is 62% through", "finished it". */
export function personLine(p: Pick<BookPerson, "status" | "progress_percent">): string {
  switch (p.status) {
    case "reading":
      return p.progress_percent >= 1 ? `is ${percentText(p.progress_percent)} through` : "just started";
    case "finished":
      return "finished it";
    case "want_to_read":
      return "wants to read it";
    case "did_not_finish":
      return "didn't finish it";
  }
}

/** The small line under a person who is reading: "Reading now · audiobook". */
export function personNote(p: Pick<BookPerson, "status" | "format">): string | null {
  return p.status === "reading" ? `Reading · ${FORMAT_NOTE[p.format]}` : null;
}

/** "3 friends", "1 friend", "2 clubmates", "2 friends and 1 clubmate"; null with nobody. */
export function peopleSummary(people: readonly Pick<BookPerson, "is_friend">[]): string | null {
  const friends = people.filter((p) => p.is_friend).length;
  const mates = people.length - friends;
  const groups = [friends > 0 && counted(friends, "friend"), mates > 0 && counted(mates, "clubmate")].filter((g) => g !== false);
  return groups.length > 0 ? listed(groups) : null;
}

/**
 * The one line that stands for the people folded under it on a book's page: "Ana, Priya and
 * Leo are reading it", "Ana and 3 more have it". First names, at most three.
 */
export function peopleFoldLine(people: readonly Pick<BookPerson, "display_name" | "status">[]): string | null {
  if (people.length === 0) return null;
  const one = people.length === 1;
  const who = listedShort(people.map((p) => firstName(p.display_name)));
  const all = (status: PersonStatus) => people.every((p) => p.status === status);
  if (all("reading")) return `${who} ${one ? "is" : "are"} reading it`;
  if (all("finished")) return `${who} ${one ? "has" : "have"} read it`;
  if (all("want_to_read")) return `${who} ${one ? "wants" : "want"} to read it`;
  return `${who} ${one ? "has" : "have"} it`;
}

/** "+22 pages" between a log entry and the one before it; null when they aren't both pages. */
export function pagesDelta(page: number | null, previousPage: number | null): string | null {
  if (page == null) return null;
  const delta = page - (previousPage ?? 0);
  return delta > 0 ? `+${delta} ${delta === 1 ? "page" : "pages"}` : null;
}

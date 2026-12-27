/**
 * Saved quotes: a passage from a book, where it is, an optional note, who can see it.
 * The database enforces who sees what (quotes_select in supabase/migrations); this module
 * tidies what people type and words what the apps show. Mirrored by QuoteCopy in the
 * iPhone app.
 */

import type { Chapter } from "./chapters";
import { clampPercent, percentText, reachPercent } from "./progress";
import { formatCount } from "./words";

/** Long enough for a paragraph, short enough that quotes never add up to the book. */
export const QUOTE_MAX = 1000;
export const NOTE_MAX = 500;
export const PLACE_LABEL_MAX = 200;
export const PINNED_MAX = 3;

export type QuoteVisibility = "shelf" | "private";

export interface Quote {
  id: string;
  user_id: string;
  book_id: string;
  body: string;
  note: string | null;
  percent: number | null;
  place_label: string | null;
  visibility: QuoteVisibility;
  pinned: boolean;
  source: "manual" | "reader";
  created_at: string;
  mine: boolean;
  /** The person looking hasn't started the book: hidden behind "Tap to reveal". */
  covered: boolean;
}

/** A quote on a book page, with who saved it. */
export interface BookQuote extends Quote {
  username: string;
  display_name: string;
  avatar_url: string | null;
}

/** A quote on a profile, with the book it is from. */
export interface ReaderQuote extends Quote {
  book_title: string;
  book_authors: string[];
  book_cover_url: string | null;
}

export interface BookQuotes {
  /** Whether the person looking has started the book (or a club of theirs is reading it). */
  viewer: "reading" | "not_started";
  quotes: BookQuote[];
  /** Quotes further on than they have read: counted, never sent. */
  lockedCount: number;
  nextLockedPercent: number | null;
}

export interface ReaderQuotes {
  quotes: ReaderQuote[];
  total: number;
  lockedCount: number;
}

const OPENING = "\"“„«‘'";
const CLOSING = "\"”»’'";

/**
 * Tidies a passage someone typed, pasted or scanned: soft hyphens and zero-width characters
 * dropped, runs of spaces closed up, paragraphs kept on their own lines, and one pair of
 * quotation marks around the whole thing removed (the apps add their own).
 */
export function cleanQuote(raw: string): string {
  let text = raw
    .replace(/[­​￼]/g, "")
    .split(/\r?\n/)
    .map((line) => line.replace(/\s+/g, " ").trim())
    .filter(Boolean)
    .join("\n");
  if (text.length >= 2 && OPENING.includes(text[0]) && CLOSING.includes(text[text.length - 1])) {
    const inner = text.slice(1, -1);
    // Only when the marks wrap the whole passage, not when it opens and closes with speech.
    if (![...inner].some((ch) => OPENING.includes(ch) || CLOSING.includes(ch))) text = inner.trim();
  }
  return text;
}

export interface PlaceInput {
  /** What was typed in the percent box, if anything. */
  percent?: number | null;
  /** What was typed in the page box, if anything. */
  page?: number | null;
  totalPages?: number | null;
  /** The chapter picked, if the book has a chapter list. */
  chapter?: Pick<Chapter, "title" | "startPercent" | "endPercent"> | null;
}

export interface QuotePlace {
  percent: number | null;
  label: string | null;
}

/**
 * Where a typed-in quote sits in the book. A page wins when the book's length is known, then
 * a percent. A chapter alone places the quote at that chapter's end, so nobody still inside
 * the chapter is shown it early; a chapter with a page or percent only names the place.
 */
export function resolvePlace({ percent, page, totalPages, chapter }: PlaceInput): QuotePlace {
  const round = (n: number) => Math.round(clampPercent(n) * 100) / 100;
  if (page != null && page > 0 && totalPages) {
    return { percent: round((Math.min(page, totalPages) / totalPages) * 100), label: chapter?.title ?? `p. ${page}` };
  }
  if (percent != null && Number.isFinite(percent)) {
    return { percent: round(percent), label: chapter?.title ?? (page != null && page > 0 ? `p. ${page}` : null) };
  }
  if (chapter) return { percent: reachPercent(chapter.endPercent), label: chapter.title };
  return { percent: null, label: page != null && page > 0 ? `p. ${page}` : null };
}

/** "Chapter 12 · 34%", "p. 214 · 61%", "34%", or nothing when the place was never set. */
export function placeText(percent: number | null, label: string | null): string | null {
  if (percent == null) return label?.trim() || null;
  const pct = percent <= 0 ? "Start" : percent >= 100 ? "The end" : percentText(percent);
  return label?.trim() ? `${label.trim()} · ${pct}` : pct;
}

/** "2 quotes from further on. Keep reading to unlock them." */
export function lockedQuotesMessage(lockedCount: number, nextLockedPercent: number | null = null): string | null {
  if (lockedCount <= 0) return null;
  const what = lockedCount === 1 ? "1 quote" : `${lockedCount} quotes`;
  const where = nextLockedPercent == null ? "" : `, the next at ${reachPercent(nextLockedPercent)}%`;
  return `${what} from further on${where}. Keep reading to unlock ${lockedCount === 1 ? "it" : "them"}.`;
}

/** On a profile, where the locked quotes can be from several books. */
export function lockedProfileMessage(lockedCount: number): string | null {
  if (lockedCount <= 0) return null;
  return lockedCount === 1
    ? "1 more is from further on in a book you're reading."
    : `${lockedCount} more are from further on in books you're reading.`;
}

/** What a covered quote says instead of its text: after the saver's name, and after the book's title. */
export const COVERED_ON_BOOK = "saved a quote. You haven't started this book.";
export const COVERED_ON_PROFILE = "A quote from a book you haven't started.";

/**
 * A quote as text for the clipboard or a message:
 * “Beware; for I am fearless, and therefore powerful.”
 * Mary Shelley, Frankenstein
 *
 * With `link`, the book's page goes on a line of its own at the end, where chats turn it into a
 * card that people can tap to join.
 */
export function quoteShareText(body: string, title: string, authors: readonly string[] = [], link?: string): string {
  const source = [authors[0], title].map((s) => s?.trim()).filter(Boolean).join(", ");
  const passage = `“${body}”`;
  return [source ? `${passage}\n${source}` : passage, link].filter(Boolean).join("\n\n");
}

/** A club reading the quote's book, where the quote can be posted to the discussion. */
export interface QuoteClub {
  clubBookId: string;
  clubId: string;
  name: string;
}

/**
 * A quote as a post in a club's discussion: the passage in quotation marks, then the
 * reader's note as a paragraph of its own. The post sits at the quote's place in the book,
 * so the club's spoiler shield covers it like any other comment.
 */
export function quoteCommentBody(body: string, note: string | null = null): string {
  const passage = `“${body.trim()}”`;
  const words = note?.trim();
  return words ? `${passage}\n\n${words}` : passage;
}

/** Why a quote can't be saved as it stands, or null when it can. */
export function quoteProblem(body: string, percent: number | null, visibility: QuoteVisibility): string | null {
  if (!body) return "Type or paste the passage first.";
  if (body.length > QUOTE_MAX) return `Quotes can be ${formatCount(QUOTE_MAX)} characters at most. This one is ${formatCount(body.length)}.`;
  if (visibility === "shelf" && percent == null) return "Say where in the book it is, so it stays hidden from friends who haven't got there. Or keep it to Only me.";
  return null;
}

/** Yours first is the database's order; this splits the list for the two headings. */
export function splitQuotes<T extends Pick<Quote, "mine">>(quotes: readonly T[]): { mine: T[]; others: T[] } {
  return { mine: quotes.filter((q) => q.mine), others: quotes.filter((q) => !q.mine) };
}

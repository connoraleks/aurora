import { formatCount } from "./words";
/**
 * Highlights from the iPhone reader, kept with the reader's account (the annotations table)
 * so they follow them to another device and show on the book's page: "Your highlights".
 * They are private, only you see them; sharing a passage is what saved quotes are for. The
 * website lists highlights with their notes; bookmarks and saved words stay in the reader.
 * The iPhone app mirrors this file (ios/Aurora/Domain/BookMarks.swift).
 */

/** The longest note the database keeps on a highlight. */
export const MARK_NOTE_MAX = 2000;

/** The reader's highlight colors: your theme's accent, which follows your theme, and five that stay the same. */
export const MARK_COLORS = ["theme", "yellow", "green", "blue", "pink", "purple"] as const;
export type MarkColor = (typeof MARK_COLORS)[number];

/** One highlight on a book page. */
export interface BookMark {
  id: string;
  kind: "highlight" | "note";
  excerpt: string;
  note: string | null;
  color: string | null;
  chapter_title: string | null;
  chapter_index: number;
  created_at: string;
  updated_at: string;
}

/** The color to draw a highlight in: its own when we know it, else the reader's default yellow. */
export function markColor(color: string | null): MarkColor {
  return MARK_COLORS.find((c) => c === color) ?? "yellow";
}

/** A note as it's stored: line ends tidied, trimmed, at most 2,000 characters; null when there's nothing left. */
export function cleanMarkNote(text: string): string | null {
  const tidy = text.replace(/\r\n?/g, "\n").trim();
  if (!tidy) return null;
  return Array.from(tidy).slice(0, MARK_NOTE_MAX).join("").trimEnd();
}

/** The short answer on the row: "12" or "12 · 3 notes". */
export function marksSummary(marks: readonly Pick<BookMark, "note">[]): string {
  const notes = marks.filter((m) => m.note).length;
  const count = formatCount(marks.length);
  return notes === 0 ? count : `${count} · ${formatCount(notes)} ${notes === 1 ? "note" : "notes"}`;
}

/** A highlight to paste somewhere else: the passage in quotes, the note under it, then the book. */
export function markShareText(mark: Pick<BookMark, "excerpt" | "note">, title: string, authors: readonly string[]): string {
  const from = authors.length > 0 ? `${title}, ${authors[0]}` : title;
  return [`“${mark.excerpt}”`, mark.note, from].filter(Boolean).join("\n");
}

/**
 * When a change made here should say it happened, so it wins over what was there: now, or
 * just after the last change when that is stamped later (a phone whose clock runs ahead).
 */
export function nextChangeTime(lastChange: string | null, now: Date = new Date()): string {
  const last = lastChange ? Date.parse(lastChange) : NaN;
  return new Date(Number.isFinite(last) && last >= now.getTime() ? last + 1 : now.getTime()).toISOString();
}

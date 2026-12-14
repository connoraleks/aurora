/**
 * "How others see your bookcase": the arrangement of the bookcase on your profile, which you
 * set once for everyone who can see it (your own Library keeps its own, per-device Arrange
 * menu). Arrange by and Stack series work as in the Library; you can also hide when you read
 * each book, and pin groups (a series, an author, a genre, one of your shelves) to the top. Stored in
 * user_settings.bookcase_*; other people get it from the profile_bookcase() function. Pure
 * TypeScript, mirrored on the iPhone in ios/Aurora/Shelf/ProfileBookcase.swift.
 */

import { ARRANGEMENTS, NO_GENRE_KEY, SINGLE_AUTHORS_KEY, type ArrangeBy, type LibraryArrangement } from "./arrangement";
import type { BookcaseEntry, BookcaseSection } from "./bookcase";

export interface ProfileBookcase {
  arrange: ArrangeBy;
  /** Every series with two or more books on a shelf shows as one stack. */
  stackSeries: boolean;
  /** Whether the profile shows when each book was read (the year shelves, dates in the list). */
  showDates: boolean;
  /** Section keys of the arrangement shown first, in this order ("series-dune", "author-…", "shelf-<id>"). */
  pinned: string[];
}

/** A profile starts as the Library does: one shelf per status, Read with the latest first. */
export const DEFAULT_PROFILE_BOOKCASE: ProfileBookcase = { arrange: "status", stackSeries: false, showDates: true, pinned: [] };

/** As many groups as fit comfortably at the top of a profile (the database allows a few more). */
export const MAX_PINNED = 12;

/** The profile_bookcase() row (or the user_settings columns) as a ProfileBookcase; anything unreadable is the default. */
export function parseProfileBookcase(
  row: { arrange?: unknown; stack_series?: unknown; show_dates?: unknown; pinned?: unknown } | null | undefined,
): ProfileBookcase {
  if (!row) return DEFAULT_PROFILE_BOOKCASE;
  const arrange = ARRANGEMENTS.includes(row.arrange as ArrangeBy) ? (row.arrange as ArrangeBy) : DEFAULT_PROFILE_BOOKCASE.arrange;
  return {
    arrange,
    stackSeries: row.stack_series === true,
    showDates: row.show_dates !== false,
    pinned: cleanPins(Array.isArray(row.pinned) ? row.pinned : []),
  };
}

/** Pins as they are stored: section keys, no repeats, capped. */
export function cleanPins(pins: readonly unknown[]): string[] {
  const keys = pins.filter((p): p is string => typeof p === "string" && p.length > 0 && p.length <= 200);
  return [...new Set(keys)].slice(0, MAX_PINNED);
}

/**
 * What the profile is arranged by. Year read needs the dates, so with the dates hidden it
 * falls back to Status (the same shelves with Read as one).
 */
export function profileArrangeBy(p: ProfileBookcase): ArrangeBy {
  return p.arrange === "year" && !p.showDates ? "status" : p.arrange;
}

/**
 * The profile's bookcase as a Library arrangement. Your shelves show in your own order; the
 * rest lead with what was read or updated last (which is also the order with dates hidden:
 * profile_shelf() blanks the dates, so the last update decides).
 */
export function profileArrangement(p: ProfileBookcase): LibraryArrangement {
  const by = profileArrangeBy(p);
  return { by, order: by === "shelves" ? "mine" : "recent", stackSeries: p.stackSeries };
}

/** Whether a section of the profile's arrangement can be pinned: a group, not a status or a year. */
export function pinnable(key: string): boolean {
  return (
    key.startsWith("series-") ||
    (key.startsWith("author-") && key !== SINGLE_AUTHORS_KEY) ||
    (key.startsWith("genre-") && key !== NO_GENRE_KEY) ||
    key.startsWith("shelf-")
  );
}

/** The sections with the pinned ones first, in pinned order; the rest keep their order. */
export function pinSections<S extends { key: string }>(sections: readonly S[], pinned: readonly string[]): S[] {
  if (pinned.length === 0) return [...sections];
  const byKey = new Map(sections.map((s) => [s.key, s]));
  const first = pinned.map((key) => byKey.get(key)).filter((s): s is S => !!s);
  const taken = new Set(first.map((s) => s.key));
  return [...first, ...sections.filter((s) => !taken.has(s.key))];
}

/** The groups the owner can pin in an arrangement, with whether each is pinned (pinned first). */
export function pinChoices<T>(sections: readonly BookcaseSection<T>[], pinned: readonly string[]): { key: string; title: string; pinned: boolean }[] {
  const on = new Set(pinned);
  return pinSections(sections, pinned)
    .filter((s) => pinnable(s.key))
    .map((s) => ({ key: s.key, title: s.title, pinned: on.has(s.key) }));
}

/**
 * Pin or unpin a group. Past the limit, pins that no longer show (a shelf since deleted, a
 * group of another arrangement) make room first; only when every pin shows is it refused.
 */
export function togglePin(
  pinned: readonly string[],
  key: string,
  on: boolean,
  showing: readonly string[],
): { pinned: string[] } | { error: string } {
  const rest = pinned.filter((k) => k !== key);
  if (!on) return { pinned: rest };
  if (!pinnable(key)) return { error: "That group can't be pinned." };
  const next = [...rest, key];
  const shown = new Set(showing);
  while (next.length > MAX_PINNED) {
    const stale = next.findIndex((k) => !shown.has(k));
    if (stale < 0) return { error: `You can pin ${MAX_PINNED} groups. Unpin one first.` };
    next.splice(stale, 1);
  }
  return { pinned: next };
}

/**
 * The owner's choice with one thing changed, kept consistent: the year shelves are the
 * dates, so hiding the dates moves Year read to Status, and Year read can't be chosen while
 * they're hidden (the dates never come back on their own).
 */
export function changeProfileBookcase(p: ProfileBookcase, change: Partial<ProfileBookcase>): ProfileBookcase {
  const next = { ...p, ...change };
  if (!next.showDates && next.arrange === "year") next.arrange = p.arrange === "year" ? "status" : p.arrange;
  return next;
}

/**
 * Your own profile shows what others see. The server blanks the dates for them; for you it
 * returns them, so the preview blanks them here.
 */
export function withoutDates<T extends BookcaseEntry>(entries: readonly T[]): T[] {
  return entries.map((e) => ({ ...e, finished_on: null, ...("started_on" in e ? { started_on: null } : {}) }));
}

/** The sheet's form as the user_settings columns, or an error message. */
export function parseProfileBookcaseForm(input: {
  arrange: unknown;
  stackSeries: unknown;
  showDates: unknown;
  pinned: readonly unknown[];
}): { bookcase_arrange: ArrangeBy; bookcase_stack_series: boolean; bookcase_show_dates: boolean; bookcase_pinned: string[] } | { error: string } {
  if (!ARRANGEMENTS.includes(input.arrange as ArrangeBy)) return { error: "Choose how to arrange your bookcase." };
  const showDates = input.showDates === true || input.showDates === "on" || input.showDates === "true";
  const stackSeries = input.stackSeries === true || input.stackSeries === "on" || input.stackSeries === "true";
  return {
    bookcase_arrange: input.arrange as ArrangeBy,
    bookcase_stack_series: stackSeries,
    bookcase_show_dates: showDates,
    bookcase_pinned: cleanPins(input.pinned).filter(pinnable),
  };
}

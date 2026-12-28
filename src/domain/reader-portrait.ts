/**
 * Reader portrait: a card the app writes about a reader from what they already logged. The
 * database adds up the numbers for whoever may see them (public.reader_portrait); this turns
 * them into a headline ("Night-owl fantasy reader") and a few lines, for the panel on a
 * profile and for the share picture. No setup: it appears once three books are finished, and
 * each line only when there's enough behind it to say something true.
 * Mirrored on iPhone in ios/Aurora/Domain/ReaderPortrait.swift, line for line.
 */

import { genre } from "./genres";
import { LABELS } from "./settings";
import { formatCount } from "./stats";

/** Finished books it takes before a portrait says anything. */
export const PORTRAIT_MIN_BOOKS = 3;

export type PortraitFormat = "physical" | "ebook" | "audiobook";
export type DayPart = "morning" | "afternoon" | "evening" | "night";

export interface ReaderPortrait {
  /** Finished books (single comic issues aside). */
  books: number;
  /** Up to three genres, most read first. */
  genres: { slug: string; books: number }[];
  /** Finished books whose genre is known. */
  genreBooks: number;
  /** Finished books by the format they're marked with. */
  formats: Record<PortraitFormat, number>;
  /**
   * The same in thousandths of a book, where a book followed with its audiobook (Listening) is
   * half ebook, half audiobook for that part. Null from a database that doesn't send it yet.
   */
  formatParts: Record<PortraitFormat, number> | null;
  length: { medianPages: number; books: number } | null;
  series: { started: number; continued: number; completed: number; books: number };
  /** Null when the reader keeps their reading dates to themselves. */
  pace: { medianDays: number | null; datedBooks: number; lastYear: number } | null;
  /** Days with reading logged in each part of the day, over the last year. Null like pace. */
  hours: (Record<DayPart, number> & { days: number; weekendDays: number }) | null;
  /** The owner's own view: others don't get pace and time of day. */
  datesHidden: boolean;
}

const count = (v: unknown): number => (typeof v === "number" && Number.isFinite(v) && v > 0 ? Math.floor(v) : 0);
const object = (v: unknown): Record<string, unknown> | null => (v && typeof v === "object" && !Array.isArray(v) ? (v as Record<string, unknown>) : null);

const byFormat = (v: Record<string, unknown>): Record<PortraitFormat, number> => ({
  physical: count(v.physical),
  ebook: count(v.ebook),
  audiobook: count(v.audiobook),
});

/** What reader_portrait() sent, read carefully. Null when there's none (their reading isn't shared with you). */
export function parsePortrait(raw: unknown): ReaderPortrait | null {
  const p = object(raw);
  if (!p) return null;
  const parts = object(p.format_parts);
  const length = object(p.length);
  const series = object(p.series) ?? {};
  const pace = object(p.pace);
  const hours = object(p.hours);
  return {
    books: count(p.books),
    genres: (Array.isArray(p.genres) ? p.genres : [])
      .map((g) => object(g))
      .filter((g): g is Record<string, unknown> => !!g && typeof g.slug === "string" && !!genre(g.slug as string) && count(g.books) > 0)
      .map((g) => ({ slug: g.slug as string, books: count(g.books) }))
      .slice(0, 3),
    genreBooks: count(p.genre_books),
    formats: byFormat(object(p.formats) ?? {}),
    formatParts: parts && byFormat(parts),
    length: length && count(length.median_pages) > 0 ? { medianPages: count(length.median_pages), books: count(length.books) } : null,
    series: { started: count(series.started), continued: count(series.continued), completed: count(series.completed), books: count(series.books) },
    pace: pace ? { medianDays: count(pace.median_days) || null, datedBooks: count(pace.dated_books), lastYear: count(pace.last_year) } : null,
    hours: hours
      ? {
          morning: count(hours.morning),
          afternoon: count(hours.afternoon),
          evening: count(hours.evening),
          night: count(hours.night),
          days: count(hours.days),
          weekendDays: count(hours.weekend_days),
        }
      : null,
    datesHidden: p.dates_hidden === true,
  };
}

/** True once there's enough finished to draw a portrait. */
export function hasPortrait(p: ReaderPortrait | null): p is ReaderPortrait {
  return !!p && p.books >= PORTRAIT_MIN_BOOKS;
}

// ---------------------------------------------------------------------------
// The parts
// ---------------------------------------------------------------------------

/** The genre a reader leans to: their most read, when it's at least two books and three in ten. */
export function leadingGenre(p: ReaderPortrait): string | null {
  const top = p.genres[0];
  return top && top.books >= 2 && top.books * 10 >= p.genreBooks * 3 ? top.slug : null;
}

const DAY_PARTS: readonly DayPart[] = ["morning", "afternoon", "evening", "night"];

/** The part of the day most of their reading falls in: four in ten or more, from at least five. */
export function leadingDayPart(p: ReaderPortrait): DayPart | null {
  if (!p.hours) return null;
  const hours = p.hours;
  const total = DAY_PARTS.reduce((sum, part) => sum + hours[part], 0);
  if (total < 5) return null;
  // The first of equals wins, in the day's order.
  const top = DAY_PARTS.reduce((best, part) => (hours[part] > hours[best] ? part : best), DAY_PARTS[0]);
  return hours[top] * 10 >= total * 4 ? top : null;
}

const FORMAT_ORDER: readonly PortraitFormat[] = ["physical", "ebook", "audiobook"];

export interface FormatShare {
  format: PortraitFormat;
  label: string;
  /** Whole percent, rounded down like every percent in the app. */
  percent: number;
}

/** How they read, biggest share first; formats they never used are left out. Empty under three books. */
export function formatShares(p: ReaderPortrait): FormatShare[] {
  const read = p.formatParts ?? p.formats;
  const oneBook = p.formatParts ? 1000 : 1;
  const total = FORMAT_ORDER.reduce((sum, f) => sum + read[f], 0);
  if (total < PORTRAIT_MIN_BOOKS * oneBook) return [];
  return FORMAT_ORDER.filter((f) => read[f] > 0)
    .map((f) => ({ format: f, label: LABELS.format[f], percent: Math.floor((read[f] * 100) / total) }))
    .sort((a, b) => read[b.format] - read[a.format]);
}

const HEADLINE_PART: Record<DayPart, string> = { morning: "Early-bird", afternoon: "Afternoon", evening: "Evening", night: "Night-owl" };
const WHEN_PART: Record<DayPart, string> = {
  morning: "Mostly in the morning",
  afternoon: "Mostly in the afternoon",
  evening: "Mostly in the evening",
  night: "Mostly late at night",
};

/** "Night-owl fantasy reader", "Fantasy reader", "Night-owl reader" or "Wide-ranging reader". */
export function portraitHeadline(p: ReaderPortrait): string {
  const part = leadingDayPart(p);
  const slug = leadingGenre(p);
  const label = slug ? genre(slug)?.label : undefined;
  if (part && label) return `${HEADLINE_PART[part]} ${label.toLowerCase()} reader`;
  if (label) return `${label} reader`;
  if (part) return `${HEADLINE_PART[part]} reader`;
  return "Wide-ranging reader";
}

export type PortraitFactKey = "genres" | "formats" | "when" | "pace" | "length" | "series";
export interface PortraitFact {
  key: PortraitFactKey;
  label: string;
  value: string;
}

const books = (n: number) => `${formatCount(n)} ${n === 1 ? "book" : "books"}`;

function genresValue(p: ReaderPortrait): string | null {
  const names = p.genres.map((g) => genre(g.slug)?.label).filter((l): l is string => !!l);
  return names.length ? names.join(", ") : null;
}

function formatsValue(p: ReaderPortrait): string | null {
  const shares = formatShares(p);
  return shares.length ? shares.map((s) => `${s.label} ${s.percent}%`).join(" · ") : null;
}

function whenValue(p: ReaderPortrait): string | null {
  if (!p.hours) return null;
  const part = leadingDayPart(p);
  const { days, weekendDays } = p.hours;
  // Two days in seven are weekend days; half or more of the reading days is a lean.
  const weekends = days >= 7 && weekendDays * 2 >= days;
  if (part) return weekends ? `${WHEN_PART[part]}, weekends most of all` : WHEN_PART[part];
  if (weekends) return "Weekends most of all";
  return days >= 5 ? "At all hours" : null;
}

function paceValue(p: ReaderPortrait): string | null {
  if (!p.pace) return null;
  const parts: string[] = [];
  if (p.pace.medianDays && p.pace.datedBooks >= PORTRAIT_MIN_BOOKS) {
    parts.push(p.pace.medianDays === 1 ? "A book in a day" : `About ${formatCount(p.pace.medianDays)} days a book`);
  }
  if (p.pace.lastYear > 0) parts.push(`${books(p.pace.lastYear)} in the last year`);
  return parts.length ? parts.join(" · ") : null;
}

/** To the nearest ten: a typical length, not a count. */
const typicalPages = (median: number) => Math.max(10, Math.round(median / 10) * 10);

function lengthValue(p: ReaderPortrait): string | null {
  if (!p.length || p.length.books < PORTRAIT_MIN_BOOKS) return null;
  const pages = typicalPages(p.length.medianPages);
  if (pages < 250) return `Quick reads, around ${formatCount(pages)} pages`;
  if (pages >= 450) return `Long reads, around ${formatCount(pages)} pages`;
  return `Around ${formatCount(pages)} pages a book`;
}

function seriesValue(p: ReaderPortrait): string | null {
  const s = p.series;
  if (s.completed > 0) return `Series finisher: ${formatCount(s.completed)} read start to finish`;
  if (s.started >= 2 && s.continued * 2 >= s.started) return `Sticks with a series: past book one in ${formatCount(s.continued)} of ${formatCount(s.started)}`;
  if (s.started >= 3) return `Series sampler: ${formatCount(s.started)} started`;
  if (p.books >= 5 && s.books * 4 < p.books) return "Mostly standalones";
  return null;
}

/** The portrait's lines, in the order they're shown. A line with nothing behind it is left out. */
export function portraitFacts(p: ReaderPortrait): PortraitFact[] {
  const lines: [PortraitFactKey, string, string | null][] = [
    ["genres", "Top genres", genresValue(p)],
    ["formats", "Format", formatsValue(p)],
    ["when", "When", whenValue(p)],
    ["pace", "Pace", paceValue(p)],
    ["length", "Length", lengthValue(p)],
    ["series", "Series", seriesValue(p)],
  ];
  return lines.filter((l): l is [PortraitFactKey, string, string] => l[2] != null).map(([key, label, value]) => ({ key, label, value }));
}

export interface PortraitNumber {
  value: string;
  label: string;
}

/** The numbers the panel sets big: books in the last year, pages a book, days a book, series finished. */
export function portraitNumbers(p: ReaderPortrait): PortraitNumber[] {
  const out: PortraitNumber[] = [];
  if (p.pace && p.pace.lastYear > 0) out.push({ value: formatCount(p.pace.lastYear), label: "in the last year" });
  if (p.length && p.length.books >= PORTRAIT_MIN_BOOKS) {
    out.push({ value: formatCount(typicalPages(p.length.medianPages)), label: "pages a book" });
  }
  if (p.pace?.medianDays && p.pace.datedBooks >= PORTRAIT_MIN_BOOKS) {
    out.push({ value: formatCount(p.pace.medianDays), label: p.pace.medianDays === 1 ? "day a book" : "days a book" });
  }
  if (p.series.completed > 0) out.push({ value: formatCount(p.series.completed), label: "series finished" });
  return out;
}

/** The panel's lines under its ring and numbers: the facts those don't already say. */
export function portraitLines(p: ReaderPortrait): PortraitFact[] {
  const said: PortraitFactKey[] = ["formats", "pace", "length", ...(p.series.completed > 0 ? (["series"] as const) : [])];
  return portraitFacts(p).filter((f) => !said.includes(f.key));
}

/** Under the portrait on the owner's own page, when they hide their reading dates. */
export const PORTRAIT_DATES_HIDDEN = "Only you see your pace and when you read, because you hide your reading dates.";
/** On the owner's own page before there's a portrait. */
export const PORTRAIT_EMPTY = "Finish three books and the app writes your reader portrait here.";
/** Under the heading, so it's clear nobody typed this. */
export const PORTRAIT_CAPTION = "Written by the app from the reading log.";

/**
 * Parsing Audible catalog search results and Audnexus chapter lists (public metadata, no
 * Amazon login). Kept pure so it can be tested without the network.
 */
import { z } from "zod";

export interface AudibleCandidate {
  asin: string;
  title: string;
  authors: string[];
  narrators: string[];
  runtimeSeconds: number | null;
  subtitle?: string | null;
  /** "english", "german"… */
  language?: string | null;
  /** "unabridged", "abridged", "original_recording"… */
  formatType?: string | null;
}

export interface AudibleChapters {
  asin: string;
  runtimeSeconds: number;
  chapters: { title: string; start: number }[];
}

export const ASIN = /^[0-9A-Z]{10}$/;

/** An ASIN from what someone pasted: the ASIN itself or an Audible/Amazon link. */
export function asinFromInput(input: string): string | null {
  const text = input.trim();
  if (ASIN.test(text.toUpperCase()) && /\d/.test(text)) return text.toUpperCase();
  const m = /(?:\/|^)(B0[0-9A-Z]{8}|\d{9}[\dX])(?:[/?#]|$)/i.exec(text);
  return m ? m[1].toUpperCase() : null;
}

const named = z.array(z.object({ name: z.string() }).loose()).nullish();
const catalog = z.object({
  products: z
    .array(
      z
        .object({
          asin: z.string(),
          title: z.string().nullish(),
          authors: named,
          narrators: named,
          runtime_length_min: z.number().nullish(),
          subtitle: z.string().nullish(),
          language: z.string().nullish(),
          format_type: z.string().nullish(),
        })
        .loose(),
    )
    .default([]),
});

export function parseAudibleCatalog(json: unknown): AudibleCandidate[] {
  const parsed = catalog.safeParse(json);
  if (!parsed.success) return [];
  return parsed.data.products
    .filter((p) => ASIN.test(p.asin) && p.title)
    .map((p) => ({
      asin: p.asin,
      title: p.title!.slice(0, 300),
      authors: (p.authors ?? []).map((a) => a.name).slice(0, 5),
      narrators: (p.narrators ?? []).map((a) => a.name).slice(0, 5),
      runtimeSeconds: p.runtime_length_min ? p.runtime_length_min * 60 : null,
      subtitle: p.subtitle?.slice(0, 300) ?? null,
      language: p.language?.toLowerCase() ?? null,
      formatType: p.format_type?.toLowerCase() ?? null,
    }));
}

export interface AudibleProduct {
  asin: string;
  title: string;
  authors: string[];
  seriesName: string | null;
  seriesPosition: number | null;
  runtimeSeconds: number | null;
}

const product = z.object({
  product: z
    .object({
      asin: z.string(),
      title: z.string().nullish(),
      authors: named,
      series: z.array(z.object({ title: z.string().nullish(), sequence: z.string().nullish() }).loose()).nullish(),
      runtime_length_min: z.number().nullish(),
    })
    .loose(),
});

/** One title from Audible's public catalog (GET /1.0/catalog/products/{asin}). */
export function parseAudibleProduct(json: unknown): AudibleProduct | null {
  const parsed = product.safeParse(json);
  if (!parsed.success) return null;
  const p = parsed.data.product;
  if (!ASIN.test(p.asin) || !p.title) return null;
  const series = p.series?.find((s) => s.title);
  const position = Number.parseFloat(series?.sequence ?? "");
  return {
    asin: p.asin,
    title: p.title.slice(0, 500),
    authors: (p.authors ?? []).map((a) => a.name.trim().slice(0, 200)).filter(Boolean).slice(0, 10),
    seriesName: series?.title?.slice(0, 300) ?? null,
    seriesPosition: Number.isFinite(position) && position >= 0 && position < 10000 ? position : null,
    runtimeSeconds: p.runtime_length_min && p.runtime_length_min > 0 ? Math.round(p.runtime_length_min * 60) : null,
  };
}

const audnexus = z.object({
  asin: z.string(),
  runtimeLengthSec: z.number().positive(),
  chapters: z.array(z.object({ title: z.string(), startOffsetSec: z.number().nonnegative() }).loose()).min(1).max(1000),
});

export function parseAudnexusChapters(json: unknown): AudibleChapters | null {
  const parsed = audnexus.safeParse(json);
  if (!parsed.success) return null;
  const { asin, runtimeLengthSec, chapters } = parsed.data;
  const sorted = [...chapters].sort((a, b) => a.startOffsetSec - b.startOffsetSec);
  return {
    asin,
    runtimeSeconds: Math.round(runtimeLengthSec),
    chapters: sorted
      .filter((c) => c.startOffsetSec <= runtimeLengthSec)
      .map((c, i) => ({ title: c.title.trim().slice(0, 200) || `Chapter ${i + 1}`, start: Math.round(c.startOffsetSec) })),
  };
}

/** The title up to its subtitle, as bare words. */
const titleKey = (title: string) => wordsKey(title.split(/[:([]|,\s+or\s/i)[0]);

const wordsKey = (title: string) =>
  title
    .toLowerCase()
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/&/g, " and ")
    .replace(/[^a-z0-9]+/g, " ")
    .trim()
    .replace(/^(?:the|a|an) /, "");

/** "J. R. R. Tolkien" and "J.R.R. Tolkien" both give "tolkien". Translators and other credits after a dash are left out. */
const surname = (name: string) => {
  const words = name.split(/\s[—–-]\s/)[0].toLowerCase().normalize("NFKD").replace(/[\u0300-\u036f]/g, "").match(/[a-z]+/g) ?? [];
  return words.filter((w) => !/^(?:jr|sr|ii|iii|phd)$/.test(w)).at(-1) ?? "";
};

/** Shorter than this, a recording is taken for a sample or the wrong one, unless the book is that short too. */
const FULL_READING_SECONDS = 1800;
/** About the most pages read aloud in half an hour, with pictures. */
const SHORT_BOOK_PAGES = 80;

/** Not the book read aloud: adaptations, summaries and the like. */
const NOT_THE_READING = /dramati[sz]|summary|review of|study guide|analysis of|workbook|sparknotes|cliffsnotes|\bbbc radio\b/i;

/**
 * The Audible edition to take chapter times from, when nobody picked one: the full English
 * reading of the same title by the same author. Several can match (two Hobbit readings), and
 * a short one can look the same on paper (a 4-hour Hobbit), so the longest wins. Null when
 * nothing matches well enough; then readers pick in the Chapter tab.
 */
export function pickAudibleEdition(book: { title: string; authors: string[] }, candidates: AudibleCandidate[]): AudibleCandidate | null {
  return longest(readingsOf(book, candidates).filter((c) => (c.runtimeSeconds ?? 0) >= FULL_READING_SECONDS));
}

/**
 * The recording of a short story or picture book (The Egg is 8 minutes), for its length: what
 * pickAudibleEdition turns down as too short. Only for a book that isn't known to be longer, and
 * the titles must be the same to the last word, so a sample of a novel isn't taken for the novel.
 */
export function pickShortReading(
  book: { title: string; authors: string[]; pages: number | null },
  candidates: AudibleCandidate[],
): AudibleCandidate | null {
  if (book.pages != null && book.pages > SHORT_BOOK_PAGES) return null;
  const whole = wordsKey(book.title);
  return longest(
    readingsOf(book, candidates).filter((c) => {
      const seconds = c.runtimeSeconds ?? 0;
      return seconds >= 60 && seconds < FULL_READING_SECONDS && wordsKey(c.title) === whole && !A_PIECE.test(c.subtitle ?? "");
    }),
  );
}

const A_PIECE = /\b(?:excerpt|sample|preview|teaser|sneak peek)\b/i;

/** Full English readings of this title by this author, of any length. */
function readingsOf(book: { title: string; authors: string[] }, candidates: AudibleCandidate[]): AudibleCandidate[] {
  const key = titleKey(book.title);
  if (!key) return [];
  const surnames = new Set(book.authors.map(surname).filter(Boolean));
  return candidates.filter(
    (c) =>
      titleKey(c.title) === key &&
      (surnames.size === 0 || c.authors.some((a) => surnames.has(surname(a)))) &&
      (c.language == null || c.language === "english") &&
      (c.formatType == null || c.formatType === "unabridged") &&
      !NOT_THE_READING.test(`${c.title} ${c.subtitle ?? ""}`),
  );
}

const longest = (fits: AudibleCandidate[]): AudibleCandidate | null =>
  fits.reduce<AudibleCandidate | null>((best, c) => (!best || (c.runtimeSeconds ?? 0) > (best.runtimeSeconds ?? 0) ? c : best), null);

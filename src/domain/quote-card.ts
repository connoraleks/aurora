import { formatCount } from "./words";
/**
 * The share card: a quote drawn as a picture, square for feeds or tall for stories, in the
 * Night or Paper look. This module decides how big the words can be and when a passage is
 * too long for a shape; src/lib/quote-card.tsx draws it. Mirrored by QuoteCard in the
 * iPhone app (the limits and wording only: the picture always comes from the website).
 */

export const QUOTE_CARD_SHAPES = ["square", "tall"] as const;
export type QuoteCardShape = (typeof QUOTE_CARD_SHAPES)[number];

export const QUOTE_CARD_THEMES = ["night", "paper"] as const;
export type QuoteCardTheme = (typeof QUOTE_CARD_THEMES)[number];

export interface QuoteCardSize {
  width: number;
  height: number;
  /** Space around the words. */
  padding: number;
  /** Room kept for the opening mark above the passage and the book's line below it. */
  reserved: number;
}

export const QUOTE_CARD_SIZES: Record<QuoteCardShape, QuoteCardSize> = {
  square: { width: 1080, height: 1080, padding: 96, reserved: 330 },
  // Stories cover the top and bottom of a tall picture with their own controls.
  tall: { width: 1080, height: 1920, padding: 96, reserved: 620 },
};

/** Type sizes tried from largest to smallest. Below the last one a card stops being readable on a phone. */
const SIZES = [76, 66, 58, 50, 44, 38, 34, 30] as const;
const LINE_HEIGHT = 1.3;
/** A character of the card's serif is about this wide, as a share of the type size. */
const CHAR_WIDTH = 0.5;

/** How many lines the passage takes at a type size, wrapping each paragraph on its own. */
function linesAt(body: string, fontSize: number, textWidth: number): number {
  const perLine = Math.max(8, Math.floor(textWidth / (fontSize * CHAR_WIDTH)));
  return body.split("\n").reduce((lines, paragraph) => lines + Math.max(1, Math.ceil(paragraph.length / perLine)), 0);
}

export interface QuoteCardFit {
  fontSize: number;
  lineHeight: number;
}

/**
 * The largest type the passage fits the shape at, or null when it doesn't fit even at the
 * smallest: longer passages get smaller type down to a floor, then need trimming.
 */
export function quoteCardFit(body: string, shape: QuoteCardShape): QuoteCardFit | null {
  const size = QUOTE_CARD_SIZES[shape];
  const textWidth = size.width - size.padding * 2;
  const room = size.height - size.padding * 2 - size.reserved;
  for (const fontSize of SIZES) {
    if (linesAt(body, fontSize, textWidth) * fontSize * LINE_HEIGHT <= room) return { fontSize, lineHeight: LINE_HEIGHT };
  }
  return null;
}

/** About how many characters of plain prose a shape holds at the smallest type. */
export function quoteCardCapacity(shape: QuoteCardShape): number {
  const size = QUOTE_CARD_SIZES[shape];
  const floor = SIZES[SIZES.length - 1];
  const perLine = Math.floor((size.width - size.padding * 2) / (floor * CHAR_WIDTH));
  const lines = Math.floor((size.height - size.padding * 2 - size.reserved) / (floor * LINE_HEIGHT));
  // Lines rarely end exactly at the edge: count nine tenths of each.
  return Math.floor((perLine * lines * 0.9) / 10) * 10;
}

/** Why a passage can't be drawn on a card of this shape, or null when it can. */
export function quoteCardProblem(body: string, shape: QuoteCardShape): string | null {
  if (!body.trim()) return "There's no passage to put on a card.";
  if (quoteCardFit(body, shape)) return null;
  const max = formatCount(quoteCardCapacity(shape));
  return shape === "square" && quoteCardFit(body, "tall")
    ? `That's too long for a square card (about ${max} characters fit). Try the tall one, or trim the passage.`
    : `That's too long for a card (about ${max} characters fit). Trim the passage to share it as a picture.`;
}

/** Catalogs whose cover pictures the card may fetch. Anything else is drawn without a cover. */
const COVER_HOSTS = ["covers.openlibrary.org", "books.google.com", "assets.hardcover.app", "static.metron.cloud"];

/** Where readers' own uploaded cover art is served from, under the project's storage address. */
const UPLOADED_COVERS_PATH = "/storage/v1/object/public/covers/";

/**
 * True for a cover the cards may fetch: a catalog's picture, or (given the project's storage
 * address) art a reader uploaded for their own copy.
 */
export function quoteCardCoverAllowed(url: string | null | undefined, storageUrl?: string | null): url is string {
  if (!url) return false;
  try {
    const parsed = new URL(url);
    if (parsed.protocol !== "https:" || parsed.port) return false;
    // Google Books serves covers from googleusercontent.com. Open Library hands most of its covers
    // on to the Internet Archive: first to archive.org itself, which sends them to one of its servers.
    if (
      COVER_HOSTS.includes(parsed.hostname) ||
      parsed.hostname.endsWith(".googleusercontent.com") ||
      parsed.hostname === "archive.org" ||
      parsed.hostname.endsWith(".archive.org")
    ) {
      return true;
    }
    return !!storageUrl && parsed.origin === new URL(storageUrl).origin && parsed.pathname.startsWith(UPLOADED_COVERS_PATH);
  } catch {
    return false;
  }
}

/**
 * Where a cover that was sent on (a redirect's Location) may be fetched next, or null when it
 * may not be. A catalog that sends a cover on over plain http is asked over https instead.
 */
export function quoteCardCoverNext(from: string, location: string | null | undefined, storageUrl?: string | null): string | null {
  if (!location) return null;
  try {
    const next = new URL(location, from);
    if (next.protocol === "http:") next.protocol = "https:";
    const address = next.toString();
    return quoteCardCoverAllowed(address, storageUrl) ? address : null;
  } catch {
    return null;
  }
}

/** "frankenstein-quote.png" */
export function quoteCardFileName(title: string): string {
  const slug = title
    .normalize("NFKD")
    .replace(/[^\w\s-]/g, "")
    .trim()
    .toLowerCase()
    .replace(/[\s_-]+/g, "-")
    .slice(0, 40)
    .replace(/^-+|-+$/g, "");
  return `${slug || "book"}-quote.png`;
}

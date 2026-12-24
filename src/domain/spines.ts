/**
 * Book spines for the bookcase's Spines view: every book that isn't being read stands with
 * its spine out, as on a real shelf. No book source has spine pictures, so each spine is
 * drawn from what we know about the book:
 *
 * - thickness from its page count (Lulu's formula for standard paper: pages / 444 + 0.06
 *   inches, on an 8.25 inch book, drawn 1.35x thicker so the titles stay readable);
 * - a slightly different height per title, so a row looks like real books;
 * - colors from its cover (worked out once per cover on the server, src/lib/spine-colors.ts,
 *   and saved in cover_palettes so the website and the iPhone app draw the same spine);
 * - a type style that fits its genre.
 *
 * Every size here is a share of the shelf's height (the tallest a spine can be), so the
 * website (CSS) and the iPhone app (ios/Shared/Spines.swift) lay a spine out the same
 * way at any size. spines.test.ts checks the Swift copy keeps the same numbers.
 */

export type RGB = readonly [number, number, number];

export interface SpinePalette {
  /** The spine's color: the color covering most of the cover. */
  base: string;
  /** The bands and the line above the author: the cover's most distinct, vivid color. */
  accent: string;
  /** Title and author: the accent when it reads well on the base, else cream or ink. */
  ink: string;
}

export const SPINE_CREAM = "#f4ebdd";
export const SPINE_INK = "#1b1a1f";
/** Text on a spine reads at 4.5:1 or better (WCAG AA). */
export const SPINE_MIN_CONTRAST = 4.5;

// ── Size ──────────────────────────────────────────────────────────────────────────────────

/** Pages assumed when neither the copy nor the catalog says. */
export const SPINE_DEFAULT_PAGES = 320;
export const SPINE_MIN_WIDTH = 0.11;
export const SPINE_MAX_WIDTH = 0.36;
/** How much thicker than life a spine is drawn. */
export const SPINE_THICKEN = 1.35;
/** The shortest spine, as a share of the tallest. */
export const SPINE_MIN_HEIGHT = 0.86;

/** The page count a spine is drawn from: the reader's copy, else the catalog's. */
export function spinePages(entryPages: number | null | undefined, bookPages: number | null | undefined): number {
  for (const p of [entryPages, bookPages]) if (typeof p === "number" && Number.isFinite(p) && p > 0) return Math.min(p, 5000);
  return SPINE_DEFAULT_PAGES;
}

/** A spine's thickness, as a share of the shelf's height. */
export function spineWidth(pages: number): number {
  const inches = pages / 444 + 0.06;
  return round4(Math.min(SPINE_MAX_WIDTH, Math.max(SPINE_MIN_WIDTH, (inches / 8.25) * SPINE_THICKEN)));
}

/** A spine's height, as a share of the shelf's height: 86% to 100%, the same for a title everywhere. */
export function spineHeight(title: string): number {
  return round4(SPINE_MIN_HEIGHT + (1 - SPINE_MIN_HEIGHT) * titleHash(title));
}

/** FNV-1a over the title's UTF-16 code units, as 0…1. The Swift copy hashes `title.utf16`. */
export function titleHash(title: string): number {
  let h = 2166136261;
  for (let i = 0; i < title.length; i++) {
    h ^= title.charCodeAt(i);
    h = Math.imul(h, 16777619);
  }
  return (h >>> 0) / 4294967295;
}

// ── Type ──────────────────────────────────────────────────────────────────────────────────

export const SPINE_STYLES = ["engraved", "tech", "condensed", "poster", "heavy", "bookish", "rounded", "plain"] as const;
export type SpineStyle = (typeof SPINE_STYLES)[number];

export interface SpineType {
  /** Shown in capitals, a little spaced. */
  upper: boolean;
  /** How big the title is set, against the plain style. */
  scale: number;
  /** A letter's average advance, as a share of the type size (with the spacing). */
  advance: number;
}

export const SPINE_TYPE: Record<SpineStyle, SpineType> = {
  engraved: { upper: true, scale: 0.9, advance: 0.78 }, // Cinzel
  tech: { upper: true, scale: 0.82, advance: 0.7 }, // Exo 2
  condensed: { upper: true, scale: 1, advance: 0.52 }, // Oswald
  poster: { upper: true, scale: 1.15, advance: 0.44 }, // Bebas Neue
  heavy: { upper: true, scale: 1, advance: 0.52 }, // Anton
  bookish: { upper: false, scale: 0.85, advance: 0.56 }, // Libre Baskerville
  rounded: { upper: false, scale: 0.95, advance: 0.53 }, // Fredoka
  plain: { upper: false, scale: 0.9, advance: 0.52 }, // Fraunces (a serif on the iPhone)
};

/** Which type style each genre's spines get (genre slugs from src/domain/genres.ts). */
export const GENRE_SPINE_STYLE: Record<string, SpineStyle> = {
  fantasy: "engraved",
  "historical-fiction": "engraved",
  religion: "engraved",
  "science-fiction": "tech",
  science: "tech",
  horror: "condensed",
  "true-crime": "condensed",
  mystery: "condensed",
  thriller: "poster",
  "young-adult": "poster",
  adventure: "poster",
  business: "poster",
  dystopian: "heavy",
  classics: "bookish",
  "literary-fiction": "bookish",
  poetry: "bookish",
  history: "bookish",
  biography: "bookish",
  memoir: "bookish",
  philosophy: "bookish",
  "short-stories": "bookish",
  politics: "bookish",
  plays: "bookish",
  humor: "rounded",
  children: "rounded",
  cooking: "rounded",
  "graphic-novels": "rounded",
  "self-help": "rounded",
};

export function spineStyle(genre: string | null | undefined): SpineStyle {
  return (genre && GENRE_SPINE_STYLE[genre]) || "plain";
}

// ── Layout ────────────────────────────────────────────────────────────────────────────────

/** The two accent bands near the top, and the room the title leaves above and below it. */
export const SPINE_BANDS = [
  { top: 0.047, opacity: 0.9 },
  { top: 0.073, opacity: 0.5 },
] as const;
export const SPINE_BAND_HEIGHT = 0.013;
export const SPINE_TITLE_TOP = 0.107;
export const SPINE_TITLE_BOTTOM = 0.027;
/** Spines thinner than this give the title the whole length (no author). */
export const SPINE_AUTHOR_MIN_WIDTH = 0.18;
/** Spines this thick may set a long title on two lines. */
export const SPINE_TWO_LINE_MIN_WIDTH = 0.2;
/** The biggest a title is set, before its style's scale; and the smallest. */
export const SPINE_TITLE_MAX = 0.09;
export const SPINE_TITLE_MIN = 0.05;
export const SPINE_LINE_HEIGHT = 1.18;
/** Author type: a share of the width, kept between these. */
export const SPINE_AUTHOR_MIN = 0.043;
export const SPINE_AUTHOR_MAX = 0.05;
/** The author's caps are spaced, so a letter takes about this much of the type size. */
export const SPINE_AUTHOR_ADVANCE = 0.72;
/** The line above the author and the room around it. */
export const SPINE_AUTHOR_PAD = 0.1;

export interface SpineLayout {
  /** Thickness and height, as shares of the shelf's height. */
  width: number;
  height: number;
  style: SpineStyle;
  /** One line, or two for a long title on a thick spine. */
  lines: string[];
  /** The title's type size, as a share of the shelf's height. */
  titleSize: number;
  /** The author's surname, or null on a thin spine. */
  author: string | null;
  authorSize: number;
}

/** Curly apostrophes don't sit right in vertical type, so they're drawn straight. */
export const spineText = (s: string) => s.replace(/[\u2018\u2019]/g, "'").replace(/\s+/g, " ").trim();

/** The last word of an author's name ("Le Guin" stays "Guin": short is what fits). */
export function surname(author: string | null | undefined): string | null {
  const words = spineText((author ?? "").replace(/\./g, ". ")).split(" ").filter(Boolean);
  return words.length ? words[words.length - 1] : null;
}

/**
 * How one spine is drawn. Works the title's size out from its length, so it doesn't need to
 * measure text: a long title shrinks, then (on a thick spine) takes two lines split at the
 * space nearest its middle; the views still cut anything left over with an ellipsis.
 */
export function spineLayout(book: { title: string; author?: string | null; pages: number; genre?: string | null }): SpineLayout {
  const width = spineWidth(book.pages);
  const height = spineHeight(book.title);
  const style = spineStyle(book.genre);
  const type = SPINE_TYPE[style];
  const title = spineText(book.title) || "Untitled";

  let author = width >= SPINE_AUTHOR_MIN_WIDTH ? surname(book.author) : null;
  const authorSize = round4(Math.min(SPINE_AUTHOR_MAX, Math.max(SPINE_AUTHOR_MIN, width * 0.3)));
  let authorRoom = author ? author.length * SPINE_AUTHOR_ADVANCE * authorSize + SPINE_AUTHOR_PAD : 0;
  // A long surname would crowd the title out: leave it off.
  if (author && authorRoom > height * 0.45) {
    author = null;
    authorRoom = 0;
  }
  const room = height - SPINE_TITLE_TOP - SPINE_TITLE_BOTTOM - authorRoom;
  const biggest = Math.min(width * 0.5, SPINE_TITLE_MAX) * type.scale;
  const fit = (text: string) => room / (Math.max(1, text.length) * type.advance);

  const one = Math.min(biggest, fit(title));
  let lines = [title];
  let size = one;
  if (one < Math.max(SPINE_TITLE_MIN, width * 0.3) && width >= SPINE_TWO_LINE_MIN_WIDTH) {
    const two = splitTitle(title);
    if (two) {
      // Two lines side by side across the spine, with room at the edges.
      const across = (width * 0.86) / (2 * SPINE_LINE_HEIGHT);
      const both = Math.min(width * 0.34 * type.scale, across, fit(two[0]), fit(two[1]));
      if (both > one) {
        lines = two;
        size = both;
      }
    }
  }
  return { width, height, style, lines, titleSize: round4(Math.max(size, SPINE_TITLE_MIN * 0.8)), author, authorSize };
}

/** A title split in two at the space nearest its middle, or null for one word. */
export function splitTitle(title: string): [string, string] | null {
  const mid = title.length / 2;
  let best = -1;
  for (let i = 0; i < title.length; i++) {
    if (title[i] === " " && (best < 0 || Math.abs(i - mid) < Math.abs(best - mid))) best = i;
  }
  return best < 0 ? null : [title.slice(0, best), title.slice(best + 1)];
}

// ── Colors ────────────────────────────────────────────────────────────────────────────────

export function parseHex(hex: string): RGB | null {
  const m = /^#([0-9a-f]{6})$/i.exec(hex);
  if (!m) return null;
  const n = parseInt(m[1], 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

export const toHex = (c: RGB) => `#${c.map((v) => Math.round(Math.min(255, Math.max(0, v))).toString(16).padStart(2, "0")).join("")}`;

export function luminance([r, g, b]: RGB): number {
  const ch = (v: number) => {
    const s = v / 255;
    return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  };
  return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b);
}

export function contrast(a: RGB, b: RGB): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

/** How colorful: 0 for grays, 1 for a pure hue. */
export function chroma([r, g, b]: RGB): number {
  return (Math.max(r, g, b) - Math.min(r, g, b)) / 255;
}

const distance = (a: RGB, b: RGB) => Math.hypot(a[0] - b[0], a[1] - b[1], a[2] - b[2]);

/**
 * The cover's main colors by median cut: the box of pixels with the widest spread of any one
 * channel is split at its median along that channel until there are `count` boxes; each box's
 * average is one color, its share of the pixels its share of the cover. Biggest first.
 */
export function coverColors(rgb: Uint8Array | readonly number[], count = 6): { color: RGB; share: number }[] {
  const n = Math.floor(rgb.length / 3);
  if (n === 0) return [];
  const all = Array.from({ length: n }, (_, i) => i);
  let boxes: number[][] = [all];
  const spread = (box: number[]) => {
    let best = { channel: 0, range: -1 };
    for (let c = 0; c < 3; c++) {
      let lo = 255;
      let hi = 0;
      for (const p of box) {
        const v = rgb[p * 3 + c];
        if (v < lo) lo = v;
        if (v > hi) hi = v;
      }
      if (hi - lo > best.range) best = { channel: c, range: hi - lo };
    }
    return best;
  };
  while (boxes.length < count) {
    let pick = -1;
    let pickSpread = { channel: 0, range: 0 };
    boxes.forEach((box, i) => {
      if (box.length < 2) return;
      const s = spread(box);
      if (s.range > pickSpread.range || (s.range === pickSpread.range && pick >= 0 && box.length > boxes[pick].length)) {
        pick = i;
        pickSpread = s;
      }
    });
    if (pick < 0 || pickSpread.range === 0) break;
    const c = pickSpread.channel;
    const sorted = [...boxes[pick]].sort((a, b) => rgb[a * 3 + c] - rgb[b * 3 + c] || a - b);
    const half = Math.floor(sorted.length / 2);
    boxes = [...boxes.slice(0, pick), sorted.slice(0, half), sorted.slice(half), ...boxes.slice(pick + 1)];
  }
  // Each box's average, then every pixel goes to the nearest of them (a split can cut one
  // color in two), and colors that end up the same are counted as one.
  const means = boxes.map((box) => {
    const sum = [0, 0, 0];
    for (const p of box) for (let c = 0; c < 3; c++) sum[c] += rgb[p * 3 + c];
    return sum.map((s) => Math.round(s / box.length)) as unknown as RGB;
  });
  const merged: RGB[] = [];
  for (const m of means) if (!merged.some((x) => distance(x, m) < 8)) merged.push(m);
  const sums = merged.map(() => [0, 0, 0, 0]);
  for (let p = 0; p < n; p++) {
    const px: RGB = [rgb[p * 3], rgb[p * 3 + 1], rgb[p * 3 + 2]];
    let k = 0;
    for (let j = 1; j < merged.length; j++) if (distance(px, merged[j]) < distance(px, merged[k])) k = j;
    for (let c = 0; c < 3; c++) sums[k][c] += px[c];
    sums[k][3]++;
  }
  return sums
    .filter((s) => s[3] > 0)
    .map((s) => ({ color: [Math.round(s[0] / s[3]), Math.round(s[1] / s[3]), Math.round(s[2] / s[3])] as RGB, share: s[3] / n }))
    .sort((a, b) => b.share - a.share || luminance(a.color) - luminance(b.color));
}

const CREAM = parseHex(SPINE_CREAM)!;
const INK = parseHex(SPINE_INK)!;

export const mixColors = (a: RGB, b: RGB, t: number): RGB => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];

/**
 * A spine's colors from its cover's pixels (RGB, 3 bytes each; the server reads a 48×72 copy).
 * The text always reads at 4.5:1: when neither cream nor ink does on the cover's color, the
 * spine's color is darkened (or lightened) just enough.
 */
export function spinePalette(rgb: Uint8Array | readonly number[]): SpinePalette | null {
  const colors = coverColors(rgb, 6);
  if (!colors.length) return null;
  let base = colors[0].color.map(Math.round) as unknown as RGB;
  let best: { score: number; color: RGB } | null = null;
  for (const { color, share } of colors.slice(1)) {
    if (share < 0.03) continue;
    const score = distance(color, base) * (0.5 + chroma(color));
    if (!best || score > best.score) best = { score, color };
  }
  const accent = best?.color ?? (luminance(base) < 0.4 ? CREAM : INK);
  let ink: RGB;
  if (contrast(accent, base) >= SPINE_MIN_CONTRAST) ink = accent;
  else {
    ink = contrast(CREAM, base) >= contrast(INK, base) ? CREAM : INK;
    for (let step = 1; contrast(ink, base) < SPINE_MIN_CONTRAST && step <= 20; step++) {
      base = mixColors(base, ink === CREAM ? [0, 0, 0] : [255, 255, 255], 0.06).map(Math.round) as unknown as RGB;
    }
  }
  return { base: toHex(base), accent: toHex(accent), ink: toHex(ink) };
}

/**
 * Colors for a spine whose cover hasn't been read yet (or has none): one of a few bookish
 * cloths, picked by the title so it stays the same.
 */
export const SPINE_CLOTHS: readonly SpinePalette[] = [
  { base: "#2f3e5c", accent: "#c9a45c", ink: "#f4ebdd" }, // navy, gold
  { base: "#6b2630", accent: "#e2c08d", ink: "#f4ebdd" }, // oxblood
  { base: "#2e4a3a", accent: "#d8c49a", ink: "#f4ebdd" }, // bottle green
  { base: "#d9cdb4", accent: "#7a3b2e", ink: "#1b1a1f" }, // linen
  { base: "#3a3340", accent: "#b9a2d0", ink: "#f4ebdd" }, // plum
  { base: "#8a5a2b", accent: "#f0d9a8", ink: "#f4ebdd" }, // tan leather
  { base: "#c4d3d6", accent: "#2f5560", ink: "#1b1a1f" }, // duck egg
  { base: "#1f2429", accent: "#d06a4e", ink: "#f4ebdd" }, // charcoal, coral
];

export function fallbackPalette(title: string): SpinePalette {
  return SPINE_CLOTHS[Math.floor(titleHash(title) * SPINE_CLOTHS.length) % SPINE_CLOTHS.length];
}

/** A stored palette, checked: anything unreadable or under 4.5:1 gives null. */
export function parsePalette(row: unknown): SpinePalette | null {
  if (!row || typeof row !== "object") return null;
  const { base, accent, ink } = row as Record<string, unknown>;
  if (typeof base !== "string" || typeof accent !== "string" || typeof ink !== "string") return null;
  const [b, a, i] = [parseHex(base), parseHex(accent), parseHex(ink)];
  if (!b || !a || !i || contrast(b, i) < SPINE_MIN_CONTRAST - 0.01) return null;
  return { base: base.toLowerCase(), accent: accent.toLowerCase(), ink: ink.toLowerCase() };
}

/** The longest cover address a palette is kept for. */
export const MAX_PALETTE_URL = 500;

function round4(v: number) {
  return Math.round(v * 10000) / 10000;
}

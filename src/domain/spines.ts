/**
 * Book spines for the bookcase's Spines view: every book that isn't being read stands with
 * its spine out, as on a real shelf. No book source has spine pictures, so each spine is
 * drawn from what we know about the book:
 *
 * - thickness from its page count (Lulu's formula for standard paper: pages / 444 + 0.06
 *   inches, on an 8.25 inch book, drawn 1.35x thicker so the titles stay readable);
 * - a slightly different height per title, so a row looks like real books;
 * - colors from its cover (worked out once per cover on the server, src/lib/spine-colors.ts,
 *   and saved in cover_palettes so the website and the iPhone app draw the same spine), toned
 *   when it's drawn (`spinePaint`) so they look printed instead of lit up on a screen;
 * - a type style and a binding that fit its genre (spine-bindings.ts). Books of one series share
 *   a binding and a height.
 *
 * Every size here is a share of the shelf's height (the tallest a spine can be), so the
 * website (CSS) and the iPhone app (ios/Shared/Spines.swift) lay a spine out the same
 * way at any size. spines.test.ts checks the Swift copy keeps the same numbers.
 */

import { SPINE_ADVANCES } from "./spine-advances";
import { spineBinding, spineFrame, type SpineBinding, type SpineMark, type SpineRect } from "./spine-bindings";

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

/**
 * A spine's height, as a share of the shelf's height: 86% to 100%, the same for a title everywhere.
 * Books of one series go by the series, so they stand level.
 */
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
}

export const SPINE_TYPE: Record<SpineStyle, SpineType> = {
  engraved: { upper: true, scale: 0.9 }, // Cinzel
  tech: { upper: true, scale: 0.82 }, // Exo 2
  condensed: { upper: true, scale: 1 }, // Oswald
  poster: { upper: true, scale: 1.15 }, // Bebas Neue
  heavy: { upper: true, scale: 1 }, // Anton
  bookish: { upper: false, scale: 0.85 }, // Libre Baskerville
  rounded: { upper: false, scale: 0.95 }, // Fredoka
  plain: { upper: false, scale: 0.9 }, // Fraunces (a serif on the iPhone)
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

/** Spines thinner than this give the title the whole length (no author). */
export const SPINE_AUTHOR_MIN_WIDTH = 0.17;
/** Letters set in capitals are spaced a little, and the author's a little more (shares of the type size). */
export const SPINE_CAPS_TRACKING = 0.04;
export const SPINE_AUTHOR_TRACKING = 0.08;
export const SPINE_LINE_HEIGHT = 1.12;
/** One line of a title takes at most this much of the room across. */
export const SPINE_ONE_LINE = 0.62;
/** Two lines are used when they set the title at least this much bigger than one. */
export const SPINE_TWO_LINE_GAIN = 1.12;
/** A title that would come out smaller than this is set without its subtitle. */
export const SPINE_TITLE_SMALL = 0.042;
/** From this size a title reads comfortably, so it gives up room to the author only down to here. */
export const SPINE_TITLE_GOOD = 0.05;
/** The smallest a title is ever set; one too long even for that is cut short. */
export const SPINE_TITLE_MIN = 0.028;
/** The author's type, the longest it may run, and the smallest it's worth setting. */
export const SPINE_AUTHOR_SIZE = 0.047;
export const SPINE_AUTHOR_MAX_LENGTH = 0.25;
export const SPINE_AUTHOR_MIN = 0.03;
/** The author goes on when the title keeps this much of the size it has alone. */
export const SPINE_AUTHOR_COST = 0.68;

export interface SpineLayout {
  /** Thickness and height, as shares of the shelf's height. */
  width: number;
  height: number;
  style: SpineStyle;
  binding: SpineBinding;
  /** The rules, blocks and bands printed on it, painted in this order. */
  marks: SpineMark[];
  /** The title: one line, or two when that sets it bigger, and its type size. */
  title: SpineRect & { lines: string[]; size: number };
  /** The author's surname, or null when it would crowd the title. `across`: set level, in the title's face. */
  author: (SpineRect & { text: string; size: number; across: boolean }) | null;
}

/** Curly apostrophes don't sit right in vertical type, so they're drawn straight. */
export const spineText = (s: string) => s.replace(/[\u2018\u2019]/g, "'").replace(/\s+/g, " ").trim();

/** The last word of an author's name ("Le Guin" stays "Guin": short is what fits). */
export function surname(author: string | null | undefined): string | null {
  const words = spineText((author ?? "").replace(/\./g, ". ")).split(" ").filter(Boolean);
  return words.length ? words[words.length - 1] : null;
}

/** The main title, without a subtitle or a series note: "Mistborn: The Final Empire" is "Mistborn". */
export function mainTitle(title: string): string {
  let short = title;
  for (const mark of [": ", " (", " [", " - ", " \u2013 ", " \u2014 "]) {
    const at = short.indexOf(mark);
    if (at >= 0) short = short.slice(0, at);
  }
  return short.trim() || title.trim();
}

/** How long a line runs at type size 1, from the faces' own letter widths. */
export function textLength(text: string, face: SpineStyle | "author"): number {
  const upper = face === "author" || SPINE_TYPE[face].upper;
  const tracking = face === "author" ? SPINE_AUTHOR_TRACKING : upper ? SPINE_CAPS_TRACKING : 0;
  const advances = SPINE_ADVANCES[face];
  let sum = 0;
  for (const letter of (upper ? text.toUpperCase() : text).normalize("NFD")) {
    if (/\p{M}/u.test(letter)) continue;
    const code = letter.codePointAt(0)!;
    // A letter the table doesn't have: Chinese, Japanese and Korean are square, others average.
    sum += (advances[code - 32] ?? (code >= 0x2e80 ? 1050 : 640)) / 1000 + tracking;
  }
  return sum;
}

/** A title as big as it goes in its box: on one line, or on two when that's clearly bigger. */
export function fitTitle(title: string, style: SpineStyle, box: SpineRect, max: number): { lines: string[]; size: number } {
  const { scale } = SPINE_TYPE[style];
  const fits = (line: string) => box.h / Math.max(0.01, textLength(line, style));
  const one = Math.min(max * scale, box.w * SPINE_ONE_LINE * Math.max(1, scale), fits(title));
  const split = splitTitle(title);
  if (split) {
    const two = Math.min(max * scale * 0.86, box.w / (2 * SPINE_LINE_HEIGHT), fits(split[0]), fits(split[1]));
    if (two > one * SPINE_TWO_LINE_GAIN) return { lines: split, size: two };
  }
  return { lines: [title], size: one };
}

/**
 * How one spine is drawn. The lettering is fitted from the faces' letter widths, so a title is
 * whole and as big as its spine allows, with no measuring in the browser. Give a book of a series
 * its `series` (seriesKey) and every book of it gets the same binding and height.
 */
export function spineLayout(book: { title: string; author?: string | null; pages: number; genre?: string | null; series?: string | null }): SpineLayout {
  const key = book.series || book.title;
  const width = spineWidth(book.pages);
  const height = spineHeight(key);
  const style = spineStyle(book.genre);
  const binding = spineBinding(book.genre, titleHash(`${key}|spine`));
  const full = spineText(book.title) || "Untitled";

  const set = (author: number) => {
    const frame = spineFrame(binding, width, height, author);
    let title = fitTitle(full, style, frame.title, frame.titleMax);
    if (title.size < SPINE_TITLE_SMALL) {
      const short = fitTitle(mainTitle(full), style, frame.title, frame.titleMax);
      if (short.size > title.size) title = short;
    }
    return { frame, title };
  };

  let { frame, title } = set(0);
  let author: SpineLayout["author"] = null;
  const name = width >= SPINE_AUTHOR_MIN_WIDTH ? surname(book.author) : null;
  if (name) {
    // Between raised bands the author is set across the spine, in the title's own face.
    const across = binding === "bands";
    const long = textLength(name, across ? style : "author");
    const withAuthor = set(across ? 1 : Math.min(SPINE_AUTHOR_MAX_LENGTH, long * SPINE_AUTHOR_SIZE + 0.01));
    const box = withAuthor.frame.author!;
    const size = Math.min(SPINE_AUTHOR_SIZE, across ? box.h * 0.8 : width * 0.42, (across ? box.w : box.h) / long);
    // A jacket is made to carry its author, so there the title gives up more.
    const least = binding === "jacket" ? SPINE_AUTHOR_COST * 0.75 : SPINE_AUTHOR_COST;
    if (size >= SPINE_AUTHOR_MIN && withAuthor.title.size >= Math.min(title.size * 0.95, Math.max(SPINE_TITLE_GOOD, title.size * least))) {
      ({ frame, title } = withAuthor);
      author = { ...round(box), text: name, size: round4(size), across };
    }
  }
  return {
    width,
    height,
    style,
    binding,
    marks: frame.marks.map(round),
    title: { ...round(frame.title), lines: title.lines, size: round4(Math.max(title.size, SPINE_TITLE_MIN)) },
    author,
  };
}

const round = <T extends SpineRect>(box: T): T => ({ ...box, x: round4(box.x), y: round4(box.y), w: round4(box.w), h: round4(box.h) });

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

/** What a spine is painted with: its palette, toned, and the colors that follow from it. */
export interface SpinePaint extends SpinePalette {
  /** A block of the accent color that lettering stands on, and that lettering. */
  plate: string;
  plateInk: string;
  /** A pasted title label and its lettering. */
  paper: string;
  paperInk: string;
}

/** Hue in degrees, saturation and lightness 0 to 1. */
function toHsl(c: RGB): [number, number, number] {
  const [r, g, b] = [c[0] / 255, c[1] / 255, c[2] / 255];
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  const d = max - min;
  if (d === 0) return [0, 0, l];
  const h = max === r ? ((g - b) / d + 6) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return [h * 60, d / (1 - Math.abs(2 * l - 1)), l];
}

function fromHsl(h: number, s: number, l: number): RGB {
  const c = (1 - Math.abs(2 * l - 1)) * s;
  const x = c * (1 - Math.abs(((h / 60) % 2) - 1));
  const m = l - c / 2;
  const [r, g, b] = h < 60 ? [c, x, 0] : h < 120 ? [x, c, 0] : h < 180 ? [0, c, x] : h < 240 ? [0, x, c] : h < 300 ? [x, 0, c] : [c, 0, x];
  return rounded([(r + m) * 255, (g + m) * 255, (b + m) * 255]);
}

const rounded = (c: RGB): RGB => [Math.round(c[0]), Math.round(c[1]), Math.round(c[2])];
const between = (v: number, low: number, high: number) => Math.min(high, Math.max(low, v));

const LIGHT: RGB = [250, 243, 230];
const DARK: RGB = [20, 18, 22];
const PAPER = parseHex("#efe3c8")!;

/** Mixes `color` toward `target` a little at a time until it stands out from `other` enough to read. */
function untilReads(color: RGB, other: RGB, target: RGB): RGB {
  let c = color;
  for (let i = 0; i < 40 && contrast(c, other) < SPINE_MIN_CONTRAST + 0.1; i++) c = rounded(mixColors(c, target, 0.12));
  return c;
}

/**
 * A palette as it would come off a press: no pure black cloth, no colors only a screen can show.
 * A black cover becomes a very dark cloth leaning to its accent; vivid ones are calmed. The
 * lettering still reads at 4.5:1 on whatever it stands on.
 */
export function spinePaint(palette: SpinePalette): SpinePaint {
  const cover = parseHex(palette.base)!;
  const vivid = parseHex(palette.accent)!;
  let [h, s, l] = toHsl(cover);
  if (l < 0.13) {
    if (chroma(cover) < 0.06 && chroma(vivid) > 0.2) {
      h = toHsl(vivid)[0];
      s = 0.1;
    }
    s = Math.min(s, 0.26);
    l = 0.085 + l * 0.5;
  } else {
    s = Math.min(s, l > 0.3 && l < 0.7 ? 0.62 : 0.7);
    if (l > 0.93) l = 0.91;
    if (chroma(cover) > 0.7) {
      l = Math.min(l, 0.36);
      s = Math.min(s, 0.56);
    }
  }
  let base = fromHsl(h, s, l);
  const dark = contrast(LIGHT, base) >= contrast(DARK, base);

  const calm = (c: RGB): RGB => {
    if (chroma(c) <= 0.55) return c;
    const [ch, cs, cl] = toHsl(c);
    return fromHsl(ch, Math.min(cs, 0.66), between(cl, 0.5, 0.68));
  };
  let accent = calm(vivid);
  const ink = untilReads(palette.ink === palette.accent ? accent : parseHex(palette.ink)!, base, dark ? LIGHT : DARK);
  // A cloth in between light and dark carries neither, so it gives way.
  for (let i = 0; i < 20 && contrast(ink, base) < SPINE_MIN_CONTRAST; i++) base = rounded(mixColors(base, dark ? [0, 0, 0] : [255, 255, 255], 0.06));
  if (contrast(accent, base) < 1.9) accent = rounded(mixColors(accent, dark ? LIGHT : DARK, 0.35));

  const plateInk = contrast(INK, accent) >= contrast(CREAM, accent) ? INK : CREAM;
  const plate = untilReads(accent, plateInk, plateInk === INK ? [255, 255, 255] : [0, 0, 0]);
  const paper = rounded(luminance(base) > 0.3 ? mixColors(base, [0, 0, 0], 0.72) : mixColors(PAPER, accent, 0.1));
  const paperInk = contrast(INK, paper) >= contrast(CREAM, paper) ? INK : CREAM;
  return { base: toHex(base), accent: toHex(accent), ink: toHex(ink), plate: toHex(plate), plateInk: toHex(plateInk), paper: toHex(paper), paperInk: toHex(paperInk) };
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

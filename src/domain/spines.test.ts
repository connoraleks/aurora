import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { GENRES } from "./genres";
import {
  GENRE_SPINE_STYLE,
  SPINE_AUTHOR_ADVANCE,
  SPINE_AUTHOR_MAX,
  SPINE_AUTHOR_MIN,
  SPINE_AUTHOR_MIN_WIDTH,
  SPINE_AUTHOR_PAD,
  SPINE_BANDS,
  SPINE_BAND_HEIGHT,
  SPINE_CLOTHS,
  SPINE_DEFAULT_PAGES,
  SPINE_LINE_HEIGHT,
  SPINE_MIN_HEIGHT,
  SPINE_STYLES,
  SPINE_THICKEN,
  SPINE_TITLE_BOTTOM,
  SPINE_TITLE_MAX,
  SPINE_TITLE_MIN,
  SPINE_TITLE_TOP,
  SPINE_TWO_LINE_MIN_WIDTH,
  SPINE_TYPE,
  SPINE_MAX_WIDTH,
  SPINE_MIN_CONTRAST,
  SPINE_MIN_WIDTH,
  contrast,
  coverColors,
  fallbackPalette,
  parseHex,
  parsePalette,
  spineHeight,
  spineLayout,
  spinePages,
  spinePalette,
  spineStyle,
  spineText,
  spineWidth,
  splitTitle,
  surname,
  titleHash,
} from "./spines";

/** A w×h picture where `paint` gives each pixel's color. */
function picture(w: number, h: number, paint: (x: number, y: number) => [number, number, number]) {
  const out = new Uint8Array(w * h * 3);
  for (let y = 0; y < h; y++) for (let x = 0; x < w; x++) out.set(paint(x, y), (y * w + x) * 3);
  return out;
}

describe("spine size", () => {
  it("is as thick as the book, within limits", () => {
    expect(spineWidth(320)).toBeCloseTo(((320 / 444 + 0.06) / 8.25) * 1.35, 3);
    expect(spineWidth(20)).toBe(SPINE_MIN_WIDTH);
    expect(spineWidth(3000)).toBe(SPINE_MAX_WIDTH);
    expect(spineWidth(800)).toBeGreaterThan(spineWidth(300));
  });

  it("uses the copy's pages, then the catalog's, then a usual length", () => {
    expect(spinePages(500, 300)).toBe(500);
    expect(spinePages(null, 300)).toBe(300);
    expect(spinePages(0, null)).toBe(320);
    expect(spinePages(undefined, undefined)).toBe(320);
  });

  it("gives each title its own height, always the same", () => {
    expect(titleHash("")).toBeCloseTo(2166136261 / 4294967295, 6);
    // FNV-1a 32 of "a" is 0xe40c292c.
    expect(titleHash("a")).toBeCloseTo(0xe40c292c / 4294967295, 9);
    const h = spineHeight("Piranesi");
    expect(h).toBe(spineHeight("Piranesi"));
    expect(h).toBeGreaterThanOrEqual(0.86);
    expect(h).toBeLessThanOrEqual(1);
  });
});

describe("spine type", () => {
  it("has a style for every genre, and the plain one otherwise", () => {
    for (const slug of Object.keys(GENRE_SPINE_STYLE)) expect(GENRES.some((g) => g.slug === slug), slug).toBe(true);
    expect(spineStyle("fantasy")).toBe("engraved");
    expect(spineStyle("romance")).toBe("plain");
    expect(spineStyle(null)).toBe("plain");
  });

  it("straightens curly apostrophes and keeps only the surname", () => {
    expect(spineText("The Hitchhiker’s Guide")).toBe("The Hitchhiker's Guide");
    expect(surname("J.R.R. Tolkien")).toBe("Tolkien");
    expect(surname("")).toBeNull();
  });

  it("splits a title at the space nearest its middle", () => {
    expect(splitTitle("The Name of the Wind")).toEqual(["The Name of", "the Wind"]);
    expect(splitTitle("Piranesi")).toBeNull();
  });

  it("fits a short title on one line and a long one on a thick spine on two", () => {
    const short = spineLayout({ title: "Dune", author: "Frank Herbert", pages: 600, genre: "science-fiction" });
    expect(short.lines).toEqual(["Dune"]);
    expect(short.author).toBe("Herbert");
    const long = spineLayout({ title: "The Hitchhiker's Guide to the Galaxy and Everything After", author: "Adams", pages: 900, genre: null });
    expect(long.lines.length).toBe(2);
    const thin = spineLayout({ title: "A Long Title For A Thin Book Indeed", author: "Someone", pages: 90, genre: null });
    expect(thin.lines.length).toBe(1);
    expect(thin.author).toBeNull();
    for (const l of [short, long, thin]) {
      expect(l.titleSize).toBeGreaterThan(0);
      // The title's lines fit across the spine.
      expect(l.lines.length * l.titleSize * 1.18).toBeLessThanOrEqual(l.width + 1e-6);
    }
  });
});

describe("spine colors", () => {
  it("finds a cover's main colors, biggest first", () => {
    const red = picture(10, 10, (x) => (x < 7 ? [200, 30, 30] : [20, 20, 140]));
    const colors = coverColors(red, 6);
    expect(colors[0].color).toEqual([200, 30, 30]);
    expect(colors[0].share).toBeCloseTo(0.7, 5);
    expect(colors.reduce((s, c) => s + c.share, 0)).toBeCloseTo(1, 5);
  });

  it("takes the cover's color for the spine and a distinct one for the bands", () => {
    const cover = picture(48, 72, (x, y) => (y > 60 ? [235, 200, 60] : x < 4 ? [250, 250, 250] : [24, 40, 90]));
    const p = spinePalette(cover)!;
    expect(p.base).toBe("#18285a");
    expect(p.accent).toBe("#ebc83c");
    // The yellow reads on the navy, so the title is set in it.
    expect(p.ink).toBe(p.accent);
  });

  it("always keeps the title readable", () => {
    // Mid gray: neither cream nor ink reaches 4.5:1 until the spine is darkened.
    for (const gray of [110, 119, 128, 140]) {
      const p = spinePalette(picture(8, 8, () => [gray, gray, gray]))!;
      expect(contrast(parseHex(p.base)!, parseHex(p.ink)!)).toBeGreaterThanOrEqual(SPINE_MIN_CONTRAST);
    }
    for (let i = 0; i < 40; i++) {
      const c: [number, number, number] = [(i * 53) % 256, (i * 97) % 256, (i * 151) % 256];
      const p = spinePalette(picture(12, 12, (x) => (x < 9 ? c : [255 - c[0], 255 - c[1], 255 - c[2]])))!;
      expect(contrast(parseHex(p.base)!, parseHex(p.ink)!), JSON.stringify(c)).toBeGreaterThanOrEqual(SPINE_MIN_CONTRAST);
    }
  });

  it("has readable cloths for spines with no cover colors yet", () => {
    for (const p of SPINE_CLOTHS) expect(contrast(parseHex(p.base)!, parseHex(p.ink)!), p.base).toBeGreaterThanOrEqual(SPINE_MIN_CONTRAST);
    expect(fallbackPalette("Piranesi")).toBe(fallbackPalette("Piranesi"));
  });

  it("reads only good stored palettes", () => {
    expect(parsePalette({ base: "#18285A", accent: "#ebc83c", ink: "#ebc83c" })).toEqual({ base: "#18285a", accent: "#ebc83c", ink: "#ebc83c" });
    expect(parsePalette({ base: "#777777", accent: "#000000", ink: "#888888" })).toBeNull();
    expect(parsePalette({ base: "red" })).toBeNull();
    expect(parsePalette(null)).toBeNull();
  });
});

describe("the iPhone app's copy (ios/Aurora/Domain/Spines.swift)", () => {
  const swift = readFileSync(join(process.cwd(), "ios/Aurora/Domain/Spines.swift"), "utf8");

  it("keeps the same sizes", () => {
    const numbers: [string, number][] = [
      ["defaultPages", SPINE_DEFAULT_PAGES],
      ["minWidth", SPINE_MIN_WIDTH],
      ["maxWidth", SPINE_MAX_WIDTH],
      ["thicken", SPINE_THICKEN],
      ["minHeight", SPINE_MIN_HEIGHT],
      ["bandHeight", SPINE_BAND_HEIGHT],
      ["titleTop", SPINE_TITLE_TOP],
      ["titleBottom", SPINE_TITLE_BOTTOM],
      ["authorMinWidth", SPINE_AUTHOR_MIN_WIDTH],
      ["twoLineMinWidth", SPINE_TWO_LINE_MIN_WIDTH],
      ["titleMax", SPINE_TITLE_MAX],
      ["titleMin", SPINE_TITLE_MIN],
      ["lineHeight", SPINE_LINE_HEIGHT],
      ["authorMin", SPINE_AUTHOR_MIN],
      ["authorMax", SPINE_AUTHOR_MAX],
      ["authorAdvance", SPINE_AUTHOR_ADVANCE],
      ["authorPad", SPINE_AUTHOR_PAD],
    ];
    for (const [name, value] of numbers) expect(swift, name).toContain(`static let ${name} = ${value}\n`);
    expect(swift).toContain(`static let bands: [(top: Double, opacity: Double)] = [${SPINE_BANDS.map((b) => `(${b.top}, ${b.opacity})`).join(", ")}]`);
  });

  it("keeps the same type styles and genres", () => {
    expect(swift).toContain(`case ${SPINE_STYLES.join(", ")}\n`);
    for (const style of SPINE_STYLES) {
      const t = SPINE_TYPE[style];
      expect(swift, style).toMatch(new RegExp(`\\.${style}: TypeStyle\\(upper: ${t.upper}, scale: ${t.scale}, advance: ${t.advance}, `));
    }
    for (const [genre, style] of Object.entries(GENRE_SPINE_STYLE)) expect(swift, genre).toContain(`"${genre}": .${style}`);
    expect((swift.match(/": \.[a-z]+[,\n]/g) ?? []).length).toBe(Object.keys(GENRE_SPINE_STYLE).length);
  });

  it("keeps the same stand-in cloths, in order", () => {
    const cloths = [...swift.matchAll(/Palette\(base: "(#[0-9a-f]{6})", accent: "(#[0-9a-f]{6})", ink: "(#[0-9a-f]{6})"\)/g)].map((m) => ({ base: m[1], accent: m[2], ink: m[3] }));
    expect(cloths).toEqual(SPINE_CLOTHS);
  });
});

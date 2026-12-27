import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { SPINE_SAMPLE } from "../app/design/spines/sample";
import { GENRES } from "./genres";
import { SPINE_ADVANCES } from "./spine-advances";
import { GENRE_BINDINGS, PLAIN_BINDINGS, SPINE_BINDINGS, SPINE_LABEL_THIN, SPINE_MARKS, SPINE_RULE, spineBinding, spineFrame, type SpineRect } from "./spine-bindings";
import { chroma, contrast, luminance, parseHex } from "./color";
import {
  GENRE_SPINE_STYLE,
  SPINE_AUTHOR_COST,
  SPINE_AUTHOR_MAX_LENGTH,
  SPINE_AUTHOR_MIN,
  SPINE_AUTHOR_MIN_WIDTH,
  SPINE_AUTHOR_SIZE,
  SPINE_AUTHOR_TRACKING,
  SPINE_CAPS_TRACKING,
  SPINE_CLOTHS,
  SPINE_DEFAULT_PAGES,
  SPINE_LINE_HEIGHT,
  SPINE_MAX_WIDTH,
  SPINE_MIN_CONTRAST,
  SPINE_MIN_HEIGHT,
  SPINE_MIN_WIDTH,
  SPINE_ONE_LINE,
  SPINE_STYLES,
  SPINE_THICKEN,
  SPINE_TITLE_GOOD,
  SPINE_TITLE_MIN,
  SPINE_TITLE_SMALL,
  SPINE_TWO_LINE_GAIN,
  SPINE_TYPE,
  coverColors,
  fallbackPalette,
  mainTitle,
  parsePalette,
  spineHeight,
  spineLayout,
  spinePages,
  spinePaint,
  spinePalette,
  spineStyle,
  spineText,
  spineWidth,
  splitTitle,
  surname,
  textLength,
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
    expect(short.title.lines).toEqual(["Dune"]);
    expect(short.author?.text).toBe("Herbert");
    const long = spineLayout({ title: "The Hitchhiker's Guide to the Galaxy and Everything After", author: "Adams", pages: 900, genre: null });
    expect(long.title.lines.length).toBe(2);
    const thin = spineLayout({ title: "A Long Title For A Thin Book Indeed", author: "Someone", pages: 90, genre: null });
    expect(thin.author).toBeNull();
  });

  it("drops a subtitle only when the whole title would be too small", () => {
    expect(mainTitle("Mistborn: The Final Empire")).toBe("Mistborn");
    expect(mainTitle("Dungeon Crawler Carl (Dungeon Crawler Carl, #1)")).toBe("Dungeon Crawler Carl");
    expect(mainTitle("Catch-22")).toBe("Catch-22");
    expect(spineLayout({ title: "Dune: Part One", pages: 700 }).title.lines.join(" ")).toBe("Dune: Part One");
    expect(spineLayout({ title: "Sapiens: A Brief History of Humankind and Everything It Built Along the Way", pages: 100 }).title.lines).toEqual(["Sapiens"]);
  });

  it("knows how long lettering runs, accents and other alphabets included", () => {
    expect(textLength("Dune", "engraved")).toBeCloseTo((828 + 821 + 865 + 632) / 1000 + 4 * SPINE_CAPS_TRACKING, 6);
    expect(textLength("Les Misérables", "bookish")).toBeCloseTo(textLength("Les Miserables", "bookish"), 6);
    expect(textLength("三体", "plain")).toBeCloseTo(2.1, 6);
    for (const face of [...SPINE_STYLES, "author"] as const) expect(SPINE_ADVANCES[face].length, face).toBe(95);
  });
});

describe("spine bindings", () => {
  const authors = ["Stephen King", "Matt Dinniman", "Gabriel García Márquez", "Jordan Abernathy-Whitcombe", null];
  const titles = ["It", "Dune", "The Drawing of the Three", "The Hitchhiker's Guide to the Galaxy", "There Is No Antimemetics Division", "Interpreter", "Do Androids Dream of Electric Sheep?"];
  const inside = (a: SpineRect, w: number, h: number) => a.x >= -1e-3 && a.y >= -1e-3 && a.w > 0 && a.h > 0 && a.x + a.w <= w + 1e-3 && a.y + a.h <= h + 1e-3;

  it("suits the genre, and every genre listed is a real one", () => {
    for (const slug of Object.keys(GENRE_BINDINGS)) expect(GENRES.some((g) => g.slug === slug), slug).toBe(true);
    for (const slug of Object.keys(GENRE_SPINE_STYLE)) expect(GENRE_BINDINGS[slug], slug).toBeTruthy();
    expect(spineBinding("fantasy", 0)).toBe("bands");
    expect(spineBinding("fantasy", 0.99999)).toBe("cloth");
    expect(spineBinding(null, 0.7)).toBe("stripe");
  });

  it("gives the books of one series the same binding and height", () => {
    const books = ["The Gunslinger", "The Drawing of the Three", "The Waste Lands", "Wizard and Glass"].map((title, i) => spineLayout({ title, pages: 200 + i * 150, genre: "fantasy", series: "darktower" }));
    expect(new Set(books.map((b) => b.height)).size).toBe(1);
    expect(new Set(books.map((b) => b.binding)).size).toBe(1);
  });

  it("keeps the lettering whole, inside its spine, and clear of the author and the marks", () => {
    for (const genre of [...Object.keys(GENRE_BINDINGS), null])
      for (const title of titles)
        for (const author of authors)
          for (const pages of [90, 330, 480, 700, 1200]) {
            const l = spineLayout({ title, author, pages, genre });
            const what = `${title}, ${author}, ${pages}, ${genre}: ${JSON.stringify(l)}`;
            const t = l.title;
            expect(inside(t, l.width, l.height), what).toBe(true);
            for (const m of l.marks) expect(inside(m, l.width, l.height), what).toBe(true);
            expect(t.lines.length * t.size * SPINE_LINE_HEIGHT, what).toBeLessThanOrEqual(t.w + 1e-3);
            for (const line of t.lines) expect(textLength(line, l.style) * t.size, what).toBeLessThanOrEqual(t.h + 2e-3);
            if (!l.author) continue;
            const a = l.author;
            expect(inside(a, l.width, l.height), what).toBe(true);
            expect(a.y >= t.y + t.h - 1e-3 || a.y + a.h <= t.y + 1e-3, what).toBe(true);
            expect(textLength(a.text, a.across ? l.style : "author") * a.size, what).toBeLessThanOrEqual((a.across ? a.w : a.h) + 1e-3);
          }
  });

  it("puts the author in the jacket's block and the title on the label", () => {
    const jacket = spineFrame("jacket", 0.25, 0.95, 0.2);
    const block = jacket.marks[0];
    expect(jacket.author!.y).toBeGreaterThan(block.y);
    expect(jacket.title.y + jacket.title.h).toBeLessThan(block.y);
    const label = spineFrame("label", 0.25, 0.95, 0.25);
    const paper = label.marks.find((m) => m.kind === "label")!;
    expect(label.title.y).toBeGreaterThan(paper.y);
    expect(label.title.y + label.title.h).toBeLessThan(paper.y + paper.h);
    expect(label.author!.y).toBeGreaterThan(paper.y + paper.h);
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

  it("paints a spine as if printed, and everything on it still reads", () => {
    const reads = (a: string, b: string) => contrast(parseHex(a)!, parseHex(b)!);
    const palettes = [...SPINE_SAMPLE.map(([, , , , , , base, accent, ink]) => ({ base, accent, ink })), ...SPINE_CLOTHS];
    for (let i = 0; i < 400; i++) {
      const c = (n: number): [number, number, number] => [(i * 53 + n) % 256, (i * 97 + n * 3) % 256, (i * 151 + n * 7) % 256];
      palettes.push(spinePalette(picture(12, 12, (x) => (x < 9 ? c(0) : c(90))))!);
    }
    for (const p of palettes) {
      const paint = spinePaint(p);
      const what = JSON.stringify({ p, paint });
      expect(reads(paint.ink, paint.base), what).toBeGreaterThanOrEqual(SPINE_MIN_CONTRAST);
      expect(reads(paint.plateInk, paint.plate), what).toBeGreaterThanOrEqual(SPINE_MIN_CONTRAST);
      expect(reads(paint.paperInk, paint.paper), what).toBeGreaterThanOrEqual(SPINE_MIN_CONTRAST);
      // No black hole of a book, and no neon one.
      expect(luminance(parseHex(paint.base)!), what).toBeGreaterThan(0.003);
      expect(chroma(parseHex(paint.base)!), what).toBeLessThan(0.65);
      expect(spinePaint(p)).toEqual(paint);
    }
  });

  it("reads only good stored palettes", () => {
    expect(parsePalette({ base: "#18285A", accent: "#ebc83c", ink: "#ebc83c" })).toEqual({ base: "#18285a", accent: "#ebc83c", ink: "#ebc83c" });
    expect(parsePalette({ base: "#777777", accent: "#000000", ink: "#888888" })).toBeNull();
    expect(parsePalette({ base: "red" })).toBeNull();
    expect(parsePalette(null)).toBeNull();
  });
});

describe("the iPhone app's copy (ios/Shared/Spines.swift, SpineBindings.swift, SpineAdvances.swift)", () => {
  const read = (name: string) => readFileSync(join(process.cwd(), "ios/Shared", name), "utf8");
  const swift = read("Spines.swift");
  const bindings = read("SpineBindings.swift");

  it("keeps the same sizes", () => {
    const numbers: [string, number][] = [
      ["defaultPages", SPINE_DEFAULT_PAGES],
      ["minWidth", SPINE_MIN_WIDTH],
      ["maxWidth", SPINE_MAX_WIDTH],
      ["thicken", SPINE_THICKEN],
      ["minHeight", SPINE_MIN_HEIGHT],
      ["authorMinWidth", SPINE_AUTHOR_MIN_WIDTH],
      ["capsTracking", SPINE_CAPS_TRACKING],
      ["authorTracking", SPINE_AUTHOR_TRACKING],
      ["lineHeight", SPINE_LINE_HEIGHT],
      ["oneLine", SPINE_ONE_LINE],
      ["twoLineGain", SPINE_TWO_LINE_GAIN],
      ["titleSmall", SPINE_TITLE_SMALL],
      ["titleGood", SPINE_TITLE_GOOD],
      ["titleMin", SPINE_TITLE_MIN],
      ["authorSize", SPINE_AUTHOR_SIZE],
      ["authorMaxLength", SPINE_AUTHOR_MAX_LENGTH],
      ["authorMin", SPINE_AUTHOR_MIN],
      ["authorCost", SPINE_AUTHOR_COST],
    ];
    for (const [name, value] of numbers) expect(swift, name).toContain(`static let ${name} = ${value}\n`);
    expect(bindings).toContain(`static let labelThin = ${SPINE_LABEL_THIN}\n`);
    expect(bindings).toContain(`static let ruleHeight = ${SPINE_RULE}\n`);
  });

  it("keeps the same type styles and genres", () => {
    expect(swift).toContain(`case ${SPINE_STYLES.join(", ")}\n`);
    for (const style of SPINE_STYLES) {
      const t = SPINE_TYPE[style];
      expect(swift, style).toMatch(new RegExp(`\\.${style}: TypeStyle\\(upper: ${t.upper}, scale: ${t.scale}, `));
    }
    for (const [genre, style] of Object.entries(GENRE_SPINE_STYLE)) expect(swift, genre).toContain(`"${genre}": .${style}`);
    expect((swift.match(/": \.[a-z]+[,\n]/g) ?? []).length).toBe(Object.keys(GENRE_SPINE_STYLE).length);
  });

  it("keeps the same bindings and genres", () => {
    expect(bindings).toContain(`case ${SPINE_BINDINGS.join(", ")}\n`);
    expect(bindings).toContain(`case ${SPINE_MARKS.join(", ")}\n`);
    const listed = Object.fromEntries([...bindings.matchAll(/"([a-z-]+)": \[([^\]]+)\]/g)].map((m) => [m[1], m[2].replace(/[.\s]/g, "").split(",")]));
    expect(listed).toEqual(GENRE_BINDINGS);
    expect(bindings).toContain(`static let plainBindings: [Binding] = [${PLAIN_BINDINGS.map((b) => `.${b}`).join(", ")}]`);
  });

  it("keeps the same letter widths", () => {
    const listed = Object.fromEntries([...read("SpineAdvances.swift").matchAll(/"([a-z]+)": \[([^\]]+)\]/g)].map((m) => [m[1], m[2].split(",").map((n) => n.trim()).filter(Boolean).map(Number)]));
    expect(listed).toEqual(SPINE_ADVANCES);
  });

  it("keeps the same stand-in cloths, in order", () => {
    const cloths = [...swift.matchAll(/Palette\(base: "(#[0-9a-f]{6})", accent: "(#[0-9a-f]{6})", ink: "(#[0-9a-f]{6})"\)/g)].map((m) => ({ base: m[1], accent: m[2], ink: m[3] }));
    expect(cloths).toEqual(SPINE_CLOTHS);
  });
});

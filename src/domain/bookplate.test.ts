import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  BOOKPLATE_FRAMES,
  BOOKPLATE_INKS,
  BOOKPLATE_MOTIFS,
  BOOKPLATE_PAPER,
  INK_COLORS,
  INK_LABELS,
  MOTIF_LABELS,
  bookplateFrame,
  bookplateLabel,
  bookplateLayout,
  bookplateProblem,
  bookplateToStore,
  cleanInitials,
  contentTone,
  initialsFromName,
  motifPath,
  parseBookplate,
  type Bookplate,
} from "./bookplate";

const read = (path: string) => readFileSync(join(process.cwd(), path), "utf8");
const plate = (over: Partial<Bookplate> = {}): Bookplate => ({ frame: "round", ink: "oxblood", motif: "book", initials: "CA", ...over });

describe("initials", () => {
  it("keeps capitals and digits, folds accents, and stops at three", () => {
    expect(cleanInitials("ca")).toBe("CA");
    expect(cleanInitials(" c. a. ")).toBe("CA");
    expect(cleanInitials("Élö")).toBe("ELO");
    expect(cleanInitials("r2d2")).toBe("R2D");
    expect(cleanInitials("书虫 🐛")).toBe("");
  });

  it("suggests the first and last word of a name", () => {
    expect(initialsFromName("Connor Aleks")).toBe("CA");
    expect(initialsFromName("  mary jane watson ")).toBe("MW");
    expect(initialsFromName("Cher")).toBe("C");
    expect(initialsFromName("")).toBe("");
  });
});

describe("parseBookplate", () => {
  it("reads what the database stores", () => {
    expect(parseBookplate({ frame: "seal", ink: "forest", motif: "worm", initials: "CA" })).toEqual({ frame: "seal", ink: "forest", motif: "worm", initials: "CA" });
    expect(parseBookplate({ frame: "plate", ink: "navy", initials: "R2" })).toEqual({ frame: "plate", ink: "navy", motif: null, initials: "R2" });
    expect(parseBookplate({ frame: "round", ink: "rust", motif: "cat" })).toEqual({ frame: "round", ink: "rust", motif: "cat", initials: "" });
  });

  it("has none for nothing, or for a frame or ink it can't draw", () => {
    for (const raw of [null, undefined, "round", [], {}, { frame: "hexagon", ink: "navy", motif: "cat" }, { frame: "round", ink: "pink", motif: "cat" }, { frame: "round", ink: "navy" }]) {
      expect(parseBookplate(raw)).toBeNull();
    }
  });

  it("falls back to the initials when a newer app added the drawing", () => {
    expect(parseBookplate({ frame: "round", ink: "navy", motif: "dragon", initials: "CA" })).toEqual({ frame: "round", ink: "navy", motif: null, initials: "CA" });
    expect(parseBookplate({ frame: "round", ink: "navy", motif: "dragon" })).toBeNull();
  });
});

describe("saving", () => {
  it("stores only the parts that are set", () => {
    expect(bookplateToStore(plate())).toEqual({ frame: "round", ink: "oxblood", motif: "book", initials: "CA" });
    expect(bookplateToStore(plate({ initials: "" }))).toEqual({ frame: "round", ink: "oxblood", motif: "book" });
    expect(bookplateToStore(plate({ motif: null, initials: "c a" }))).toEqual({ frame: "round", ink: "oxblood", initials: "CA" });
    expect(bookplateToStore(plate({ motif: null, initials: "" }))).toBeNull();
    expect(bookplateToStore(null)).toBeNull();
  });

  it("says why a bookplate can't be saved", () => {
    expect(bookplateProblem(null)).toBeNull();
    expect(bookplateProblem(plate())).toBeNull();
    expect(bookplateProblem(plate({ motif: null, initials: "" }))).toBe("Pick a drawing or type your initials.");
    expect(bookplateProblem(plate({ initials: "KKK" }))).toBe("Pick different initials.");
  });
});

describe("drawing", () => {
  it("shows both at a readable size and the drawing alone when small", () => {
    const big = bookplateLayout(plate(), 56);
    expect(big.motif).toEqual({ x: 33, y: 20, size: 34, stroke: 2 });
    expect(big.initials).toEqual({ y: 70, size: 17, spacing: 1.5 });
    const small = bookplateLayout(plate(), 36);
    expect(small.motif).toEqual({ x: 24, y: 24, size: 52, stroke: 2.4 });
    expect(small.initials).toBeNull();
  });

  it("centers a drawing alone and a monogram alone", () => {
    expect(bookplateLayout(plate({ initials: "" }), 56)).toEqual({ motif: { x: 27, y: 27, size: 46, stroke: 2 }, initials: null });
    expect(bookplateLayout(plate({ frame: "plate", initials: "" }), 56).motif).toEqual({ x: 25, y: 25, size: 50, stroke: 2 });
    expect(bookplateLayout(plate({ motif: null, initials: "C" }), 24)).toEqual({ motif: null, initials: { y: 51, size: 40, spacing: 0 } });
    expect(bookplateLayout(plate({ motif: null, initials: "MJW" }), 56).initials).toEqual({ y: 51, size: 24, spacing: 1 });
  });

  it("gives a plate's square corners more room", () => {
    const layout = bookplateLayout(plate({ frame: "plate", initials: "MJW" }), 112);
    expect(layout.motif).toEqual({ x: 30, y: 15, size: 40, stroke: 2 });
    expect(layout.initials).toEqual({ y: 72, size: 15, spacing: 1.5 });
  });

  it("frames it in ink on paper, or paper on a seal's ink", () => {
    expect(contentTone("round")).toBe("ink");
    expect(contentTone("plate")).toBe("ink");
    expect(contentTone("seal")).toBe("paper");
    expect(bookplateFrame("round", false)).toHaveLength(3);
    expect(bookplateFrame("round", true)).toHaveLength(2);
    expect(bookplateFrame("plate", false)).toHaveLength(3);
    // 18 bumps and a middle, twice (paper behind ink), and a fine ring.
    expect(bookplateFrame("seal", false)).toHaveLength(39);
    expect(bookplateFrame("seal", true)).toHaveLength(38);
    expect(bookplateFrame("seal", true)[0]).toEqual({ kind: "circle", cx: 92, cy: 50, r: 8, fill: "paper" });
  });

  it("says what it shows", () => {
    expect(bookplateLabel(plate(), "Sam")).toBe("Sam's bookplate: open book, initials C A");
    expect(bookplateLabel(plate({ initials: "" }))).toBe("Bookplate: open book");
    expect(bookplateLabel(plate({ motif: null }))).toBe("Bookplate: initials C A");
  });
});

describe("the lists", () => {
  it("names every drawing and ink", () => {
    expect(BOOKPLATE_MOTIFS).toHaveLength(30);
    for (const motif of BOOKPLATE_MOTIFS) expect(MOTIF_LABELS[motif], motif).toBeTruthy();
    for (const ink of BOOKPLATE_INKS) expect(INK_LABELS[ink] && INK_COLORS[ink], ink).toBeTruthy();
  });

  it("draws with move, line, curve and close only, so the iPhone app reads the same paths", () => {
    for (const motif of BOOKPLATE_MOTIFS) expect(motifPath(motif), motif).toMatch(/^M[-\d. ]+(?:[MLC][-\d. ]+|Z)*$/);
  });

  it("keeps every ink readable on the paper", () => {
    const luminance = (hex: string) => {
      const [r, g, b] = [1, 3, 5].map((i) => parseInt(hex.slice(i, i + 2), 16) / 255).map((v) => (v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4));
      return 0.2126 * r + 0.7152 * g + 0.0722 * b;
    };
    for (const ink of BOOKPLATE_INKS) expect((luminance(BOOKPLATE_PAPER) + 0.05) / (luminance(INK_COLORS[ink]) + 0.05), ink).toBeGreaterThan(4.5);
  });

  it("matches the database's lists and the iPhone app's", () => {
    const sql = read("supabase/migrations/20270215000100_bookplate.sql");
    const list = (after: string) => [...sql.slice(sql.indexOf(after) + after.length).split(")")[0].matchAll(/'([a-z0-9_]+)'/g)].map((m) => m[1]);
    expect(list("'frame' in (")).toEqual([...BOOKPLATE_FRAMES]);
    expect(list("'ink' in (")).toEqual([...BOOKPLATE_INKS]);
    expect(list("'motif' in (")).toEqual([...BOOKPLATE_MOTIFS]);
    for (const refused of [...sql.slice(sql.indexOf("'initials' not in (")).split(")")[0].matchAll(/'([A-Z]{3})'/g)].map((m) => m[1])) {
      expect(bookplateProblem(plate({ initials: refused })), refused).toBe("Pick different initials.");
    }
    const swift = read("ios/Aurora/Domain/BookplateMotifs.swift");
    for (const motif of BOOKPLATE_MOTIFS) expect(swift, motif).toContain(`"${motif}": "${motifPath(motif)}"`);
  });
});

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { contrast, mix } from "./app-theme";
import { bookShelfLabel, keepsakeShelfLabel, missingShelfLabel, stackRating, stackShelfLabel } from "./shelf-label";
import { KEEPSAKES, SHELF_LABEL_COLORS, SHELF_STYLES } from "./shelf-look";

/** A label's fill as a color and how solid it is: glass lets some of the reflection through. */
function parts(fill: string): { hex: string; alpha: number } {
  const rgba = fill.match(/^rgba\((\d+), (\d+), (\d+), ([\d.]+)\)$/);
  if (!rgba) return { hex: fill, alpha: 1 };
  return { hex: `#${rgba.slice(1, 4).map((c) => Number(c).toString(16).padStart(2, "0")).join("")}`, alpha: Number(rgba[4]) };
}

// The same cases as ShelfLabelTests on iPhone.
describe("shelf labels", () => {
  const book = { title: "Red Rising", author: "Pierce Brown", status: "finished", percent: 100 };

  it("show your stars, or the author until there are some", () => {
    expect(bookShelfLabel({ ...book, rating: 9 })).toEqual({ number: null, title: "Red Rising", second: { kind: "stars", rating: 9 }, end: null });
    expect(bookShelfLabel(book).second).toEqual({ kind: "text", text: "Pierce Brown" });
    expect(bookShelfLabel({ ...book, status: "want_to_read", percent: 0 }).second).toEqual({ kind: "text", text: "Pierce Brown" });
    expect(bookShelfLabel({ ...book, author: null }).second).toEqual({ kind: "text", text: "" });
  });

  it("show how far you are in a book you're reading, rated or not", () => {
    expect(bookShelfLabel({ ...book, status: "reading", percent: 42.6, rating: 8 }).second).toEqual({ kind: "progress", percent: 42.6 });
  });

  it("number a series and date a stack that reaches over years", () => {
    expect(bookShelfLabel({ ...book, number: 2, year: "2025" })).toMatchObject({ number: "#2", end: "2025" });
    expect(bookShelfLabel({ ...book, number: 1.5 }).number).toBe("#1.5");
    expect(stackShelfLabel("Dune", 3, "2024–26")).toEqual({ number: null, title: "Dune", second: { kind: "text", text: "3 books" }, end: "2024–26" });
    expect(stackShelfLabel("Dune", 1).second).toEqual({ kind: "text", text: "1 book" });
    expect(missingShelfLabel("Golden Son", 2)).toEqual({ number: "#2", title: "Golden Son", second: { kind: "text", text: "Not in your library" }, end: null });
  });

  it("leave no keepsake without words", () => {
    expect(keepsakeShelfLabel("tome")).toEqual({ number: null, title: "Tome", second: { kind: "text", text: "Doorstopper" }, end: null });
    for (const k of KEEPSAKES) expect(keepsakeShelfLabel(k).second, k).not.toEqual({ kind: "text", text: "" });
  });

  it("are readable on every shelf", () => {
    const swift = readFileSync(join(process.cwd(), "ios/Aurora/Domain/ShelfLook.swift"), "utf8");
    for (const style of SHELF_STYLES) {
      if (style === "none") continue;
      const c = SHELF_LABEL_COLORS[style];
      const { hex, alpha } = parts(c.fill);
      // At its palest: over the reflection of a white cover.
      const fill = mix("#ffffff", hex, alpha);
      expect(contrast(c.ink, fill), style).toBeGreaterThanOrEqual(7);
      expect(contrast(c.quiet, fill), style).toBeGreaterThanOrEqual(4.5);
      // Stars and the bar are shapes, which need 3:1.
      expect(contrast(c.star, fill), style).toBeGreaterThanOrEqual(3);
      expect(swift, style).toContain(`case .${style}: LabelColors(fill: Tint("${hex}"${alpha < 1 ? `, ${alpha}` : ""}), ink: Tint("${c.ink}"), quiet: Tint("${c.quiet}"), star: Tint("${c.star}"))`);
    }
  });

  it("gives a stack on a thin shelf the average of its ratings, to the nearest half star", () => {
    // The same cases as ShelfLabelTests.swift.
    expect(stackRating([9, 8])).toBe(9);
    expect(stackRating([10, null, 7])).toBe(9);
    expect(stackRating([6, 7, 6])).toBe(6);
    expect(stackRating([null, undefined])).toBeNull();
    expect(stackRating([])).toBeNull();
  });
});

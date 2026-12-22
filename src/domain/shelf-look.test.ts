import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { ACHIEVEMENTS } from "./achievements";
import { KEEPSAKE_ART, KEEPSAKE_BOX } from "./keepsake-art";
import {
  DEFAULT_SHELF_LOOK,
  KEEPSAKES,
  KEEPSAKE_INFO,
  MAX_KEEPSAKES,
  MAX_SPOT_LENGTH,
  SHELF_BOARD,
  SHELF_LABELS,
  SHELF_MATERIALS,
  SHELF_STYLES,
  KEEPSAKE_WIDTH,
  cleanKeepsakes,
  earnedKeepsakes,
  keepsakeGoal,
  keepsakeHeight,
  keepsakeSpots,
  moveKeepsake,
  cleanSpots,
  keepsakeStand,
  keepsakeStampName,
  parseShelfLook,
  shelfLookToStore,
  toggleKeepsake,
} from "./shelf-look";

const read = (path: string) => readFileSync(join(process.cwd(), path), "utf8");

describe("shelf look", () => {
  it("reads the row other people get and the reader's own settings", () => {
    expect(parseShelfLook({ shelf: "oak", keepsakes: ["plant", "cat"] })).toEqual({ shelf: "oak", keepsakes: ["plant", "cat"], spots: {} });
    expect(parseShelfLook({ bookcase_shelf: "glass", bookcase_keepsakes: ["tome"] })).toEqual({ shelf: "glass", keepsakes: ["tome"], spots: {} });
    expect(parseShelfLook({ shelf: "oak", keepsakes: ["plant"], keepsake_spots: { plant: "finished-2025" } }).spots).toEqual({ plant: "finished-2025" });
    expect(parseShelfLook({ bookcase_shelf: "oak", bookcase_keepsakes: [], bookcase_keepsake_spots: { cat: "reading" } }).spots).toEqual({ cat: "reading" });
  });

  it("falls back to the plain look for anything it can't read", () => {
    for (const row of [null, undefined, {}, { shelf: "marble" }, { shelf: 3, keepsakes: "plant" }]) expect(parseShelfLook(row as never)).toEqual(DEFAULT_SHELF_LOOK);
    expect(parseShelfLook({ shelf: "walnut", keepsakes: ["plant", "sword", "plant", 4] })).toEqual({ shelf: "walnut", keepsakes: ["plant"], spots: {} });
    expect(cleanSpots({ plant: "reading", sword: "reading", cat: "", mug: 3, tome: "x".repeat(201), globe: "x".repeat(200) })).toEqual({
      plant: "reading",
      globe: "x".repeat(200),
    });
    for (const raw of [null, "plant", ["plant"], 3]) expect(cleanSpots(raw)).toEqual({});
  });

  it("keeps known keepsakes, none twice, six at most", () => {
    expect(cleanKeepsakes(["cat", "cat", "plant", null, "dragon"])).toEqual(["cat", "plant"]);
    expect(cleanKeepsakes([...KEEPSAKES])).toHaveLength(MAX_KEEPSAKES);
  });

  it("names every style and gives every board its colors", () => {
    for (const style of SHELF_STYLES) expect(SHELF_LABELS[style], style).toBeTruthy();
    expect(Object.keys(SHELF_MATERIALS)).toEqual(SHELF_STYLES.filter((s) => s !== "none"));
  });
});

describe("keepsakes", () => {
  it("come with stamps that exist, each with its own", () => {
    const stamps = KEEPSAKES.map((k) => KEEPSAKE_INFO[k].stamp);
    expect(new Set(stamps).size).toBe(KEEPSAKES.length);
    for (const k of KEEPSAKES) {
      expect(ACHIEVEMENTS[KEEPSAKE_INFO[k].stamp], k).toBeDefined();
      expect(keepsakeGoal(k), k).not.toBe("");
      expect(keepsakeStampName(k), k).not.toBe("");
    }
    expect(keepsakeGoal("plant")).toBe("Read 7 days in a row");
    expect(keepsakeGoal("bookends")).toBe("Finish your first book");
    expect(keepsakeGoal("candle")).toBe("Read 1,000 pages, in any format");
  });

  it("are earned through their stamps", () => {
    expect(earnedKeepsakes([])).toEqual([]);
    expect(earnedKeepsakes(["regular", "bookworm", "night_owl"])).toEqual(["bookends", "cat"]);
  });

  it("can be set out once earned, up to six, and put away", () => {
    const earned = earnedKeepsakes(KEEPSAKES.map((k) => KEEPSAKE_INFO[k].stamp));
    expect(toggleKeepsake([], "plant", true, earned)).toEqual({ keepsakes: ["plant"] });
    expect(toggleKeepsake(["plant", "cat"], "plant", true, earned)).toEqual({ keepsakes: ["cat", "plant"] });
    expect(toggleKeepsake(["plant", "cat"], "plant", false, earned)).toEqual({ keepsakes: ["cat"] });
    expect(toggleKeepsake([], "plant", true, ["cat"])).toEqual({ error: "Plant comes with the On a roll stamp: read 7 days in a row." });
    const six = KEEPSAKES.slice(0, 6);
    expect(toggleKeepsake(six, "tome", true, earned)).toEqual({ error: "You can set out 6 keepsakes. Put one away first." });
  });

  it("stand one to a section, coming back around", () => {
    expect(keepsakeSpots(["a", "b", "c"], ["plant", "cat"])).toEqual([["plant"], ["cat"], []]);
    expect(keepsakeSpots(["a", "b"], ["plant", "cat", "mug"])).toEqual([["plant", "mug"], ["cat"]]);
    expect(keepsakeSpots([], ["plant"])).toEqual([]);
    expect(keepsakeSpots(["a", "b"], [])).toEqual([[], []]);
  });

  it("stand on the shelf they were moved to, the rest on the shelves nobody chose", () => {
    // The cat was moved to the first shelf: the plant and mug go round the other two.
    expect(keepsakeSpots(["a", "b", "c"], ["plant", "cat", "mug"], { cat: "a" })).toEqual([["cat"], ["plant"], ["mug"]]);
    // Two on one shelf, in the order they were set out.
    expect(keepsakeSpots(["a", "b"], ["plant", "cat"], { plant: "b", cat: "b" })).toEqual([[], ["plant", "cat"]]);
    // A shelf that isn't shown (another arrangement, an empty section) is no spot.
    expect(keepsakeSpots(["a", "b"], ["plant", "cat"], { plant: "finished-2019" })).toEqual([["plant"], ["cat"]]);
    // Every shelf has a chosen keepsake: the others go round all of them.
    expect(keepsakeSpots(["a", "b"], ["plant", "cat", "mug"], { plant: "a", cat: "b" })).toEqual([["plant", "mug"], ["cat"]]);
    // A spot for a keepsake that isn't set out does nothing.
    expect(keepsakeSpots(["a", "b"], ["plant"], { cat: "a" })).toEqual([["plant"], []]);
  });

  it("move to a shelf, and back to finding their own", () => {
    expect(moveKeepsake({}, "plant", "reading")).toEqual({ plant: "reading" });
    expect(moveKeepsake({ plant: "reading", cat: "a" }, "plant", null)).toEqual({ cat: "a" });
    expect(moveKeepsake({}, "plant", "x".repeat(300)).plant).toHaveLength(200);
  });

  it("make a row of their own as tall as its tallest", () => {
    expect(keepsakeHeight("tome")).toBe(0.5);
    expect(keepsakeHeight("plant")).toBeCloseTo(56 / 48, 5);
    for (const k of KEEPSAKES) {
      expect(keepsakeHeight(k), k).toBeGreaterThanOrEqual(0.5);
      expect(keepsakeHeight(k), k).toBeLessThanOrEqual(1.5);
    }
    expect(KEEPSAKE_WIDTH).toBe(0.82);
    // The same numbers as ShelfLookTests on iPhone.
    expect(keepsakeStand(["tome"])).toBe(0.5);
    expect(keepsakeStand(["cat"])).toBe(0.5);
    expect(keepsakeStand(["mug"])).toBe(0.67);
    expect(keepsakeStand(["plant"])).toBe(1.02);
    expect(keepsakeStand(["cat", "plant", "mug"])).toBe(1.02);
    expect(keepsakeStand([])).toBe(0.5);
  });

  it("are saved only when earned", () => {
    expect(shelfLookToStore({ shelf: "oak", keepsakes: ["plant", "cat"] }, ["on_a_roll", "regular"])).toEqual({
      bookcase_shelf: "oak",
      bookcase_keepsakes: ["plant", "cat"],
    });
    expect(shelfLookToStore({ shelf: "none", keepsakes: [] }, [])).toEqual({ bookcase_shelf: "none", bookcase_keepsakes: [] });
    expect(shelfLookToStore({ shelf: "oak", keepsakes: ["plant"] }, [])).toEqual({ error: "Plant comes with the On a roll stamp. Earn it first." });
    expect(shelfLookToStore({ shelf: "marble", keepsakes: [] }, [])).toEqual({ error: "Choose a shelf style." });
    expect(shelfLookToStore({ shelf: "oak", keepsakes: ["sword"] }, [])).toEqual({ error: "That keepsake isn't one we know." });
    expect(shelfLookToStore({ shelf: "oak", keepsakes: [...KEEPSAKES] }, [])).toEqual({ error: "You can set out 6 keepsakes." });
  });

  it("are drawn with move, line, curve and close only, inside their box", () => {
    expect(Object.keys(KEEPSAKE_ART)).toEqual([...KEEPSAKES]);
    for (const k of KEEPSAKES) {
      expect(KEEPSAKE_ART[k].length, k).toBeGreaterThan(0);
      for (const layer of KEEPSAKE_ART[k]) {
        expect(layer.d, k).toMatch(/^M[-\d. ]+(?:[MLC][-\d. ]+|Z)*$/);
        expect(!!layer.fill !== !!layer.stroke, k).toBe(true);
        if (layer.stroke) expect(layer.width, k).toBeGreaterThan(0);
        const numbers = [...layer.d.matchAll(/-?\d+(?:\.\d+)?/g)].map((m) => Number(m[0]));
        numbers.forEach((n, i) => {
          expect(n, k).toBeGreaterThanOrEqual(0);
          expect(n, k).toBeLessThanOrEqual(i % 2 === 0 ? KEEPSAKE_BOX.width : KEEPSAKE_BOX.height);
        });
      }
    }
  });

  it("match the database's lists and the iPhone app's", () => {
    const sql = read("supabase/migrations/20270216000100_shelf_look.sql");
    const pairs = [...sql.matchAll(/when '([a-z_]+)' then '([a-z_]+)'/g)].map((m) => [m[1], m[2]]);
    expect(pairs).toEqual(KEEPSAKES.map((k) => [k, KEEPSAKE_INFO[k].stamp]));
    const styles = [...sql.slice(sql.indexOf("bookcase_shelf in (")).split(")")[0].matchAll(/'([a-z]+)'/g)].map((m) => m[1]);
    expect(styles).toEqual([...SHELF_STYLES]);
    expect(sql).toContain(`cardinality(p) <= ${MAX_KEEPSAKES}`);
    expect(read("supabase/migrations/20270307000100_keepsake_spots.sql")).toContain(`between 1 and ${MAX_SPOT_LENGTH}`);

    // The iPhone app's own copy of the rules (ios/Aurora/Domain/ShelfLook.swift).
    const swift = read("ios/Aurora/Domain/ShelfLook.swift");
    expect(swift).toContain(`case ${KEEPSAKES.join(", ")}\n`);
    const block = (name: string) => swift.slice(swift.indexOf(`var ${name}:`)).split("\n    }\n")[0];
    for (const k of KEEPSAKES) {
      expect(block("name"), k).toContain(`case .${k}: "${KEEPSAKE_INFO[k].name}"`);
      expect(block("stamp"), k).toContain(`case .${k}: "${KEEPSAKE_INFO[k].stamp}"`);
      if (KEEPSAKE_INFO[k].first !== 1) expect(block("first"), k).toContain(`case .${k}: ${KEEPSAKE_INFO[k].first}\n`);
      else expect(block("first"), k).not.toContain(`case .${k}:`);
    }
    expect(block("first")).toContain("default: 1");
    expect(swift).toContain(`case plain = "none"\n        case ${SHELF_STYLES.filter((x) => x !== "none").join(", ")}\n`);
    expect(swift).toContain(`static let maxKeepsakes = ${MAX_KEEPSAKES}`);
    expect(swift).toContain(`static let maxSpotLength = ${MAX_SPOT_LENGTH}`);
    expect(swift).toContain(`static let boardHeight: CGFloat = ${SHELF_BOARD.height}`);
    expect(swift).toContain(`static let boardTop: CGFloat = ${SHELF_BOARD.top}`);
    // "#d9b077" is Tint("#d9b077"); "rgba(190, 215, 230, 0.30)" is Tint("#bed7e6", 0.30).
    const tint = (color: string) => {
      const rgba = color.match(/^rgba\((\d+), (\d+), (\d+), ([\d.]+)\)$/);
      if (!rgba) return `Tint("${color}")`;
      const hex = rgba.slice(1, 4).map((n) => Number(n).toString(16).padStart(2, "0")).join("");
      return `Tint("#${hex}", ${rgba[4]})`;
    };
    for (const style of SHELF_STYLES) {
      expect(swift, style).toContain(`case .${style === "none" ? "plain" : style}: "${SHELF_LABELS[style]}"`);
      if (style === "none") continue;
      const m = SHELF_MATERIALS[style];
      expect(swift, style).toContain(`case .${style}: Material(top: ${tint(m.top)}, faceFrom: ${tint(m.faceFrom)}, faceTo: ${tint(m.faceTo)}, edge: ${tint(m.edge)})`);
    }

    const art = read("ios/Aurora/Domain/KeepsakeArt.swift");
    for (const k of KEEPSAKES) {
      expect(art, k).toContain(`"${k}": [`);
      for (const layer of KEEPSAKE_ART[k]) {
        const parts = [`d: "${layer.d}"`];
        if (layer.fill) parts.push(`fill: "${layer.fill}"`);
        if (layer.stroke) parts.push(`stroke: "${layer.stroke}"`, `width: ${layer.width}`);
        if (layer.opacity != null) parts.push(`opacity: ${layer.opacity}`);
        expect(art, k).toContain(`Layer(${parts.join(", ")})`);
      }
    }
  });
});

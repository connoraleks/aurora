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
  MAX_BEFORE_LENGTH,
  MAX_SPOT_LENGTH,
  MAX_SPOT_ORDER,
  SHELF_BACKS,
  SHELF_EDGES,
  SHELF_EDGE_LABELS,
  SHELF_BACK_LABELS,
  SHELF_BACK_WOOD,
  SHELF_BOARD,
  SHELF_LABELS,
  SHELF_MATERIALS,
  SHELF_STYLES,
  KEEPSAKE_WIDTH,
  cleanKeepsakes,
  earnedKeepsakes,
  keepsakeGaps,
  keepsakeGoal,
  keepsakeHeight,
  keepsakeSpots,
  moveKeepsake,
  cleanSpots,
  keepsakeStand,
  keepsakeStampName,
  nearestTile,
  parseShelfLook,
  placeKeepsake,
  shelfLookToStore,
  toggleKeepsake,
  type Keepsake,
  type KeepsakeSpots,
  type ShelfTile,
} from "./shelf-look";

const read = (path: string) => readFileSync(join(process.cwd(), path), "utf8");

describe("shelf look", () => {
  it("reads the row other people get and the reader's own settings", () => {
    expect(parseShelfLook({ shelf: "oak", keepsakes: ["plant", "cat"] })).toEqual({ shelf: "oak", back: "blur", edge: "labels", keepsakes: ["plant", "cat"], spots: {} });
    expect(parseShelfLook({ shelf: "oak", back: "wood" }).back).toBe("wood");
    expect(parseShelfLook({ shelf: "oak", edge: "thin" }).edge).toBe("thin");
    expect(parseShelfLook({ bookcase_shelf: "oak", bookcase_edge: "thin" }).edge).toBe("thin");
    expect(parseShelfLook({ shelf: "oak", edge: "names" }).edge).toBe("names");
    expect(parseShelfLook({ shelf: "oak", edge: "round" }).edge).toBe("labels");
    expect(parseShelfLook({ bookcase_shelf: "glass", bookcase_back: "none", bookcase_keepsakes: ["tome"] })).toEqual({ shelf: "glass", back: "none", edge: "labels", keepsakes: ["tome"], spots: {} });
    expect(parseShelfLook({ shelf: "oak", keepsakes: ["plant"], keepsake_spots: { plant: { section: "finished-2025" } } }).spots).toEqual({ plant: { section: "finished-2025" } });
    expect(parseShelfLook({ bookcase_shelf: "oak", bookcase_keepsakes: [], bookcase_keepsake_spots: { cat: { section: "reading" } } }).spots).toEqual({ cat: { section: "reading" } });
  });

  it("falls back to the plain look for anything it can't read", () => {
    for (const row of [null, undefined, {}, { shelf: "marble" }, { shelf: 3, keepsakes: "plant" }]) expect(parseShelfLook(row as never)).toEqual(DEFAULT_SHELF_LOOK);
    expect(parseShelfLook({ shelf: "walnut", back: "brick", keepsakes: ["plant", "sword", "plant", 4] })).toEqual({ shelf: "walnut", back: "blur", edge: "labels", keepsakes: ["plant"], spots: {} });
    for (const raw of [null, "plant", ["plant"], 3]) expect(cleanSpots(raw)).toEqual({});
  });

  it("keeps known keepsakes, none twice, seven at most", () => {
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
    expect(keepsakeGoal("bookend_left")).toBe("Start your first book");
    expect(keepsakeGoal("bookends")).toBe("Finish your first book");
    expect(keepsakeGoal("candle")).toBe("Read 1,000 pages, in any format");
  });

  it("are earned through their stamps", () => {
    expect(earnedKeepsakes([])).toEqual([]);
    expect(earnedKeepsakes(["beginnings"])).toEqual(["bookend_left"]);
    expect(earnedKeepsakes(["regular", "bookworm", "night_owl"])).toEqual(["bookends", "cat"]);
  });

  it("can be set out once earned, up to seven, and put away", () => {
    const earned = earnedKeepsakes(KEEPSAKES.map((k) => KEEPSAKE_INFO[k].stamp));
    expect(toggleKeepsake([], "plant", true, earned)).toEqual({ keepsakes: ["plant"] });
    expect(toggleKeepsake(["plant", "cat"], "plant", true, earned)).toEqual({ keepsakes: ["cat", "plant"] });
    expect(toggleKeepsake(["plant", "cat"], "plant", false, earned)).toEqual({ keepsakes: ["cat"] });
    expect(toggleKeepsake([], "plant", true, ["cat"])).toEqual({ error: "Plant comes with the On a roll stamp: read 7 days in a row." });
    const seven = KEEPSAKES.slice(0, 7);
    expect(toggleKeepsake(seven, "tome", true, earned)).toEqual({ error: "You can set out 7 keepsakes. Put one away first." });
  });

  it("stand one to a section, coming back around", () => {
    expect(keepsakeSpots(["a", "b", "c"], ["plant", "cat"])).toEqual([["plant"], ["cat"], []]);
    expect(keepsakeSpots(["a", "b"], ["plant", "cat", "mug"])).toEqual([["plant", "mug"], ["cat"]]);
    expect(keepsakeSpots([], ["plant"])).toEqual([]);
    expect(keepsakeSpots(["a", "b"], [])).toEqual([[], []]);
  });

  // The same cases as ShelfLookTests on iPhone.
  it("stand around a section's books as a pair of bookends until one is moved", () => {
    // The left one came later in the list (it was added to shelves that had the pair): nobody else's turn changes.
    expect(keepsakeSpots(["a", "b", "c"], ["plant", "bookends", "cat", "bookend_left"])).toEqual([["plant"], ["bookend_left", "bookends"], ["cat"]]);
    // Whichever was set out first says where.
    expect(keepsakeSpots(["a", "b"], ["bookend_left", "plant", "bookends"])).toEqual([["bookend_left", "bookends"], ["plant"]]);
    // Either one alone finds its own shelf like the rest.
    expect(keepsakeSpots(["a", "b"], ["plant", "bookend_left"])).toEqual([["plant"], ["bookend_left"]]);
    expect(keepsakeSpots(["a", "b"], ["plant", "bookends"])).toEqual([["plant"], ["bookends"]]);
    // Moving one leaves the other where it stood.
    expect(keepsakeSpots(["a", "b"], ["bookends", "bookend_left"], { bookends: { section: "b" } })).toEqual([["bookend_left"], ["bookends"]]);
    expect(keepsakeSpots(["a", "b"], ["bookends", "bookend_left"], { bookend_left: { section: "b" } })).toEqual([["bookends"], ["bookend_left"]]);
    // A moved pair, as the migration leaves it: side by side in front of the same book.
    const spots: KeepsakeSpots = { bookends: { section: "a", before: "2", order: 1.5 }, bookend_left: { section: "a", before: "2", order: 1.499 }, cat: { section: "a", before: "2", order: 1 } };
    const [standing] = keepsakeSpots(["a"], ["cat", "bookends", "bookend_left"], spots);
    expect(keepsakeGaps("a", [["1"], ["2"]], standing, spots)).toEqual([[], ["cat", "bookend_left", "bookends"], []]);
    // A pair nobody moved has the section's books between it, and the others stay at the end.
    expect(keepsakeGaps("a", [["1"], ["2"]], ["bookend_left", "bookends", "cat"])).toEqual([["bookend_left"], [], ["bookends", "cat"]]);
    expect(keepsakeGaps("a", [["1"], ["2"]], ["bookend_left"], { bookend_left: { section: "elsewhere", before: "2" } })).toEqual([["bookend_left"], [], []]);
    expect(keepsakeGaps("a", [], ["bookend_left", "bookends"])).toEqual([["bookend_left", "bookends"]]);
    // Let go at the end, the left one stays there.
    const look = { keepsakes: ["bookends", "bookend_left"] as Keepsake[], spots: {} };
    const end = placeKeepsake(look, "bookend_left", "a", [{ keepsake: "bookend_left" }, { id: "1" }, { keepsake: "bookends" }], 3)!;
    expect(end).toEqual({ section: "a", order: 1 });
    expect(keepsakeGaps("a", [["1"]], ["bookends", "bookend_left"], { bookend_left: end })).toEqual([[], ["bookends", "bookend_left"]]);
  });

  it("stand on the shelf they were moved to, and moving one never moves another", () => {
    expect(keepsakeSpots(["a", "b", "c"], ["plant", "cat", "mug"], { cat: { section: "a" } })).toEqual([["plant", "cat"], [], ["mug"]]);
    // Two on one shelf, in the order they were set out unless they were put in another.
    expect(keepsakeSpots(["a", "b"], ["plant", "cat"], { plant: { section: "b" }, cat: { section: "b" } })).toEqual([[], ["plant", "cat"]]);
    expect(keepsakeSpots(["a", "b"], ["plant", "cat"], { plant: { section: "b", order: 2 }, cat: { section: "b" } })).toEqual([[], ["cat", "plant"]]);
    // A shelf that isn't shown (another arrangement, an empty section) is no spot, and its order means nothing.
    expect(keepsakeSpots(["a", "b"], ["plant", "cat"], { plant: { section: "finished-2019", order: 9 } })).toEqual([["plant"], ["cat"]]);
    // A spot for a keepsake that isn't set out does nothing.
    expect(keepsakeSpots(["a", "b"], ["plant"], { cat: { section: "a" } })).toEqual([["plant"], []]);
  });

  it("stand in front of the book they were put before, or after the last", () => {
    const tiles = [["1"], ["2", "3"], ["4"]];
    expect(keepsakeGaps("a", tiles, ["plant", "cat"])).toEqual([[], [], [], ["plant", "cat"]]);
    expect(keepsakeGaps("a", tiles, ["plant", "cat"], { plant: { section: "a", before: "1" } })).toEqual([["plant"], [], [], ["cat"]]);
    // A book inside a stack: in front of the stack.
    expect(keepsakeGaps("a", tiles, ["plant"], { plant: { section: "a", before: "3" } })).toEqual([[], ["plant"], [], []]);
    // The book has left the shelf, or the spot is on another one.
    expect(keepsakeGaps("a", tiles, ["plant"], { plant: { section: "a", before: "9" } })).toEqual([[], [], [], ["plant"]]);
    expect(keepsakeGaps("a", tiles, ["plant"], { plant: { section: "b", before: "1" } })).toEqual([[], [], [], ["plant"]]);
  });

  it("go where they are let go", () => {
    const look = { keepsakes: ["plant", "cat", "mug"] as Keepsake[], spots: {} };
    const books: ShelfTile[] = [{ id: "A1" }, { id: "b2" }];
    expect(placeKeepsake(look, "plant", "a", books, 0)).toEqual({ section: "a", before: "a1" });
    expect(placeKeepsake(look, "plant", "a", books, 1)).toEqual({ section: "a", before: "b2" });
    expect(placeKeepsake(look, "plant", "a", books, 2)).toEqual({ section: "a" });
    // Beside another keepsake: before the same book, in order (the cat is second of the three, 1).
    const withCat: ShelfTile[] = [{ id: "a1" }, { keepsake: "cat" }, { id: "b2" }];
    expect(placeKeepsake(look, "plant", "a", withCat, 1)).toEqual({ section: "a", before: "b2", order: 0 });
    expect(placeKeepsake(look, "plant", "a", withCat, 2)).toEqual({ section: "a", before: "b2", order: 2 });
    // Between two.
    const two: ShelfTile[] = [{ id: "a1" }, { keepsake: "cat" }, { keepsake: "mug" }];
    expect(placeKeepsake(look, "plant", "a", two, 2)).toEqual({ section: "a", order: 1.5 });
    // Where it already stands, on either side of itself: no move.
    expect(placeKeepsake(look, "cat", "a", withCat, 1)).toBeNull();
    expect(placeKeepsake(look, "cat", "a", withCat, 2)).toBeNull();
    expect(placeKeepsake(look, "cat", "a", withCat, 3)).toEqual({ section: "a" });
    expect(placeKeepsake(look, "cat", "a", withCat, 0)).toEqual({ section: "a", before: "a1" });
  });

  it("stand exactly there afterwards, wherever they are let go", () => {
    const keepsakes: Keepsake[] = ["plant", "cat", "mug", "globe"];
    const books = ["1", "2", "3"];
    const draw = (spots: KeepsakeSpots): ShelfTile[] => {
      const gaps = keepsakeGaps("a", books.map((b) => [b]), keepsakeSpots(["a"], keepsakes, spots)[0], spots);
      return gaps.flatMap((list, i) => [...list.map((keepsake) => ({ keepsake })), ...(books[i] ? [{ id: books[i] }] : [])]);
    };
    const name = (t: ShelfTile) => ("id" in t ? t.id : t.keepsake);
    let spots: KeepsakeSpots = {};
    for (let step = 0; step < 200; step++) {
      const keepsake = keepsakes[(step * 7) % 4];
      const before = draw(spots).map(name);
      const at = (step * 5) % (before.length + 1);
      const spot = placeKeepsake({ keepsakes, spots }, keepsake, "a", draw(spots), at);
      const expected = [...before.slice(0, at).filter((n) => n !== keepsake), keepsake, ...before.slice(at).filter((n) => n !== keepsake)];
      if (spot) spots = moveKeepsake(spots, keepsake, spot);
      expect(draw(spots).map(name), `step ${step}`).toEqual(expected);
    }
  });

  it("find the nearest tile, with no dead space", () => {
    // Two rows of three, 100 by 150, 20 apart; the second row has one tile.
    const boxes = [0, 120, 240].map((x) => ({ x, y: 0, width: 100, height: 150 })).concat([{ x: 0, y: 180, width: 100, height: 150 }]);
    expect(nearestTile(boxes, 130, 70)).toEqual({ index: 1, after: false });
    expect(nearestTile(boxes, 200, 70)).toEqual({ index: 1, after: true });
    expect(nearestTile(boxes, 236, 70)).toEqual({ index: 2, after: false }); // in the gap
    expect(nearestTile(boxes, 330, 290)).toEqual({ index: 3, after: true }); // the empty end of the row
    expect(nearestTile([], 0, 0)).toBeNull();
  });

  it("move to a spot, and back to finding their own", () => {
    expect(moveKeepsake({}, "plant", { section: "reading" })).toEqual({ plant: { section: "reading" } });
    expect(moveKeepsake({ plant: { section: "reading" }, cat: { section: "a" } }, "plant", null)).toEqual({ cat: { section: "a" } });
    expect(moveKeepsake({}, "plant", { section: "x".repeat(300) }).plant!.section).toHaveLength(200);
  });

  it("read only spots that make sense", () => {
    expect(
      cleanSpots({
        plant: { section: "reading", before: "ABC", order: 1.5 },
        cat: { section: "reading", before: 3, order: "x" },
        mug: { section: "" },
        globe: "reading",
        sword: { section: "reading" },
        tome: { section: "x".repeat(201) },
      }),
    ).toEqual({ plant: { section: "reading", before: "abc", order: 1.5 }, cat: { section: "reading" } });
    expect(cleanSpots(["plant"])).toEqual({});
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
    expect(shelfLookToStore({ shelf: "oak", back: "wood", keepsakes: ["plant", "cat"] }, ["on_a_roll", "regular"])).toEqual({
      bookcase_shelf: "oak",
      bookcase_back: "wood",
      bookcase_keepsakes: ["plant", "cat"],
    });
    expect(shelfLookToStore({ shelf: "none", back: "blur", keepsakes: [] }, [])).toEqual({ bookcase_shelf: "none", bookcase_back: "blur", bookcase_keepsakes: [] });
    expect(shelfLookToStore({ shelf: "oak", back: "blur", keepsakes: ["plant"] }, [])).toEqual({ error: "Plant comes with the On a roll stamp. Earn it first." });
    expect(shelfLookToStore({ shelf: "marble", back: "blur", keepsakes: [] }, [])).toEqual({ error: "Choose a shelf style." });
    expect(shelfLookToStore({ shelf: "oak", back: "brick", keepsakes: [] }, [])).toEqual({ error: "Choose a shelf back." });
    expect(shelfLookToStore({ shelf: "oak", back: "blur", edge: "thin", keepsakes: [] }, [])).toEqual({ bookcase_shelf: "oak", bookcase_back: "blur", bookcase_edge: "thin", bookcase_keepsakes: [] });
    expect(shelfLookToStore({ shelf: "oak", edge: "round", keepsakes: [] }, [])).toEqual({ error: "Choose a shelf edge." });
    // Before the back's or the edge's migration is live the editor sends none, and the column is left alone.
    expect(shelfLookToStore({ shelf: "oak", keepsakes: [] }, [])).toEqual({ bookcase_shelf: "oak", bookcase_keepsakes: [] });
    expect(shelfLookToStore({ shelf: "oak", back: "blur", keepsakes: ["sword"] }, [])).toEqual({ error: "That keepsake isn't one we know." });
    expect(shelfLookToStore({ shelf: "oak", back: "blur", keepsakes: [...KEEPSAKES] }, [])).toEqual({ error: "You can set out 7 keepsakes." });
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
    const pairSql = read("supabase/migrations/20270321000900_bookend_pair.sql");
    const pairs = [...pairSql.matchAll(/when '([a-z_]+)' then '([a-z_]+)'/g)].map((m) => [m[1], m[2]]);
    expect(pairs).toEqual(KEEPSAKES.map((k) => [k, KEEPSAKE_INFO[k].stamp]));
    const styles = [...sql.slice(sql.indexOf("bookcase_shelf in (")).split(")")[0].matchAll(/'([a-z]+)'/g)].map((m) => m[1]);
    expect(styles).toEqual([...SHELF_STYLES]);
    expect(pairSql).toContain(`cardinality(p) <= ${MAX_KEEPSAKES}`);
    expect(read("supabase/migrations/20270309000100_keepsake_spots.sql")).toContain(`length(p ->> 'section') not between 1 and ${MAX_SPOT_LENGTH}`);
    expect(read("supabase/migrations/20270309000100_keepsake_spots.sql")).toContain(`length(p ->> 'before') not between 1 and ${MAX_BEFORE_LENGTH}`);
    expect(read("supabase/migrations/20270309000100_keepsake_spots.sql")).toContain(`abs((p ->> 'order')::numeric) > ${MAX_SPOT_ORDER}`);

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
    expect(swift).toContain(`static let maxBeforeLength = ${MAX_BEFORE_LENGTH}`);
    expect(swift).toContain(`static let maxSpotOrder: Double = ${MAX_SPOT_ORDER}`);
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

    // The shelf back: the database's list, the iPhone app's, and each shelf's wooden back.
    const backSql = read("supabase/migrations/20270321000700_shelf_back.sql");
    expect([...backSql.slice(backSql.indexOf("bookcase_back in (")).split(")")[0].matchAll(/'([a-z]+)'/g)].map((m) => m[1])).toEqual([...SHELF_BACKS]);
    expect(backSql).toContain(`bookcase_back text not null default '${DEFAULT_SHELF_LOOK.back}'`);
    expect(backSql).toContain(`coalesce(s.bookcase_back, '${DEFAULT_SHELF_LOOK.back}')`);
    expect(swift).toContain(`case plain = "none"\n        case ${SHELF_BACKS.filter((x) => x !== "none").join(", ")}\n`);
    expect(swift).toContain(`var back: Back = .${DEFAULT_SHELF_LOOK.back}`);
    for (const back of SHELF_BACKS) expect(swift, back).toContain(`case .${back === "none" ? "plain" : back}: "${SHELF_BACK_LABELS[back]}"`);
    for (const style of SHELF_STYLES) {
      if (style === "none") continue;
      const w = SHELF_BACK_WOOD[style];
      expect(swift, style).toContain(`case .${style}: (Tint("${w.from}"), Tint("${w.to}"))`);
    }

    // The shelf edge: the database's list and the iPhone app's.
    const edgeSql = read("supabase/migrations/20270330000100_shelf_edge.sql");
    const edgesSql = read("supabase/migrations/20270401000100_shelf_edge_names.sql");
    expect([...edgesSql.slice(edgesSql.indexOf("bookcase_edge in (")).split(")")[0].matchAll(/'([a-z]+)'/g)].map((m) => m[1])).toEqual([...SHELF_EDGES]);
    expect(edgeSql).toContain(`bookcase_edge text not null default '${DEFAULT_SHELF_LOOK.edge}'`);
    expect(edgeSql).toContain(`coalesce(s.bookcase_edge, '${DEFAULT_SHELF_LOOK.edge}')`);
    expect(swift).toContain(`enum Edge: String, CaseIterable, Identifiable {\n        case ${SHELF_EDGES.join(", ")}\n`);
    expect(swift).toContain(`var edge: Edge = .${DEFAULT_SHELF_LOOK.edge}`);
    for (const edge of SHELF_EDGES) expect(swift, edge).toContain(`case .${edge}: "${SHELF_EDGE_LABELS[edge]}"`);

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

    // The Blur back is a soft shade around each thing, the same size on both.
    const css = read("src/app/globals.css");
    const views = read("ios/Aurora/Design/ShelfLookViews.swift");
    for (const part of ["spread", "blur"]) {
      const px = css.match(new RegExp(`--shade-${part}: (\\d+)px;`))?.[1];
      expect(px, part).toBeDefined();
      expect(views, part).toContain(`static let ${part}: CGFloat = ${px}\n`);
    }
  });
});

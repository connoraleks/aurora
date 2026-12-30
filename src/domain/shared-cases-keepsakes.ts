import { KEEPSAKE_ART } from "./keepsake-art";
import { ask, type SharedCases } from "./shared-cases-ask";
import { keepsakeShelfLabel } from "./shelf-label";
import {
  cleanKeepsakes,
  cleanSpots,
  earnedKeepsakes,
  KEEPSAKE_INFO,
  keepsakeGaps,
  keepsakeGoal,
  keepsakeHeight,
  KEEPSAKES,
  keepsakeSpots,
  keepsakeStampName,
  keepsakeStand,
  moveKeepsake,
  nearestTile,
  placeKeepsake,
  toggleKeepsake,
  type Keepsake,
  type KeepsakeSpots,
  type ShelfTile,
} from "./shelf-look";

// The keepsakes among your books (shared-cases.ts says what these are for).

const ALL = [...KEEPSAKES];
const SEVEN: Keepsake[] = ["tome", "cat", "plant", "mug", "candle", "globe", "inkwell"];
const PAIR: Keepsake[] = ["plant", "bookends", "mug", "bookend_left"];
const at = (section: string, before?: string, order?: number) => ({ section, ...(before !== undefined && { before }), ...(order !== undefined && { order }) });

const standing: { sections: string[]; out: Keepsake[]; spots: KeepsakeSpots }[] = [
  { sections: [], out: SEVEN, spots: {} },
  { sections: ["reading", "finished-2026", "want"], out: [], spots: {} },
  { sections: ["reading", "finished-2026", "want"], out: SEVEN, spots: {} },
  { sections: ["reading"], out: SEVEN, spots: {} },
  { sections: ["reading", "finished-2026", "want"], out: PAIR, spots: {} },
  { sections: ["reading", "finished-2026", "want"], out: ["bookend_left"], spots: {} },
  { sections: ["reading", "finished-2026", "want"], out: PAIR, spots: { bookend_left: at("want"), mug: at("reading", "a") } },
  { sections: ["reading", "finished-2026", "want"], out: SEVEN, spots: { tome: at("want", undefined, 4), cat: at("want", undefined, 1.5), plant: at("series-gone", "a", -3) } },
  { sections: ["reading", "want"], out: ["plant", "cat", "mug"], spots: { plant: at("want", undefined, 1), cat: at("want", undefined, 1), mug: at("want", undefined, 1) } },
];

const gaps: { section: string; tiles: string[][]; standing: Keepsake[]; spots: KeepsakeSpots }[] = [
  { section: "want", tiles: [["a"], ["b", "c"], ["d"]], standing: ["plant", "cat"], spots: {} },
  { section: "want", tiles: [["a"], ["b", "c"], ["d"]], standing: ["plant", "cat", "mug"], spots: { plant: at("want", "c"), cat: at("want", "gone"), mug: at("reading", "a") } },
  { section: "want", tiles: [["a"], ["b"]], standing: ["bookend_left", "bookends"], spots: {} },
  { section: "want", tiles: [["a"], ["b"]], standing: ["bookend_left", "bookends"], spots: { bookend_left: at("want"), bookends: at("want", "a") } },
  { section: "want", tiles: [["a"], ["b"]], standing: ["bookend_left"], spots: { bookend_left: at("reading", "b") } },
  { section: "want", tiles: [], standing: ["bookend_left", "bookends"], spots: {} },
];

const row: ShelfTile[] = [{ id: "A" }, { keepsake: "plant" }, { keepsake: "cat" }, { id: "b" }, { keepsake: "mug" }];
interface Place {
  out: Keepsake[];
  spots: KeepsakeSpots;
  keepsake: Keepsake;
  section: string;
  tiles: ShelfTile[];
  at: number;
}
const place = (keepsake: Keepsake, i: number, more: Partial<Place> = {}): Place => ({ out: ["plant", "cat", "mug", "tome"], spots: {}, keepsake, section: "want", tiles: row, at: i, ...more });
const places: Place[] = [
  ...[0, 1, 2, 3, 4, 5].map((i) => place("tome", i)),
  ...[0, 1, 2, 3, 4, 5].map((i) => place("cat", i)),
  place("plant", 0, { tiles: [] }),
  place("plant", 1, { tiles: [{ id: "ABC-1" }] }),
  place("tome", 2, { spots: { plant: at("want", "b", -2.5), cat: at("want", "b", 7) } }),
  place("tome", 1, { spots: { plant: at("want", "b", -1000) } }),
  place("tome", 5, { spots: { mug: at("want", undefined, 1000) } }),
  place("tome", 2, { spots: { plant: at("reading", "b", 9), cat: at("want", "b", 3) } }),
  place("tome", 1, { out: ["plant", "bookends", "bookend_left"], tiles: [{ keepsake: "bookend_left" }, { id: "a" }, { keepsake: "bookends" }] }),
  place("tome", 3, { out: ["plant", "bookends", "bookend_left"], tiles: [{ keepsake: "bookend_left" }, { id: "a" }, { keepsake: "bookends" }] }),
  place("cat", 0, { section: `author-${"x".repeat(220)}`, tiles: [{ id: "a" }] }),
];

const box = (x: number, y: number, width = 100, height = 150) => ({ x, y, width, height });
const boxes = [box(0, 0), box(114, 0), box(228, 0), box(0, 200), box(114, 250, 40, 100)];

export const KEEPSAKE_CASES: Record<string, SharedCases> = {
  keepsakes: ask("src/domain/shelf-look.ts", ALL, (keepsake) => ({
    name: KEEPSAKE_INFO[keepsake].name,
    stamp: KEEPSAKE_INFO[keepsake].stamp,
    stampName: keepsakeStampName(keepsake),
    goal: keepsakeGoal(keepsake),
    tall: keepsakeHeight(keepsake),
    label: [keepsakeShelfLabel(keepsake)].map(({ number, title, second, end }) => [number, title, second.kind === "text" ? second.text : null, end])[0],
  })),
  "keepsake-art": ask("src/domain/keepsake-art.ts", ALL, (keepsake) =>
    KEEPSAKE_ART[keepsake].map(({ d, fill, stroke, width, opacity }) => ({ d, fill: fill ?? null, stroke: stroke ?? null, width: width ?? null, opacity: opacity ?? null })),
  ),
  "keepsakes-clean": ask("src/domain/shelf-look.ts", [[], ["plant", "unicorn", "plant", "cat"], ALL, [null, 3, "mug"]], (list) => cleanKeepsakes(list)),
  "keepsake-spots-clean": ask(
    "src/domain/shelf-look.ts",
    [
      null,
      ["plant"],
      {
        plant: { section: "want", before: "ABC", order: -2.5 },
        cat: { section: "x".repeat(200), before: "", order: 1001 },
        mug: { section: "x".repeat(201) },
        globe: { section: "" },
        candle: { before: "a" },
        tome: { section: "want", before: "x".repeat(65), order: "1" },
        inkwell: { section: "want", before: 4, order: -1000, more: true },
        unicorn: { section: "want" },
        trophy: null,
        hourglass: "want",
      },
    ],
    (raw) => cleanSpots(raw),
  ),
  "keepsakes-earned": ask("src/domain/shelf-look.ts", [[], ["on_a_roll", "beginnings", "night_owl", "regular", "on_a_roll"]], (stamps) => earnedKeepsakes(stamps)),
  "keepsake-toggles": ask(
    "src/domain/shelf-look.ts",
    [
      { out: [], keepsake: "plant", earned: ["plant"] },
      { out: ["cat", "plant", "mug"], keepsake: "plant", earned: ["plant"] },
      { out: ["cat"], keepsake: "plant", earned: ["cat"] },
      { out: ["cat"], keepsake: "bookends", earned: ["cat"] },
      { out: SEVEN, keepsake: "trophy", earned: ALL },
      { out: SEVEN, keepsake: "candle", earned: ALL },
    ] as { out: Keepsake[]; keepsake: Keepsake; earned: Keepsake[] }[],
    ({ out, keepsake, earned }) => {
      const now = toggleKeepsake(out, keepsake, !out.includes(keepsake), earned);
      return "error" in now ? { out: null, error: now.error } : { out: now.keepsakes, error: null };
    },
  ),
  "keepsakes-standing": ask("src/domain/shelf-look.ts", standing, ({ sections, out, spots }) => keepsakeSpots(sections, out, spots)),
  "keepsake-gaps": ask("src/domain/shelf-look.ts", gaps, ({ section, tiles, standing: here, spots }) => keepsakeGaps(section, tiles, here, spots)),
  "keepsake-places": ask("src/domain/shelf-look.ts", places, ({ out, spots, keepsake, section, tiles, at: i }) => placeKeepsake({ keepsakes: out, spots }, keepsake, section, tiles, i)),
  "keepsake-moves": ask(
    "src/domain/shelf-look.ts",
    [
      { spots: {}, keepsake: "plant", spot: at("want", "a", 1) },
      { spots: { plant: at("want"), cat: at("reading", "b") }, keepsake: "plant", spot: null },
      { spots: { plant: at("want"), cat: at("reading", "b") }, keepsake: "cat", spot: at("x".repeat(230)) },
    ] as { spots: KeepsakeSpots; keepsake: Keepsake; spot: ReturnType<typeof at> | null }[],
    ({ spots, keepsake, spot }) => moveKeepsake(spots, keepsake, spot),
  ),
  "keepsake-nearest": ask(
    "src/domain/shelf-look.ts",
    [
      { tiles: [], x: 4, y: 4 },
      ...([[10, 10], [60, 10], [50, 10], [107, 80], [500, 80], [-20, 170], [60, 176], [130, 210], [140, 300], [900, 900], [110, 175]] as const).map(([x, y]) => ({ tiles: boxes, x, y })),
    ],
    ({ tiles, x, y }) => nearestTile(tiles, x, y),
  ),
  "keepsake-stands": ask("src/domain/shelf-look.ts", [[], ["tome"], ["cat"], ["mug"], ["plant"], ["tome", "globe", "mug"], ["bookend_left", "bookends"], ["trophy", "candle", "hourglass", "inkwell"]] as Keepsake[][], (all) => keepsakeStand(all)),
};

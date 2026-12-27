/**
 * Shelf look and keepsakes: the boards your bookcase stands on (oak, walnut, white or glass;
 * none keeps the plain look), what's behind them (the shelf back), their front edge and up to seven small keepsakes
 * set out among your books. Each keepsake comes with a stamp, and can only be set out once that
 * stamp is earned.
 *
 * Stored in user_settings.bookcase_shelf, bookcase_back, bookcase_edge, bookcase_keepsakes and bookcase_keepsake_spots (where
 * each keepsake was moved to); other people get them from profile_bookcase(), which
 * leaves out any keepsake whose stamp isn't held. The lists here match the migrations
 * (20270216000100_shelf_look.sql, 20270309000100_keepsake_spots.sql, 20270321000700_shelf_back.sql,
 * 20270321000900_bookend_pair.sql, 20270330000100_shelf_edge.sql, 20270401000100_shelf_edge_names.sql) and
 * ios/Aurora/Domain/ShelfLook.swift; tests on both sides compare them. Pure TypeScript.
 */

import { ACHIEVEMENTS } from "./achievements";
import { KEEPSAKE_ART, KEEPSAKE_BOX } from "./keepsake-art";

export const SHELF_STYLES = ["none", "oak", "walnut", "white", "glass"] as const;
export type ShelfStyle = (typeof SHELF_STYLES)[number];

export const SHELF_LABELS: Record<ShelfStyle, string> = { none: "None", oak: "Oak", walnut: "Walnut", white: "White", glass: "Glass" };

/** A board seen slightly from above: the lit top edge, the front face (top to bottom) and the dark underside. */
export interface ShelfMaterial {
  top: string;
  faceFrom: string;
  faceTo: string;
  edge: string;
}

/** The same boards on Night and Paper: a shelf is an object, like a bookplate. */
export const SHELF_MATERIALS: Record<Exclude<ShelfStyle, "none">, ShelfMaterial> = {
  oak: { top: "#d9b077", faceFrom: "#c79a5b", faceTo: "#a97c43", edge: "#8a6232" },
  walnut: { top: "#8a5d3c", faceFrom: "#6f4729", faceTo: "#52331c", edge: "#3b2412" },
  white: { top: "#ffffff", faceFrom: "#f2efe8", faceTo: "#d8d3c6", edge: "#b9b3a4" },
  glass: { top: "rgba(255, 255, 255, 0.55)", faceFrom: "rgba(190, 215, 230, 0.30)", faceTo: "rgba(150, 180, 200, 0.16)", edge: "rgba(255, 255, 255, 0.18)" },
};

/**
 * The labels on a shelf's edge (src/domain/shelf-label.ts), set into its board: the fill, the
 * name, the quieter words, and the stars. A light board has a pale label with dark words. The
 * glass shelf's label lets some of the book mirrored in the board through (.shelf-reflection), and
 * its words read even over a white cover.
 */
export const SHELF_LABEL_COLORS: Record<Exclude<ShelfStyle, "none">, { fill: string; ink: string; quiet: string; star: string }> = {
  oak: { fill: "#5e3f1b", ink: "#fbf1de", quiet: "#e0cba6", star: "#f0c67a" },
  walnut: { fill: "#3c2513", ink: "#f4e9d4", quiet: "#cdb99b", star: "#e8b765" },
  white: { fill: "#d9d3c5", ink: "#2b2620", quiet: "#564d41", star: "#8a5510" },
  glass: { fill: "rgba(31, 42, 49, 0.82)", ink: "#eef4f7", quiet: "#c6d3da", star: "#f0c67a" },
};

/**
 * The shelf back: what's behind the books and keepsakes of each row, so pale ones stand out from
 * the page. Blur is a soft shade around each of them, in a deep shade of the page's color
 * (shelfBackColor in app-theme.ts), never a panel; Color is a panel in your cards' color, or the page's while cards are see-through
 * (shelfColorBack); Wood is a panel in the shelf's own wood. It comes with a
 * shelf style: with none there is no back.
 */
export const SHELF_BACKS = ["none", "blur", "wood", "color"] as const;
export type ShelfBack = (typeof SHELF_BACKS)[number];

export const SHELF_BACK_LABELS: Record<ShelfBack, string> = { none: "None", blur: "Blur", wood: "Wood", color: "Color" };

/**
 * The wooden back of each shelf, top to bottom: darker than its board, so the board and what
 * stands on it come forward. White shelves get a gray-brown wood, as pale keepsakes fade into
 * a white one; glass shelves hang on walnut.
 */
export const SHELF_BACK_WOOD: Record<Exclude<ShelfStyle, "none">, { from: string; to: string }> = {
  oak: { from: "#5a3c1b", to: "#6a4923" },
  walnut: { from: "#2b190d", to: "#3a2414" },
  white: { from: "#544d44", to: "#5f574d" },
  glass: { from: "#2b190d", to: "#3a2414" },
};

/**
 * The shelf edge, in a bookcase of covers. Labels: a board tall enough for a label under each
 * book, with the next row right under it. The other two are thin: a slim board with room between
 * the rows, and the same kind of thing on the page under every book, never a name beside a rating.
 * Thin: its stars, or how far you are while you read it. Names: its name. It comes with a shelf
 * style, like the back. Rows of spines always have a thin edge.
 */
export const SHELF_EDGES = ["labels", "thin", "names"] as const;
export type ShelfEdge = (typeof SHELF_EDGES)[number];

export const SHELF_EDGE_LABELS: Record<ShelfEdge, string> = { labels: "Labels", thin: "Thin with ratings", names: "Thin with names" };

/** How thick a board is drawn, in px or pt, and the lit line along its top. */
export const SHELF_BOARD = { height: 11, top: 2, edge: 1 } as const;

export const KEEPSAKES = ["bookend_left", "bookends", "plant", "candle", "mug", "hourglass", "globe", "inkwell", "trophy", "cat", "tome"] as const;
export type Keepsake = (typeof KEEPSAKES)[number];

/**
 * What each keepsake is called, the stamp it comes with, and that stamp's first goal. The bookends
 * were one keepsake until they were split: `bookends` is the right one now, so apps that don't
 * know the left one still show what they always did.
 */
export const KEEPSAKE_INFO: Record<Keepsake, { name: string; stamp: string; first: number }> = {
  bookend_left: { name: "Left bookend", stamp: "beginnings", first: 1 },
  bookends: { name: "Right bookend", stamp: "bookworm", first: 1 },
  plant: { name: "Plant", stamp: "on_a_roll", first: 7 },
  candle: { name: "Candle", stamp: "page_turner", first: 1000 },
  mug: { name: "Mug", stamp: "ready_for_book_club", first: 1 },
  hourglass: { name: "Hourglass", stamp: "time_traveller", first: 1 },
  globe: { name: "Globe", stamp: "explorer", first: 5 },
  inkwell: { name: "Inkwell", stamp: "critic", first: 1 },
  trophy: { name: "Trophy", stamp: "goal_getter", first: 1 },
  cat: { name: "Cat", stamp: "regular", first: 4 },
  tome: { name: "Tome", stamp: "doorstopper", first: 1 },
};

export const MAX_KEEPSAKES = 7;

/** Where a keepsake was moved to. */
export interface KeepsakeSpot {
  /** The shelf: a bookcase section key ("reading", "finished-2025", "series-…"). */
  section: string;
  /**
   * What it stands in front of: a book on that shelf (its shelf entry's id, or the book's id
   * for an empty series slot). Without one, or once that book has left the shelf, it stands
   * after the last book.
   */
  before?: string;
  /** Its place among the keepsakes standing in the same gap, low to high. */
  order?: number;
}
export type KeepsakeSpots = Partial<Record<Keepsake, KeepsakeSpot>>;

export interface ShelfLook {
  shelf: ShelfStyle;
  back: ShelfBack;
  edge: ShelfEdge;
  /** The keepsakes set out, in order. */
  keepsakes: Keepsake[];
  /** Where keepsakes were moved to; one without a spot finds its own (see keepsakeSpots). */
  spots: KeepsakeSpots;
}

export const DEFAULT_SHELF_LOOK: ShelfLook = { shelf: "none", back: "blur", edge: "labels", keepsakes: [], spots: {} };

/** The longest section key a spot can name (series and author keys come from names). */
export const MAX_SPOT_LENGTH = 200;
/** The longest id of a book a keepsake can stand in front of. */
export const MAX_BEFORE_LENGTH = 64;
/** A spot's order stays within this, either way. */
export const MAX_SPOT_ORDER = 1000;

const isKeepsake = (v: unknown): v is Keepsake => KEEPSAKES.includes(v as Keepsake);

/** Keepsakes as they are stored: known ones, none twice, at most seven. */
export function cleanKeepsakes(list: readonly unknown[]): Keepsake[] {
  return [...new Set(list.filter(isKeepsake))].slice(0, MAX_KEEPSAKES);
}

/** One spot as it is stored, or null when it isn't one. An unreadable book or order is left out. */
export function cleanSpot(raw: unknown): KeepsakeSpot | null {
  if (!raw || typeof raw !== "object") return null;
  const { section, before, order } = raw as Record<string, unknown>;
  if (typeof section !== "string" || section.length === 0 || section.length > MAX_SPOT_LENGTH) return null;
  const spot: KeepsakeSpot = { section };
  if (typeof before === "string" && before.length > 0 && before.length <= MAX_BEFORE_LENGTH) spot.before = before.toLowerCase();
  if (typeof order === "number" && Math.abs(order) <= MAX_SPOT_ORDER) spot.order = order;
  return spot;
}

/** Spots as they are stored: known keepsakes, each with a readable spot. */
export function cleanSpots(raw: unknown): KeepsakeSpots {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {};
  const spots: KeepsakeSpots = {};
  for (const [k, v] of Object.entries(raw)) {
    const spot = isKeepsake(k) ? cleanSpot(v) : null;
    if (spot) spots[k as Keepsake] = spot;
  }
  return spots;
}

/**
 * The profile_bookcase() row (shelf, back, edge, keepsakes, keepsake_spots) or the user_settings columns
 * (bookcase_shelf, bookcase_back, bookcase_edge, bookcase_keepsakes, bookcase_keepsake_spots) as a ShelfLook;
 * anything unreadable is the plain look.
 */
export function parseShelfLook(row: Record<string, unknown> | null | undefined): ShelfLook {
  if (!row) return DEFAULT_SHELF_LOOK;
  const shelf = row.shelf ?? row.bookcase_shelf;
  const back = row.back ?? row.bookcase_back;
  const edge = row.edge ?? row.bookcase_edge;
  const keepsakes = row.keepsakes ?? row.bookcase_keepsakes;
  return {
    shelf: SHELF_STYLES.includes(shelf as ShelfStyle) ? (shelf as ShelfStyle) : "none",
    back: SHELF_BACKS.includes(back as ShelfBack) ? (back as ShelfBack) : DEFAULT_SHELF_LOOK.back,
    edge: SHELF_EDGES.includes(edge as ShelfEdge) ? (edge as ShelfEdge) : DEFAULT_SHELF_LOOK.edge,
    keepsakes: cleanKeepsakes(Array.isArray(keepsakes) ? keepsakes : []),
    spots: cleanSpots(row.keepsake_spots ?? row.bookcase_keepsake_spots),
  };
}

/** The keepsakes that come with the stamps a reader holds, in the list's order. */
export function earnedKeepsakes(stamps: Iterable<string>): Keepsake[] {
  const held = new Set(stamps);
  return KEEPSAKES.filter((k) => held.has(KEEPSAKE_INFO[k].stamp));
}

/** The keepsake a stamp comes with (by the stamp's key), if any. */
export function keepsakeFor(stamp: string): Keepsake | null {
  return KEEPSAKES.find((k) => KEEPSAKE_INFO[k].stamp === stamp) ?? null;
}

/** What earning a keepsake takes, e.g. "Read 7 days in a row". */
export function keepsakeGoal(keepsake: Keepsake): string {
  const { stamp, first } = KEEPSAKE_INFO[keepsake];
  return ACHIEVEMENTS[stamp]?.goal(first) ?? "";
}

/** The stamp a keepsake comes with, by name: "On a roll". */
export function keepsakeStampName(keepsake: Keepsake): string {
  return ACHIEVEMENTS[KEEPSAKE_INFO[keepsake].stamp]?.name ?? "";
}

/** Set a keepsake out, or put it away. Only earned ones can be set out, seven at most. */
export function toggleKeepsake(
  keepsakes: readonly Keepsake[],
  keepsake: Keepsake,
  on: boolean,
  earned: readonly Keepsake[],
): { keepsakes: Keepsake[] } | { error: string } {
  const rest = keepsakes.filter((k) => k !== keepsake);
  if (!on) return { keepsakes: rest };
  if (!earned.includes(keepsake)) return { error: `${KEEPSAKE_INFO[keepsake].name} comes with the ${keepsakeStampName(keepsake)} stamp: ${keepsakeGoal(keepsake).toLowerCase()}.` };
  if (rest.length >= MAX_KEEPSAKES) return { error: `You can set out ${MAX_KEEPSAKES} keepsakes. Put one away first.` };
  return { keepsakes: [...rest, keepsake] };
}

/**
 * A keepsake's place in the order they were set out in. The two bookends share the earlier of
 * their places, so a pair nobody has moved is dealt to one section (keepsakeGaps stands it
 * around the books there).
 */
function turn(k: Keepsake, keepsakes: readonly Keepsake[]): number {
  if (k !== "bookend_left" && k !== "bookends") return keepsakes.indexOf(k);
  const pair = [keepsakes.indexOf("bookend_left"), keepsakes.indexOf("bookends")].filter((i) => i >= 0);
  return pair.length === 0 ? -1 : Math.min(...pair);
}

/** A keepsake's place among the others in a gap: its own order there, or the order it was set out in. */
function rank(k: Keepsake, section: string, keepsakes: readonly Keepsake[], spots: KeepsakeSpots): number {
  const spot = spots[k];
  return (spot?.section === section ? spot.order : undefined) ?? turn(k, keepsakes) - (k === "bookend_left" ? 0.25 : 0);
}

/**
 * Which section each keepsake stands in, given the keys of the sections that have books (in
 * order). A keepsake moved to one of them stands there. The rest are dealt out by the order
 * they were set out in, the first in the first section and so on, coming back around, so
 * moving one keepsake never moves another; two bookends that weren't moved share a section
 * (see turn). A spot whose section isn't shown (another arrangement, an empty section) counts
 * as no spot. Returns one list per section, in the order they stand.
 */
export function keepsakeSpots(sections: readonly string[], keepsakes: readonly Keepsake[], chosen: KeepsakeSpots = {}): Keepsake[][] {
  const spots: Keepsake[][] = sections.map(() => []);
  if (spots.length === 0) return spots;
  keepsakes.forEach((k) => {
    const i = chosen[k] ? sections.indexOf(chosen[k]!.section) : -1;
    spots[i >= 0 ? i : turn(k, keepsakes) % spots.length].push(k);
  });
  return spots.map((list, i) => list.sort((a, b) => rank(a, sections[i], keepsakes, chosen) - rank(b, sections[i], keepsakes, chosen)));
}

/**
 * Where a section's keepsakes stand among its tiles. `tiles` holds each tile's ids (a book's
 * one, every book's of a stack). Returns the keepsakes in front of each tile, and after the
 * last one those that stand at the end: the ones with no book to stand before. A left bookend
 * nobody moved stands in front of the first book, so a pair has the section's books between it.
 */
export function keepsakeGaps(section: string, tiles: readonly (readonly string[])[], standing: readonly Keepsake[], spots: KeepsakeSpots = {}): Keepsake[][] {
  const gaps: Keepsake[][] = Array.from({ length: tiles.length + 1 }, () => []);
  for (const k of standing) {
    const spot = spots[k];
    const here = spot?.section === section;
    const i = here && spot.before ? tiles.findIndex((ids) => ids.includes(spot.before!)) : -1;
    const end = k === "bookend_left" && !here ? 0 : tiles.length;
    gaps[i >= 0 ? i : end].push(k);
  }
  return gaps;
}

/** One tile of a section as it is drawn: a book, stack or empty series slot (by its first id), or a keepsake. */
export type ShelfTile = { id: string } | { keepsake: Keepsake };

/**
 * The spot of a keepsake let go in a section, in front of the tile at `at` (tiles.length: after
 * the last one). `tiles` is the section as it is drawn, the keepsake itself included when it
 * stands there. Null when that is where it already stands.
 */
export function placeKeepsake(
  { keepsakes, spots }: { keepsakes: readonly Keepsake[]; spots: KeepsakeSpots },
  keepsake: Keepsake,
  section: string,
  tiles: readonly ShelfTile[],
  at: number,
): KeepsakeSpot | null {
  const own = tiles.findIndex((t) => "keepsake" in t && t.keepsake === keepsake);
  if (own >= 0 && (at === own || at === own + 1)) return null;
  const rest = tiles.filter((_, i) => i !== own);
  const i = own >= 0 && at > own ? at - 1 : at;
  const neighbor = (t: ShelfTile | undefined) => (t && "keepsake" in t ? rank(t.keepsake, section, keepsakes, spots) : null);
  const left = neighbor(rest[i - 1]);
  const right = neighbor(rest[i]);
  const book = rest.slice(i).find((t): t is { id: string } => "id" in t);
  const spot: KeepsakeSpot = { section: section.slice(0, MAX_SPOT_LENGTH) };
  if (book) spot.before = book.id.toLowerCase();
  if (left != null && right != null) spot.order = (left + right) / 2;
  else if (left != null) spot.order = left + 1;
  else if (right != null) spot.order = right - 1;
  if (spot.order != null) spot.order = Math.min(MAX_SPOT_ORDER, Math.max(-MAX_SPOT_ORDER, spot.order));
  return spot;
}

/** A tile's box, in whatever space the pointer is measured in. */
export interface TileBox {
  x: number;
  y: number;
  width: number;
  height: number;
}

/**
 * Where something let go at (x, y) goes: beside the nearest tile of the nearest row, before it
 * on its left half and after it on its right. Between tiles and in the empty end of a row the
 * nearest one still counts, so there is no dead space. Null with no tiles.
 */
export function nearestTile(tiles: readonly TileBox[], x: number, y: number): { index: number; after: boolean } | null {
  let best: { index: number; after: boolean } | null = null;
  let near = { dx: Infinity, dy: Infinity };
  tiles.forEach((t, index) => {
    const dx = Math.max(t.x - x, 0, x - (t.x + t.width));
    const dy = Math.max(t.y - y, 0, y - (t.y + t.height));
    if (dy > near.dy || (dy === near.dy && dx >= near.dx)) return;
    near = { dx, dy };
    best = { index, after: x >= t.x + t.width / 2 };
  });
  return best;
}

/** Move a keepsake to a spot, or back to finding its own (null). */
export function moveKeepsake(spots: KeepsakeSpots, keepsake: Keepsake, spot: KeepsakeSpot | null): KeepsakeSpots {
  const next = { ...spots };
  if (spot) next[keepsake] = { ...spot, section: spot.section.slice(0, MAX_SPOT_LENGTH) };
  else delete next[keepsake];
  return next;
}

/** How wide a keepsake stands in a cover's space: a little narrower than a cover. */
export const KEEPSAKE_WIDTH = 0.82;

/**
 * How tall a keepsake's drawing is, in widths of the drawing: from the highest point of its
 * paths (control points and half a stroke included) down to the board. A tome is 0.5, a
 * plant about 1.17.
 */
export function keepsakeHeight(keepsake: Keepsake): number {
  let top: number = KEEPSAKE_BOX.height;
  for (const layer of KEEPSAKE_ART[keepsake]) {
    const reach = layer.stroke ? (layer.width ?? 0) / 2 : 0;
    const numbers = [...layer.d.matchAll(/-?\d+(?:\.\d+)?/g)].map((m) => Number(m[0]));
    numbers.forEach((n, i) => {
      if (i % 2 === 1) top = Math.min(top, n - reach);
    });
  }
  return (KEEPSAKE_BOX.height - top) / KEEPSAKE_BOX.width;
}

/**
 * How tall a row that holds only keepsakes is, in tile widths: as tall as the tallest of
 * them with a little room above, never less than half a tile nor more than a cover (1.5).
 * A row with covers in it keeps a cover's height.
 */
export function keepsakeStand(keepsakes: readonly Keepsake[]): number {
  const tallest = Math.max(0, ...keepsakes.map(keepsakeHeight));
  return Math.round(Math.min(1.5, Math.max(0.5, tallest * KEEPSAKE_WIDTH + 0.06)) * 100) / 100;
}

/** The editor's choice as the user_settings columns, or an error message. Without a back or an edge (its migration isn't live yet) that column is left as it is. */
export function shelfLookToStore(
  input: { shelf: unknown; back?: unknown; edge?: unknown; keepsakes: readonly unknown[] },
  stamps: Iterable<string>,
): { bookcase_shelf: ShelfStyle; bookcase_back?: ShelfBack; bookcase_edge?: ShelfEdge; bookcase_keepsakes: Keepsake[] } | { error: string } {
  if (!SHELF_STYLES.includes(input.shelf as ShelfStyle)) return { error: "Choose a shelf style." };
  if (input.back !== undefined && !SHELF_BACKS.includes(input.back as ShelfBack)) return { error: "Choose a shelf back." };
  if (input.edge !== undefined && !SHELF_EDGES.includes(input.edge as ShelfEdge)) return { error: "Choose a shelf edge." };
  if (input.keepsakes.some((k) => !isKeepsake(k))) return { error: "That keepsake isn't one we know." };
  if (new Set(input.keepsakes).size > MAX_KEEPSAKES) return { error: `You can set out ${MAX_KEEPSAKES} keepsakes.` };
  const earned = earnedKeepsakes(stamps);
  const locked = cleanKeepsakes(input.keepsakes).find((k) => !earned.includes(k));
  if (locked) return { error: `${KEEPSAKE_INFO[locked].name} comes with the ${keepsakeStampName(locked)} stamp. Earn it first.` };
  return {
    bookcase_shelf: input.shelf as ShelfStyle,
    ...(input.back !== undefined && { bookcase_back: input.back as ShelfBack }),
    ...(input.edge !== undefined && { bookcase_edge: input.edge as ShelfEdge }),
    bookcase_keepsakes: cleanKeepsakes(input.keepsakes),
  };
}

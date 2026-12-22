/**
 * Shelf look and keepsakes: the boards your bookcase stands on (oak, walnut, white or glass;
 * none keeps the plain look) and up to six small keepsakes set out among your books. Each
 * keepsake comes with a stamp, and can only be set out once that stamp is earned.
 *
 * Stored in user_settings.bookcase_shelf, bookcase_keepsakes and bookcase_keepsake_spots (the
 * shelf each keepsake was moved to); other people get them from profile_bookcase(), which
 * leaves out any keepsake whose stamp isn't held. The lists here match the migrations
 * (20270216000100_shelf_look.sql, 20270307000100_keepsake_spots.sql) and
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

/** How thick a board is drawn, in px or pt, and the lit line along its top. */
export const SHELF_BOARD = { height: 11, top: 2, edge: 1 } as const;

export const KEEPSAKES = ["bookends", "plant", "candle", "mug", "hourglass", "globe", "inkwell", "trophy", "cat", "tome"] as const;
export type Keepsake = (typeof KEEPSAKES)[number];

/** What each keepsake is called, the stamp it comes with, and that stamp's first goal. */
export const KEEPSAKE_INFO: Record<Keepsake, { name: string; stamp: string; first: number }> = {
  bookends: { name: "Bookends", stamp: "bookworm", first: 1 },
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

export const MAX_KEEPSAKES = 6;

/** The shelf (a bookcase section key: "reading", "finished-2025", "series-…") a keepsake was moved to. */
export type KeepsakeSpots = Partial<Record<Keepsake, string>>;

export interface ShelfLook {
  shelf: ShelfStyle;
  /** The keepsakes set out, in order. */
  keepsakes: Keepsake[];
  /** Where keepsakes were moved to; one without a spot finds its own (see keepsakeSpots). */
  spots: KeepsakeSpots;
}

export const DEFAULT_SHELF_LOOK: ShelfLook = { shelf: "none", keepsakes: [], spots: {} };

/** The longest section key a spot can name (series and author keys come from names). */
export const MAX_SPOT_LENGTH = 200;

const isKeepsake = (v: unknown): v is Keepsake => KEEPSAKES.includes(v as Keepsake);

/** Keepsakes as they are stored: known ones, none twice, at most six. */
export function cleanKeepsakes(list: readonly unknown[]): Keepsake[] {
  return [...new Set(list.filter(isKeepsake))].slice(0, MAX_KEEPSAKES);
}

/** Spots as they are stored: known keepsakes, each to a section key of 1 to 200 characters. */
export function cleanSpots(raw: unknown): KeepsakeSpots {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {};
  const spots: KeepsakeSpots = {};
  for (const [k, v] of Object.entries(raw)) {
    if (isKeepsake(k) && typeof v === "string" && v.length > 0 && v.length <= MAX_SPOT_LENGTH) spots[k] = v;
  }
  return spots;
}

/**
 * The profile_bookcase() row (shelf, keepsakes, keepsake_spots) or the user_settings columns
 * (bookcase_shelf, bookcase_keepsakes, bookcase_keepsake_spots) as a ShelfLook; anything
 * unreadable is the plain look.
 */
export function parseShelfLook(row: Record<string, unknown> | null | undefined): ShelfLook {
  if (!row) return DEFAULT_SHELF_LOOK;
  const shelf = row.shelf ?? row.bookcase_shelf;
  const keepsakes = row.keepsakes ?? row.bookcase_keepsakes;
  return {
    shelf: SHELF_STYLES.includes(shelf as ShelfStyle) ? (shelf as ShelfStyle) : "none",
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

/** Set a keepsake out, or put it away. Only earned ones can be set out, six at most. */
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
 * Where the keepsakes stand, at the end of a section's books, given the keys of the sections
 * that have books (in order). A keepsake moved to one of them stands there. The rest are
 * dealt out over the sections nobody chose, the first in the first and so on, coming back
 * around when there are more keepsakes than sections (over every section when each has a
 * chosen one). A spot whose section isn't shown (another arrangement, an empty section)
 * counts as no spot. Returns one list per section, in the order the keepsakes were set out.
 */
export function keepsakeSpots(sections: readonly string[], keepsakes: readonly Keepsake[], chosen: KeepsakeSpots = {}): Keepsake[][] {
  const spots: Keepsake[][] = sections.map(() => []);
  if (spots.length === 0) return spots;
  const at = (k: Keepsake) => (chosen[k] != null ? sections.indexOf(chosen[k]!) : -1);
  const taken = new Set(keepsakes.map(at).filter((i) => i >= 0));
  const free = sections.map((_, i) => i).filter((i) => !taken.has(i));
  const deal = free.length > 0 ? free : sections.map((_, i) => i);
  let next = 0;
  for (const k of keepsakes) {
    const i = at(k);
    spots[i >= 0 ? i : deal[next++ % deal.length]].push(k);
  }
  return spots;
}

/** Move a keepsake to a section (by key), or back to finding its own spot (null). */
export function moveKeepsake(spots: KeepsakeSpots, keepsake: Keepsake, section: string | null): KeepsakeSpots {
  const next = { ...spots };
  if (section) next[keepsake] = section.slice(0, MAX_SPOT_LENGTH);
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

/** The editor's choice as the user_settings columns, or an error message. */
export function shelfLookToStore(
  input: { shelf: unknown; keepsakes: readonly unknown[] },
  stamps: Iterable<string>,
): { bookcase_shelf: ShelfStyle; bookcase_keepsakes: Keepsake[] } | { error: string } {
  if (!SHELF_STYLES.includes(input.shelf as ShelfStyle)) return { error: "Choose a shelf style." };
  if (input.keepsakes.some((k) => !isKeepsake(k))) return { error: "That keepsake isn't one we know." };
  if (new Set(input.keepsakes).size > MAX_KEEPSAKES) return { error: `You can set out ${MAX_KEEPSAKES} keepsakes.` };
  const earned = earnedKeepsakes(stamps);
  const locked = cleanKeepsakes(input.keepsakes).find((k) => !earned.includes(k));
  if (locked) return { error: `${KEEPSAKE_INFO[locked].name} comes with the ${keepsakeStampName(locked)} stamp. Earn it first.` };
  return { bookcase_shelf: input.shelf as ShelfStyle, bookcase_keepsakes: cleanKeepsakes(input.keepsakes) };
}

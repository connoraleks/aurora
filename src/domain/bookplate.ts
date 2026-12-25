import { BOOKPLATE_MOTIF_PATHS } from "./bookplate-motifs";

/**
 * A bookplate: a small emblem a reader makes for themselves from a frame, an ink, a line
 * drawing and up to three initials. It is their stamp: it signs their guestbook notes, stamps
 * their share pictures and sits beside their picture on their page. It is their picture only
 * when they choose it (./profile-picture.ts), or while they have none. Stored on
 * profiles.bookplate; the database checks the same lists (app.is_bookplate), and the iPhone app
 * mirrors this file (ios/Aurora/Domain/Bookplate.swift).
 */

export const BOOKPLATE_FRAMES = ["round", "seal", "plate"] as const;
export type BookplateFrame = (typeof BOOKPLATE_FRAMES)[number];

export const FRAME_LABELS: Record<BookplateFrame, string> = {
  round: "Round",
  seal: "Seal",
  plate: "Plate",
};

export const BOOKPLATE_INKS = ["oxblood", "forest", "navy", "plum", "teal", "sepia", "rust", "charcoal"] as const;
export type BookplateInk = (typeof BOOKPLATE_INKS)[number];

export const INK_LABELS: Record<BookplateInk, string> = {
  oxblood: "Oxblood",
  forest: "Forest",
  navy: "Navy",
  plum: "Plum",
  teal: "Teal",
  sepia: "Sepia",
  rust: "Rust",
  charcoal: "Charcoal",
};

/** A bookplate is printed: its paper and inks are the same on every theme. Each ink is at least 5.5:1 on the paper. */
export const BOOKPLATE_PAPER = "#f5eedd";
export const INK_COLORS: Record<BookplateInk, string> = {
  oxblood: "#7a1f2b",
  forest: "#1f5136",
  navy: "#1f3a68",
  plum: "#5b2a6b",
  teal: "#0f5c63",
  sepia: "#6b4423",
  rust: "#9a4513",
  charcoal: "#2b2b33",
};

export const BOOKPLATE_MOTIFS = Object.keys(BOOKPLATE_MOTIF_PATHS) as BookplateMotif[];
export type BookplateMotif = keyof typeof BOOKPLATE_MOTIF_PATHS;

export const MOTIF_LABELS: Record<BookplateMotif, string> = {
  book: "Open book",
  worm: "Bookworm",
  feather: "Quill",
  coffee: "Coffee",
  glasses: "Glasses",
  flame: "Flame",
  cat: "Cat",
  dog: "Dog",
  bird: "Bird",
  rabbit: "Rabbit",
  snail: "Snail",
  turtle: "Turtle",
  leaf: "Leaf",
  flower: "Flower",
  tree: "Pine tree",
  mountain: "Mountain",
  moon: "Moon",
  sun: "Sun",
  sparkles: "Sparkles",
  heart: "Heart",
  crown: "Crown",
  key: "Key",
  anchor: "Anchor",
  compass: "Compass",
  castle: "Castle",
  swords: "Swords",
  ghost: "Ghost",
  rocket: "Rocket",
  telescope: "Telescope",
  lighthouse: "Lighthouse",
};

export const INITIALS_MAX = 3;

/** Three letters that spell something we'd rather not print on a page other people see. */
const REFUSED_INITIALS = ["ASS", "CUM", "FAG", "FCK", "FUC", "FUK", "KKK", "NIG", "SEX", "TIT"];

export interface Bookplate {
  frame: BookplateFrame;
  ink: BookplateInk;
  /** The drawing, or null for a monogram of the initials alone. */
  motif: BookplateMotif | null;
  /** Up to three of A to Z and 0 to 9, or "" for the drawing alone. */
  initials: string;
}

export const DEFAULT_BOOKPLATE: Bookplate = { frame: "round", ink: "oxblood", motif: "book", initials: "" };

/**
 * Initials as they're stored: capitals and digits only, accents folded to the plain letter
 * (É becomes E), at most three. Anything else typed is dropped.
 */
export function cleanInitials(text: string): string {
  return text
    .normalize("NFD")
    .toUpperCase()
    .replace(/[^A-Z0-9]/g, "")
    .slice(0, INITIALS_MAX);
}

export function initialsRefused(initials: string): boolean {
  return REFUSED_INITIALS.includes(initials);
}

/** The initials a name suggests: first and last word, like the circle shown when there's no photo. */
export function initialsFromName(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean);
  if (!parts.length) return "";
  return cleanInitials((parts[0][0] ?? "") + (parts.length > 1 ? (parts[parts.length - 1][0] ?? "") : ""));
}

const has = <T extends string>(list: readonly T[], value: unknown): value is T => typeof value === "string" && (list as readonly string[]).includes(value);

/** A stored bookplate, or null when there's none or it isn't one this app can draw. */
export function parseBookplate(raw: unknown): Bookplate | null {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return null;
  const r = raw as Record<string, unknown>;
  if (!has(BOOKPLATE_FRAMES, r.frame) || !has(BOOKPLATE_INKS, r.ink)) return null;
  // A drawing a newer app added: fall back to the initials if there are any.
  const motif = has(BOOKPLATE_MOTIFS, r.motif) ? r.motif : null;
  const initials = typeof r.initials === "string" ? cleanInitials(r.initials) : "";
  if (!motif && !initials) return null;
  return { frame: r.frame, ink: r.ink, motif, initials: initialsRefused(initials) ? "" : initials };
}

/** What to save: null when nothing would be drawn. Empty parts are left out of the stored object. */
export function bookplateToStore(b: Bookplate | null): { frame: BookplateFrame; ink: BookplateInk; motif?: BookplateMotif; initials?: string } | null {
  if (!b) return null;
  const initials = cleanInitials(b.initials);
  if (!b.motif && !initials) return null;
  return { frame: b.frame, ink: b.ink, ...(b.motif ? { motif: b.motif } : {}), ...(initials ? { initials } : {}) };
}

/** Why a bookplate can't be saved, in words to show, or null when it can. */
export function bookplateProblem(b: Bookplate | null): string | null {
  if (!b) return null;
  const initials = cleanInitials(b.initials);
  if (!b.motif && !initials) return "Pick a drawing or type your initials.";
  if (initialsRefused(initials)) return "Pick different initials.";
  return null;
}

/** Below this many points across, a bookplate with both shows the drawing alone: initials would be too small to read. */
export const BOOKPLATE_SMALL = 40;

export interface BookplateLayout {
  /** The drawing's box in the plate's 100 by 100 space, or null when it isn't drawn. */
  motif: { x: number; y: number; size: number; stroke: number } | null;
  /** The initials' center and size in the same space, or null when they aren't drawn. */
  initials: { y: number; size: number; spacing: number } | null;
}

/** Where the drawing and the initials sit, for a plate drawn `size` points across. Shared numbers with the iPhone app. */
export function bookplateLayout(b: Bookplate, size: number): BookplateLayout {
  const small = size < BOOKPLATE_SMALL;
  // A plate has square corners to fill; the round frames keep their contents nearer the middle.
  const roomy = b.frame === "plate";
  if (b.motif && b.initials && !small) {
    const box = roomy ? 40 : 34;
    return {
      motif: { x: 50 - box / 2, y: roomy ? 15 : 20, size: box, stroke: 2 },
      initials: { y: roomy ? 72 : 70, size: b.initials.length === 3 ? 15 : 17, spacing: 1.5 },
    };
  }
  if (b.motif) {
    const box = small ? 52 : roomy ? 50 : 46;
    return { motif: { x: 50 - box / 2, y: 50 - box / 2, size: box, stroke: small ? 2.4 : 2 }, initials: null };
  }
  const length = b.initials.length;
  return { motif: null, initials: { y: 51, size: length === 3 ? 24 : length === 2 ? 34 : 40, spacing: length > 1 ? 1 : 0 } };
}

/** What a screen reader says for a bookplate. */
export function bookplateLabel(b: Bookplate, owner?: string): string {
  const parts = [b.motif ? MOTIF_LABELS[b.motif].toLowerCase() : null, b.initials ? `initials ${b.initials.split("").join(" ")}` : null].filter(Boolean);
  return `${owner ? `${owner}'s bookplate` : "Bookplate"}: ${parts.join(", ")}`;
}

export function motifPath(motif: BookplateMotif): string {
  return BOOKPLATE_MOTIF_PATHS[motif];
}

export type PlateTone = "paper" | "ink";

/** One piece of a frame, in the plate's 100 by 100 space. */
export type PlateShape =
  | { kind: "circle"; cx: number; cy: number; r: number; fill?: PlateTone; stroke?: PlateTone; width?: number }
  | { kind: "rect"; x: number; y: number; w: number; h: number; rx: number; fill?: PlateTone; stroke?: PlateTone; width?: number };

/** How many bumps run around a seal's edge (the achievement stamps have the same rim). */
export const SEAL_BUMPS = 18;

/**
 * The frame, back to front: paper with an inked border (round, plate) or solid ink with a
 * scalloped rim (seal). Small plates drop the fine inner line.
 */
export function bookplateFrame(frame: BookplateFrame, small: boolean): PlateShape[] {
  if (frame === "seal") {
    // Drawn twice: a hair of paper behind the ink, so a dark seal still has an edge on a dark page.
    const rim = (r: number, fill: PlateTone): PlateShape[] =>
      Array.from({ length: SEAL_BUMPS }, (_, i) => {
        const a = (i / SEAL_BUMPS) * Math.PI * 2;
        return { kind: "circle", cx: round2(50 + Math.cos(a) * 42), cy: round2(50 + Math.sin(a) * 42), r, fill };
      });
    return [
      ...rim(8, "paper"),
      { kind: "circle", cx: 50, cy: 50, r: 43, fill: "paper" },
      ...rim(7, "ink"),
      { kind: "circle", cx: 50, cy: 50, r: 42, fill: "ink" },
      ...(small ? [] : [{ kind: "circle", cx: 50, cy: 50, r: 36.5, stroke: "paper", width: 0.9 } as PlateShape]),
    ];
  }
  if (frame === "plate") {
    return [
      { kind: "rect", x: 3, y: 3, w: 94, h: 94, rx: 15, fill: "paper" },
      { kind: "rect", x: 7, y: 7, w: 86, h: 86, rx: 11.5, stroke: "ink", width: 2.5 },
      ...(small ? [] : [{ kind: "rect", x: 11.5, y: 11.5, w: 77, h: 77, rx: 8, stroke: "ink", width: 0.8 } as PlateShape]),
    ];
  }
  return [
    { kind: "circle", cx: 50, cy: 50, r: 48, fill: "paper" },
    { kind: "circle", cx: 50, cy: 50, r: 45, stroke: "ink", width: 2.5 },
    ...(small ? [] : [{ kind: "circle", cx: 50, cy: 50, r: 40.5, stroke: "ink", width: 0.8 } as PlateShape]),
  ];
}

const round2 = (n: number) => Math.round(n * 100) / 100;

/** What the drawing and initials are printed in: ink on paper, or paper on a seal's ink. */
export function contentTone(frame: BookplateFrame): PlateTone {
  return frame === "seal" ? "paper" : "ink";
}

export function toneColor(tone: PlateTone, ink: BookplateInk): string {
  return tone === "paper" ? BOOKPLATE_PAPER : INK_COLORS[ink];
}

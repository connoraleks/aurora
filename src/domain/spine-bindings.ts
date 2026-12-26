/**
 * The six ways a drawn spine is bound, so a shelf looks like books from different printers
 * instead of one template in many colors:
 *
 * - cloth: gilt double rules at the head and foot, and a small diamond above the author;
 * - bands: leather with raised bands, the author set across the foot;
 * - label: cloth with a paper title label pasted on;
 * - jacket: a dust jacket with a block of color at the foot that holds the author;
 * - block: a block of color at the head and the publisher's dot at the foot;
 * - stripe: a paperback with one stripe down its side, the author first.
 *
 * `spineBinding` picks one that suits the genre, the same for every book of a series, and
 * `spineFrame` says where everything on it goes. Every size is a share of the shelf's height, so
 * the website, the iPhone app and the Bookshelf widget (ios/Shared/SpineBindings.swift) draw the
 * same marks at any size; spines.test.ts checks the Swift copy keeps the same numbers.
 */

export const SPINE_BINDINGS = ["cloth", "bands", "label", "jacket", "block", "stripe"] as const;
export type SpineBinding = (typeof SPINE_BINDINGS)[number];

/** What suits each genre (slugs from src/domain/genres.ts); a book gets one of them by its title. */
export const GENRE_BINDINGS: Record<string, readonly SpineBinding[]> = {
  fantasy: ["bands", "label", "cloth"],
  "historical-fiction": ["bands", "label", "cloth"],
  religion: ["bands", "cloth"],
  "science-fiction": ["block", "stripe", "jacket"],
  science: ["stripe", "block"],
  horror: ["jacket", "block", "stripe"],
  "true-crime": ["jacket", "block"],
  mystery: ["jacket", "stripe", "label"],
  thriller: ["jacket", "stripe", "block"],
  "young-adult": ["stripe", "jacket", "block"],
  adventure: ["block", "jacket"],
  business: ["block", "stripe"],
  dystopian: ["block", "jacket"],
  classics: ["cloth", "label"],
  "literary-fiction": ["cloth", "stripe"],
  poetry: ["label", "cloth"],
  history: ["bands", "cloth", "label"],
  biography: ["jacket", "cloth"],
  memoir: ["stripe", "cloth", "jacket"],
  philosophy: ["label", "cloth"],
  "short-stories": ["stripe", "cloth"],
  politics: ["cloth"],
  plays: ["cloth", "label"],
  humor: ["stripe", "block"],
  children: ["block", "stripe"],
  cooking: ["stripe", "label"],
  "graphic-novels": ["block", "stripe", "jacket"],
  "self-help": ["stripe", "block"],
};
/** For a genre that isn't listed, or none. */
export const PLAIN_BINDINGS: readonly SpineBinding[] = ["cloth", "stripe"];

/** On a book thinner than this a pasted label runs nearly edge to edge, so its title stays readable. */
export const SPINE_LABEL_THIN = 0.17;

/** `hash` is a number from 0 to 1 worked out from the title, or its series (titleHash). */
export function spineBinding(genre: string | null | undefined, hash: number): SpineBinding {
  const suits = (genre && GENRE_BINDINGS[genre]) || PLAIN_BINDINGS;
  return suits[Math.min(suits.length - 1, Math.floor(hash * suits.length))];
}

/** A box on the spine, from its top left corner. */
export interface SpineRect {
  x: number;
  y: number;
  w: number;
  h: number;
}

/**
 * rule: a gilt line in the accent color. hairline: a thin line in the title's color. block: a flat
 * block of the accent. stripe: the same down the side. band: a raised band in the leather. label:
 * a paper label with a frame. diamond: a filled one (its box is the square before it's turned).
 * lozenge: the same, outlined. dot: a round one.
 */
export const SPINE_MARKS = ["rule", "hairline", "block", "stripe", "band", "label", "diamond", "lozenge", "dot"] as const;
export type SpineMarkKind = (typeof SPINE_MARKS)[number];
export interface SpineMark extends SpineRect {
  kind: SpineMarkKind;
}

export interface SpineFrame {
  /** In the order they're painted, under the lettering. */
  marks: SpineMark[];
  title: SpineRect;
  /** The biggest the title may be set, before its style's scale. */
  titleMax: number;
  author: SpineRect | null;
}

/** One gilt line. */
export const SPINE_RULE = 0.0065;

/**
 * Where everything goes on a spine `w` thick and `h` tall. `author` is how long the author's
 * surname runs down the spine (0 for none; on raised bands it's set across, so any length will do).
 */
export function spineFrame(binding: SpineBinding, w: number, h: number, author: number): SpineFrame {
  const marks: SpineMark[] = [];
  const u = SPINE_RULE;
  const across = (kind: SpineMarkKind, y: number, tall: number) => marks.push({ kind, x: 0, y, w, h: tall });
  const centered = (kind: SpineMarkKind, y: number, side: number) => marks.push({ kind, x: (w - side) / 2, y: y - side / 2, w: side, h: side });
  /** The middle `share` of the spine. */
  const inner = (share: number, y: number, tall: number): SpineRect => ({ x: (w * (1 - share)) / 2, y, w: w * share, h: tall });

  switch (binding) {
    case "bands": {
      const at = author > 0 ? [0.1, 0.235, 0.72, 0.855] : [0.1, 0.19, 0.82, 0.91];
      for (const y of at) {
        across("band", h * y - 0.011, 0.022);
        across("rule", h * y - 0.022, u * 0.8);
        across("rule", h * y + 0.018, u * 0.8);
      }
      if (author > 0) centered("lozenge", (h * (at[0] + at[1])) / 2, 0.029);
      return {
        marks,
        title: inner(0.86, h * at[1] + 0.035, h * (at[2] - at[1]) - 0.07),
        titleMax: 0.1,
        author: author > 0 ? inner(0.8, h * at[2] + 0.023, h * (at[3] - at[2]) - 0.046) : null,
      };
    }
    case "label": {
      const thin = w < SPINE_LABEL_THIN;
      const top = h * 0.13;
      const tall = h * (author > 0 ? 0.52 : 0.64);
      const room = Math.min(author, h - 0.105 - top - tall);
      across("rule", 0.05, u * 1.4);
      across("rule", h - 0.06, u * 1.4);
      marks.push({ kind: "label", ...inner(thin ? 0.94 : 0.82, top, tall) });
      return { marks, title: inner(thin ? 0.8 : 0.62, top + 0.03, tall - 0.06), titleMax: 0.085, author: author > 0 ? inner(1, h - 0.085 - room, room) : null };
    }
    case "jacket": {
      const foot = author > 0 ? author + 0.075 : 0.085;
      across("block", h - foot, foot);
      return { marks, title: inner(0.9, 0.055, h - foot - 0.085), titleMax: 0.115, author: author > 0 ? inner(1, h - foot + 0.03, author) : null };
    }
    case "block": {
      const top = h * 0.12;
      across("block", 0, top);
      across("hairline", top + u * 1.6, u);
      centered("dot", h - 0.045, Math.min(0.036, w * 0.32));
      const taken = author > 0 ? author + 0.03 : 0;
      return { marks, title: inner(0.9, top + 0.04, h - top - 0.14 - taken), titleMax: 0.105, author: author > 0 ? inner(1, h - 0.09 - author, author) : null };
    }
    case "stripe": {
      marks.push({ kind: "stripe", x: w * 0.13, y: 0, w: Math.max(0.011, w * 0.075), h });
      const taken = author > 0 ? author + 0.04 : 0;
      const beside = (y: number, tall: number): SpineRect => ({ x: w * 0.235, y, w: w * 0.73, h: tall });
      return { marks, title: beside(0.055 + taken, h - 0.11 - taken), titleMax: 0.1, author: author > 0 ? beside(0.055, author) : null };
    }
    case "cloth": {
      across("rule", 0.05, u * 1.6);
      across("rule", 0.071, u * 0.8);
      across("rule", h - 0.076, u * 0.8);
      across("rule", h - 0.06, u * 1.6);
      if (author > 0) centered("diamond", h - 0.14 - author, 0.021);
      const taken = author > 0 ? author + 0.08 : 0;
      return { marks, title: inner(0.86, 0.105, h - 0.2 - taken), titleMax: 0.1, author: author > 0 ? inner(1, h - 0.1 - author, author) : null };
    }
  }
}

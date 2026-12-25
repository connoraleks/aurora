import { PROFILE_PICTURE_ART, type PictureLayer, type PicturePaint } from "./profile-picture-art";

/**
 * Your picture: who you are everywhere a photo shows. It is a photo you uploaded, one of the
 * ready-made drawings in a color you pick, or your bookplate, and you choose it in one place
 * (Settings, "Change picture"). However it was chosen, it is saved as your own image file in
 * avatars/<your id>/, so every screen, and every older version of the app, shows it the same
 * way it shows a photo. The file's name says which kind it is, so the picker opens on it.
 *
 * The iPhone app mirrors this file (ios/Aurora/Domain/ProfilePicture.swift); a test checks the
 * two stay the same.
 */

export const PROFILE_PICTURES = ["worm", "cat", "owl", "fox", "dragon", "ghost", "tea", "lamp", "moon", "phones", "mushroom", "stack"] as const;
export type ProfilePicture = (typeof PROFILE_PICTURES)[number];

export const PICTURE_LABELS: Record<ProfilePicture, string> = {
  worm: "Bookworm",
  cat: "Cat",
  owl: "Owl",
  fox: "Fox",
  dragon: "Dragon",
  ghost: "Ghost",
  tea: "Teacup",
  lamp: "Reading lamp",
  moon: "Sleepy moon",
  phones: "Audiobook",
  mushroom: "Mushroom house",
  stack: "Book stack",
};

export const PICTURE_COLORS = ["brick", "amber", "moss", "teal", "blue", "plum", "rose", "ink"] as const;
export type PictureColor = (typeof PICTURE_COLORS)[number];

export const PICTURE_COLOR_LABELS: Record<PictureColor, string> = {
  brick: "Brick",
  amber: "Amber",
  moss: "Moss",
  teal: "Teal",
  blue: "Blue",
  plum: "Plum",
  rose: "Rose",
  ink: "Ink",
};

/**
 * What each part of a drawing is painted with, for each color. A picture is printed: it looks
 * the same on every theme. Books, fur and trim shift with the color so they never sink into it.
 */
export const PICTURE_PAINTS: Record<PictureColor, Record<PicturePaint, string>> = {
  brick: { back: "#b04a3b", shade: "#8a3328", tint: "#d27f6d", accent: "#efb94f", book: "#2f6b70", fur: "#f0a052", eye: "#efb94f", metal: "#c99a3c" },
  amber: { back: "#c98522", shade: "#a16413", tint: "#e8b65c", accent: "#a83e2f", book: "#2f5f78", fur: "#a9492b", eye: "#efb94f", metal: "#7a3a1c" },
  moss: { back: "#5f7d43", shade: "#46602f", tint: "#93ae72", accent: "#efb94f", book: "#b04a3b", fur: "#e08a43", eye: "#efb94f", metal: "#c99a3c" },
  teal: { back: "#2c7a77", shade: "#1c5a59", tint: "#66aba4", accent: "#efb94f", book: "#c4553f", fur: "#e58c45", eye: "#efb94f", metal: "#c99a3c" },
  blue: { back: "#3f66a3", shade: "#2b4b7e", tint: "#7f9fd0", accent: "#efb94f", book: "#c4553f", fur: "#e58c45", eye: "#efb94f", metal: "#c99a3c" },
  plum: { back: "#71487f", shade: "#53305f", tint: "#a57fb2", accent: "#efb94f", book: "#cf6a55", fur: "#e8914a", eye: "#efb94f", metal: "#c99a3c" },
  rose: { back: "#c4697b", shade: "#9d4a5c", tint: "#e7a3ae", accent: "#f2c869", book: "#7b2f4b", fur: "#8f3b34", eye: "#efb94f", metal: "#c99a3c" },
  ink: { back: "#363a52", shade: "#23263a", tint: "#666c8d", accent: "#efb94f", book: "#c4553f", fur: "#e58c45", eye: "#efb94f", metal: "#c99a3c" },
};

export interface ReadyPicture {
  picture: ProfilePicture;
  color: PictureColor;
}

const has = <T extends string>(list: readonly T[], value: unknown): value is T => typeof value === "string" && (list as readonly string[]).includes(value);

export const isReadyPicture = (raw: { picture: unknown; color: unknown }): raw is ReadyPicture => has(PROFILE_PICTURES, raw.picture) && has(PICTURE_COLORS, raw.color);

/** The color each drawing is shown in where all twelve stand together and none is picked yet (Make it yours). */
export const PICTURE_SHOWN_IN: Record<ProfilePicture, PictureColor> = {
  worm: "plum",
  cat: "teal",
  owl: "rose",
  fox: "ink",
  dragon: "amber",
  ghost: "blue",
  tea: "brick",
  lamp: "moss",
  moon: "ink",
  phones: "rose",
  mushroom: "teal",
  stack: "plum",
};

/** A layer's paint as a color: one of the picked color's own, or the fixed color it names. */
function paint(value: PictureLayer["fill"], color: PictureColor): string {
  if (!value) return "none";
  return value.startsWith("#") ? value : PICTURE_PAINTS[color][value as PicturePaint];
}

/** A drawing's layers in a color, back to front over `PICTURE_PAINTS[color].back`, ready to go on SVG paths. */
export function pictureLayers({ picture, color }: ReadyPicture) {
  return PROFILE_PICTURE_ART[picture].map((layer: PictureLayer) => ({
    d: layer.d,
    fill: paint(layer.fill, color),
    stroke: paint(layer.stroke, color),
    strokeWidth: layer.width ?? 0,
    opacity: layer.opacity ?? 1,
  }));
}

/** "Cat on brick": what a screen reader says for a ready-made picture. */
export function readyPictureLabel({ picture, color }: ReadyPicture): string {
  return `${PICTURE_LABELS[picture]} on ${PICTURE_COLOR_LABELS[color].toLowerCase()}`;
}

// ---------------------------------------------------------------------------
// The saved file
// ---------------------------------------------------------------------------

/** Pixels across a saved picture, the same as an uploaded photo. */
export const PICTURE_FILE_SIZE = 512;

/** The names files get in avatars/<your id>/. A new name each time, so no old copy is shown from a cache. */
export const readyPictureFile = ({ picture, color }: ReadyPicture, now: number) => `ready-${picture}-${color}-${now}.png`;
export const bookplatePictureFile = (now: number) => `bookplate-${now}.png`;

export type PictureKind = { kind: "none" } | { kind: "photo" } | { kind: "bookplate" } | ({ kind: "ready" } & ReadyPicture);

/** Which kind of picture an avatar_url is. A drawing only a newer app knows counts as a photo. */
export function pictureKind(url: string | null | undefined): PictureKind {
  if (!url) return { kind: "none" };
  const file = url.split(/[?#]/)[0].split("/").pop() ?? "";
  if (/^bookplate-\d+\.png$/.test(file)) return { kind: "bookplate" };
  const ready = file.match(/^ready-([a-z]+)-([a-z]+)-\d+\.png$/);
  if (ready) {
    const pick = { picture: ready[1], color: ready[2] };
    if (isReadyPicture(pick)) return { kind: "ready", ...pick };
  }
  return { kind: "photo" };
}

/**
 * Where a page draws someone's bookplate itself, large: true when it takes the picture's place
 * (they have no picture, or their picture is the bookplate), so it is never drawn beside
 * a copy of itself.
 */
export function bookplateIsPicture(url: string | null | undefined): boolean {
  const { kind } = pictureKind(url);
  return kind === "none" || kind === "bookplate";
}

/** How large a bookplate is drawn inside a round picture: a plate's square corners need room. */
export const BOOKPLATE_PICTURE_SCALE = { round: 1, seal: 1, plate: 0.8 } as const;

/**
 * The drawing and color a new member starts with, until they pick their own. It follows from
 * their id, so it is the same on the website and the iPhone app and doesn't change on reload.
 */
export function starterPicture(userId: string): ReadyPicture {
  let h = 0x811c9dc5;
  for (const ch of userId.toLowerCase()) h = Math.imul(h ^ ch.charCodeAt(0), 0x01000193) >>> 0;
  return {
    picture: PROFILE_PICTURES[h % PROFILE_PICTURES.length],
    color: PICTURE_COLORS[Math.floor(h / PROFILE_PICTURES.length) % PICTURE_COLORS.length],
  };
}

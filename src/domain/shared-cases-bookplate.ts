import {
  BOOKPLATE_FRAMES, BOOKPLATE_INKS, BOOKPLATE_MOTIFS, BOOKPLATE_PAPER, BOOKPLATE_SMALL, bookplateFrame, bookplateLabel, bookplateLayout, bookplateProblem, bookplateToStore, cleanInitials, contentTone, DEFAULT_BOOKPLATE,
  FRAME_LABELS, INITIALS_MAX, initialsFromName, INK_COLORS, INK_LABELS, MOTIF_LABELS, parseBookplate, type Bookplate, type PlateShape,
} from "./bookplate";
import { BOOKPLATE_PICTURE_SCALE, bookplateIsPicture, bookplatePictureFile, PICTURE_COLOR_LABELS, PICTURE_COLORS, PICTURE_LABELS, PICTURE_SHOWN_IN, pictureKind, PROFILE_PICTURES, readyPictureFile } from "./profile-picture";
import { ask, type SharedCases } from "./shared-cases-ask";

// Bookplates, and the picture people know you by (shared-cases.ts says what these are for).

const plates: Bookplate[] = [
  DEFAULT_BOOKPLATE,
  { frame: "round", ink: "forest", motif: "cat", initials: "SR" },
  { frame: "seal", ink: "navy", motif: "tree", initials: "A1B" },
  { frame: "plate", ink: "rust", motif: "worm", initials: "K" },
  { frame: "plate", ink: "teal", motif: "moon", initials: "" },
  { frame: "round", ink: "plum", motif: null, initials: "S" },
  { frame: "seal", ink: "sepia", motif: null, initials: "SR" },
  { frame: "plate", ink: "charcoal", motif: null, initials: "SRX" },
];
const refused: Bookplate[] = [
  { frame: "round", ink: "plum", motif: null, initials: "" },
  { frame: "round", ink: "plum", motif: null, initials: " é! " },
  { frame: "round", ink: "plum", motif: null, initials: "...!" },
  { frame: "seal", ink: "plum", motif: "key", initials: "sex" },
];

/** Every piece is a square with round corners: a circle's are half its side. */
const piece = (shape: PlateShape) => ({
  ...(shape.kind === "circle" ? { x: two(shape.cx - shape.r), y: two(shape.cy - shape.r), side: shape.r * 2, corner: shape.r } : { x: shape.x, y: shape.y, side: square(shape.w, shape.h), corner: shape.rx }),
  tone: shape.fill ?? shape.stroke,
  line: shape.stroke ? (shape.width ?? null) : null,
});
const two = (n: number) => Math.round(n * 100) / 100;
function square(width: number, height: number) {
  if (width !== height) throw new Error("Android draws a bookplate's pieces as squares.");
  return width;
}

const avatars = "https://example.supabase.co/storage/v1/object/public/avatars/00000000-0000-0000-0000-000000000001";

export const BOOKPLATE_CASES: Record<string, SharedCases> = {
  "bookplate-lists": ask("src/domain/bookplate.ts", ["lists"], () => ({
    frames: BOOKPLATE_FRAMES.map((key) => ({ key, label: FRAME_LABELS[key], tone: contentTone(key), scale: BOOKPLATE_PICTURE_SCALE[key] })),
    inks: BOOKPLATE_INKS.map((key) => ({ key, label: INK_LABELS[key], color: INK_COLORS[key] })),
    motifs: BOOKPLATE_MOTIFS.map((key) => ({ key, label: MOTIF_LABELS[key] })),
    paper: BOOKPLATE_PAPER,
    initials: INITIALS_MAX,
    small: BOOKPLATE_SMALL,
  })),
  "bookplate-read": ask(
    "src/domain/bookplate.ts",
    [
      null, "round", [], {},
      { frame: "round", ink: "plum", motif: "cat", initials: "SR" },
      { frame: "round", ink: "plum", motif: "cat" },
      { frame: "seal", ink: "plum", initials: "é2" },
      { frame: "seal", ink: "plum", motif: "submarine", initials: "SR" },
      { frame: "seal", ink: "plum", motif: "submarine" },
      { frame: "hexagon", ink: "plum", motif: "cat" },
      { frame: "round", ink: "gold", motif: "cat" },
      { frame: "round", ink: "plum", motif: "cat", initials: "KKK" },
      { frame: "round", ink: "plum", motif: "cat", initials: 7 },
      { frame: "round", ink: "plum", motif: 7, initials: "" },
    ] as unknown[],
    parseBookplate,
  ),
  "bookplate-store": ask("src/domain/bookplate.ts", [...plates, ...refused], bookplateToStore),
  "bookplate-problem": ask("src/domain/bookplate.ts", [...plates, ...refused], bookplateProblem),
  "bookplate-label": ask(
    "src/domain/bookplate.ts",
    plates.flatMap((plate) => [{ plate, owner: null }, { plate, owner: "James" }]),
    ({ plate, owner }) => bookplateLabel(plate, owner ?? undefined),
  ),
  "bookplate-layout": ask(
    "src/domain/bookplate.ts",
    plates.flatMap((plate) => [24, 39.9, 40, 112].map((size) => ({ plate, size }))),
    ({ plate, size }) => bookplateLayout(plate, size),
  ),
  "bookplate-frame": ask(
    "src/domain/bookplate.ts",
    BOOKPLATE_FRAMES.flatMap((frame) => [true, false].map((small) => ({ frame, small }))),
    ({ frame, small }) => bookplateFrame(frame, small).map(piece),
  ),
  "clean-initials": ask("src/domain/bookplate.ts", ["", " ", "sr", "Élodie", "a-b.c d", "1984", "ß", "Ørsted", "日本", "📚s", "ﬁn", "İi"], cleanInitials),
  "name-initials": ask("src/domain/bookplate.ts", ["", "  ", "Sam", "sam reed", "Ana María de la Cruz", " Élodie\tÅse ", "日本 太郎", "📚 Sam", "O'Neil 3rd"], initialsFromName),
  "picture-lists": ask("src/domain/profile-picture.ts", ["lists"], () => ({
    pictures: PROFILE_PICTURES.map((key) => ({ key, label: PICTURE_LABELS[key], color: PICTURE_SHOWN_IN[key] })),
    colors: PICTURE_COLORS.map((key) => ({ key, label: PICTURE_COLOR_LABELS[key] })),
  })),
  "picture-files": ask(
    "src/domain/profile-picture.ts",
    [{ picture: "cat", color: "plum", now: 1767182400000 }, { picture: null, color: null, now: 1767182400001 }] as const,
    ({ picture, color, now }) => (picture ? readyPictureFile({ picture, color }, now) : bookplatePictureFile(now)),
  ),
  "picture-kind": ask(
    "src/domain/profile-picture.ts",
    [
      null, "", `${avatars}/1767182400000.jpg`, `${avatars}/ready-cat-plum-1767182400000.png`, `${avatars}/ready-cat-plum-1767182400000.png?v=2#x`, `${avatars}/ready-cat-plum-x.png`, `${avatars}/ready-cat-plum-.png`,
      `${avatars}/ready-newt-plum-1767182400000.png`, `${avatars}/ready-cat-gold-1767182400000.png`, `${avatars}/ready-cat-plum-1767182400000.jpg`, `${avatars}/bookplate-1767182400000.png`, `${avatars}/bookplate-1767182400000.png?x=/a.jpg`,
      `${avatars}/bookplate-.png`, `${avatars}/my-bookplate-1.png`, "https://lh3.googleusercontent.com/a/photo=s96-c",
    ],
    (url) => ({ picture: null, color: null, ...pictureKind(url), plateIsPicture: bookplateIsPicture(url) }),
  ),
};

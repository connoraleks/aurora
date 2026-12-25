/**
 * The library card in its owner's theme (Connor, 2026-12-25: "Library card should take on the
 * colors of your app"). The front is laid out like the app itself: the page's color behind, a
 * card in the Cards setting's color on it, and the accent on the name. The back's wall and
 * pocket, and the card in Apple Wallet, take the same colors. Night and Paper do on the card what
 * they do in the app: a color you picked is the page in both, and they change the card on it.
 *
 * Every color comes from app-theme.ts, already fitted to be readable, so the card can't drift
 * from the app. A theme that changes no color (the app's own look, or only a heading font) gives
 * null, and the card keeps its own look (CARD_LOOKS in src/lib/card-art.tsx). So does "Book
 * cover" with the app's accent: its color is a book's cover, not one of its own.
 *
 * The website draws every picture, so the iPhone app has no copy of this.
 */
import {
  CARD_BASE,
  PRESET_ACCENTS,
  cardFill,
  contrast,
  fitAccent,
  hardestSurface,
  mix,
  pageColors,
  resolveAccent,
  shelfBackColor,
  textMode,
  textTones,
  trueColor,
  type Mode,
} from "./app-theme";
import type { PageTheme } from "./profile-space";

export interface CardTheme {
  /** The page's colors, corner to corner; null keeps the picture's own glow. */
  page: string[] | null;
  /** The card on the page; null when the theme has only an accent, which then sits on the glow. */
  panel: string | null;
  ink: string;
  soft: string;
  accent: string;
}

/** The app's text in each mode, and how much of it quiet text keeps on a color (--washed-* in globals.css). */
const INK: Record<Mode, string> = { night: "#f4efe4", paper: "#211d18" };
const SOFT = 0.84;

/** The strongest colors in the picture's own glow (CARD_LOOKS), for an accent that sits right on it. */
export const GLOW_PEAKS: Record<Mode, string[]> = {
  night: ["#0e0c0b", "#2e6858", "#4a3961", "#473320"],
  paper: ["#f5f0e8", "#c2e0c8", "#dbd0e8"],
};

/** What a see-through card looks like on a ready-made theme's page. */
function pane(page: string, mode: Mode): string {
  return mode === "night" ? hardestSurface(page, mode) : mix(page, CARD_BASE.paper, 0.72);
}

/** The front's colors, or null when the theme changes none. */
export function cardTheme(theme: PageTheme, mode: Mode): CardTheme | null {
  const page = pageColors(theme, mode);
  const fill = cardFill(theme, mode);
  const fitted = resolveAccent(theme);
  if (!page && !fill && !fitted) return null;
  const accent = fitted?.[mode] ?? PRESET_ACCENTS.cream[mode];
  if (!page && !fill) return { page: null, panel: null, ink: INK[mode], soft: mix(GLOW_PEAKS[mode][1], INK[mode], SOFT), accent: fitAccent(accent, mode, GLOW_PEAKS[mode]) };
  const panel = fill ?? pane(page![1], mode);
  const tones = textTones(theme, mode);
  const ink = tones?.ink ?? INK[mode];
  return { page, panel, ink, soft: mix(panel, ink, tones?.muted ?? SOFT), accent };
}

export interface CheckoutTheme {
  /** Behind the card, corner to corner. */
  wall: [string, string];
  pocket: string;
  lip: string;
  onPocket: string;
  /** The mark by the address, on the pocket. */
  accent: string;
  /** The number, the rules, the stars and one of the stamps, on the paper card. */
  red: string;
  /** The other stamps. */
  stamp: string;
}

/** The back's colors around a paper card of `paper`; the card itself stays paper, as a checkout card is. */
export function checkoutTheme(theme: PageTheme, mode: Mode, paper: string): CheckoutTheme | null {
  const front = cardTheme(theme, mode);
  if (!front) return null;
  const pocket = front.panel ?? CARD_BASE[mode];
  const wall = front.page?.[1] ?? shelfBackColor(theme, mode);
  const onPaper = (color: string) => fitAccent(color, "paper", [paper]);
  return {
    wall: [front.page?.[0] ?? wall, front.page?.[front.page.length - 1] ?? wall],
    pocket,
    lip: mix(pocket, mode === "night" ? "#ffffff" : "#000000", 0.14),
    onPocket: front.ink,
    accent: front.accent,
    red: onPaper(front.accent),
    stamp: onPaper(front.page?.[1] ?? wall),
  };
}

export interface WalletTheme {
  card: string;
  ink: string;
  label: string;
  /** Behind the spines. */
  wall: string;
}

/**
 * The card in Apple Wallet, which has no Night or Paper: the page's color, with its own text on
 * it. Null for a theme whose page has no color, which keeps the app's red card.
 */
export function walletTheme(theme: PageTheme): WalletTheme | null {
  const own = trueColor(theme);
  const mode = own ? textMode(own) : "night";
  const card = pageColors(theme, mode)?.[1];
  if (!card) return null;
  const ink = textTones(theme, "page")?.ink ?? INK[mode];
  const fitted = resolveAccent(theme);
  const label = (own ? fitted?.page : fitted?.night) ?? ink;
  const back = shelfBackColor(theme, mode);
  // The shelf's back has to show against the card it's on.
  return { card, ink, label, wall: contrast(back, card) >= 1.2 ? back : mix(card, ink, 0.16) };
}

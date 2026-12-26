/**
 * Your theme across the whole app (thread "Carry profile themes across the app", 2026-12-16).
 *
 * The theme you pick for your profile (presets, or any accent and backdrop color you like)
 * also colors your own Home, Library, Social and You, unless you switch that off. Friends
 * still see it only on your profile. In the iPhone reader the controls and sheets take it too;
 * the page itself keeps its own Paper, Sepia or Night.
 *
 * Readability: whatever accent you pick, the app keeps its hue and nudges its lightness
 * (lighter on Night, darker on Paper) until it reads at 4.5:1 on every surface it can sit
 * on, including the backdrop's color. Colors that already pass are used exactly as picked.
 *
 * A backdrop color you pick yourself is drawn exactly as picked, in Night and in Paper alike
 * (Connor, 2026-12-24): the color alone decides whether the page's text is light or dark
 * (textMode), and Night or Paper changes the cards, and what sits like a card (the tab bar,
 * menus). The ready-made themes keep today's wash: no one text color reads on all of their colors.
 *
 * Mirrored on iPhone in ios/Aurora/Domain/AppTheme.swift; both are checked against the cases in
 * ios/AuroraTests/AppThemeTests.swift so the two always pick the same colors.
 */
import { normalizeHex, type Backdrop, type PageTheme } from "./profile-space";
import { LABELS, type ThemeSetting } from "./settings";

export { normalizeHex };

export type Mode = "night" | "paper";

/**
 * How strongly a backdrop's colors fill the page, whatever the cover glow is set to: as much
 * of each color as the faintest text can still be read on (washStrength), up to this.
 * Before 2026-12-24 it was a flat 0.3 / 0.15, which looked nearly black beside the widgets.
 */
export const WASH_MAX: Record<Mode, number> = { night: 0.75, paper: 0.4 };

/** The page, and what text and buttons sit on, in each mode (same as globals.css / Theme.swift). */
const BG: Record<Mode, string> = { night: "#0e0c0b", paper: "#e6dbc9" };
const RAISED: Record<Mode, string> = { night: "#1b1816", paper: "#efe7d8" };
/** Text on a button filled with the accent. */
export const ACCENT_INK: Record<Mode, string> = { night: "#1d1611", paper: "#fffaf5" };
/**
 * What a washed page draws with instead of the app's own (.washed in globals.css, Theme.swift):
 * text and fields in the Increase Contrast tones, and Night's chips and fields sunk darker,
 * not lighter, so the card is the lightest thing text sits on.
 */
const INK_FAINT: Record<Mode, { color: string; alpha: number }> = {
  night: { color: "#f4efe4", alpha: 0.76 },
  paper: { color: "#514940", alpha: 1 },
};
/** Night: a glass card, and glass again on top of it. Paper: the sunken fill on the page. */
const NIGHT_GLASS = { color: "#ffffff", alpha: 0.05 };
const PAPER_SUNKEN = { color: "#211d18", alpha: 0.06 };

export const MIN_CONTRAST = 4.5;

/** The preset accents' Night and Paper tones (cream = the app's own accent). */
export const PRESET_ACCENTS = {
  cream: { night: "#f0b768", paper: "#8d4121" },
  rose: { night: "#ec8d82", paper: "#a63f37" },
  amber: { night: "#edb055", paper: "#8a5510" },
  sage: { night: "#93c4a0", paper: "#3b6849" },
  sky: { night: "#86b8e2", paper: "#2c5c85" },
  lilac: { night: "#b7a2e3", paper: "#5c4791" },
} as const;

/** The color stops of each washing backdrop (Aurora keeps the app's own glow; Book cover glows with your theme book). */
export const BACKDROP_STOPS: Partial<Record<Backdrop, string[]>> = {
  library: ["#7a4b26", "#3b2414", "#a0692f"],
  rain: ["#5f7d95", "#2c3e50", "#8aa3b5"],
  night: ["#3b3a6b", "#1b1f4a", "#0f1230", "#3a2f6b"],
  meadow: ["#6f9a5e", "#3e6b4a", "#c4b85e"],
  sunset: ["#f2a65a", "#d9645a", "#8a4a7a"],
};

/** Ready-made themes: one tap sets backdrop, accent and heading font together. */
export const PRESETS = [
  { id: "default", label: "Book Worms", theme: { backdrop: "glow", accent: "cream", font: "serif" } },
  { id: "cover", label: "Book cover", theme: { backdrop: "cover", accent: "cream", font: "serif" } },
  { id: "library", label: "Old library", theme: { backdrop: "library", accent: "amber", font: "serif" } },
  { id: "rain", label: "Rainy window", theme: { backdrop: "rain", accent: "sky", font: "sans" } },
  { id: "night", label: "Night sky", theme: { backdrop: "night", accent: "lilac", font: "serif" } },
  { id: "meadow", label: "Meadow", theme: { backdrop: "meadow", accent: "sage", font: "rounded" } },
  { id: "sunset", label: "Sunset", theme: { backdrop: "sunset", accent: "rose", font: "serif" } },
] as const satisfies readonly { id: string; label: string; theme: Pick<PageTheme, "backdrop" | "accent" | "font"> }[];

/** Custom colors before any are picked. */
export const DEFAULT_CUSTOM_ACCENT = "#5b8def";
export const DEFAULT_CUSTOM_BACKDROP = "#2f6f73";
export const DEFAULT_CUSTOM_CARD = "#6b4a7a";

// ---------------------------------------------------------------------------
// Colors
// ---------------------------------------------------------------------------

type Rgb = [number, number, number];

function rgb(hex: string): Rgb {
  const h = hex.replace("#", "");
  return [0, 2, 4].map((i) => parseInt(h.slice(i, i + 2), 16)) as Rgb;
}

function toHex(c: Rgb): string {
  return `#${c.map((v) => Math.max(0, Math.min(255, Math.round(v))).toString(16).padStart(2, "0")).join("")}`;
}

/** `top` at `alpha` over `under`. */
export function mix(under: string, top: string, alpha: number): string {
  const a = rgb(under);
  const b = rgb(top);
  return toHex([0, 1, 2].map((i) => a[i] + (b[i] - a[i]) * alpha) as Rgb);
}

function luminance(hex: string): number {
  const [r, g, b] = rgb(hex).map((v) => {
    const s = v / 255;
    return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

export function contrast(a: string, b: string): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

function toHsl(hex: string): [number, number, number] {
  const [r, g, b] = rgb(hex).map((v) => v / 255);
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  if (max === min) return [0, 0, l];
  const d = max - min;
  const s = l > 0.5 ? d / (2 - max - min) : d / (max + min);
  let h = max === r ? (g - b) / d + (g < b ? 6 : 0) : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
  h /= 6;
  return [h, s, l];
}

function fromHsl(h: number, s: number, l: number): string {
  if (s === 0) return toHex([l * 255, l * 255, l * 255]);
  const hue = (p: number, q: number, t: number) => {
    let x = t;
    if (x < 0) x += 1;
    if (x > 1) x -= 1;
    if (x < 1 / 6) return p + (q - p) * 6 * x;
    if (x < 1 / 2) return q;
    if (x < 2 / 3) return p + (q - p) * (2 / 3 - x) * 6;
    return p;
  };
  const q = l < 0.5 ? l * (1 + s) : l + s - l * s;
  const p = 2 * l - q;
  return toHex([hue(p, q, h + 1 / 3) * 255, hue(p, q, h) * 255, hue(p, q, h - 1 / 3) * 255]);
}

// ---------------------------------------------------------------------------
// The theme's colors
// ---------------------------------------------------------------------------

/** The colors a custom backdrop washes with: a lighter tint, the color, a deeper shade. */
export function customStops(color: string): string[] {
  return [mix(color, "#ffffff", 0.25), color, mix(color, "#000000", 0.35)];
}

/** A theme's backdrop colors, or null for Aurora (the app's own glow) and Book cover (a book's). */
export function washStops(theme: Pick<PageTheme, "backdrop" | "backdropColor">): string[] | null {
  if (theme.backdrop === "custom") return theme.backdropColor ? customStops(theme.backdropColor) : null;
  return BACKDROP_STOPS[theme.backdrop] ?? null;
}

/** The backdrop color you picked yourself, which the page shows as it is; null for every other backdrop. */
export function trueColor(theme: Pick<PageTheme, "backdrop" | "backdropColor">): string | null {
  return theme.backdrop === "custom" ? theme.backdropColor : null;
}

/** The custom backdrop as CSS, the same shape as the presets' (.page-backdrop-* in globals.css). */
export function customBackdropCss(color: string): string {
  const [light, mid, deep] = customStops(color);
  return `linear-gradient(140deg, ${light} 0%, ${mid} 50%, ${deep} 100%)`;
}

/** The hardest thing to read on over a page of this color: Night's lightest, Paper's darkest. */
export function hardestSurface(page: string, mode: Mode): string {
  if (mode === "paper") return mix(page, PAPER_SUNKEN.color, PAPER_SUNKEN.alpha);
  return mix(mix(page, NIGHT_GLASS.color, NIGHT_GLASS.alpha), NIGHT_GLASS.color, NIGHT_GLASS.alpha);
}

/** The most of `stop` the page can take with its faintest text still at 4.5:1, in steps of 0.01. */
export function washStrength(stop: string, mode: Mode): number {
  const ink = INK_FAINT[mode];
  let step = Math.round(WASH_MAX[mode] * 100);
  for (; step > 0; step--) {
    const surface = hardestSurface(mix(BG[mode], stop, step / 100), mode);
    if (contrast(mix(surface, ink.color, ink.alpha), surface) >= MIN_CONTRAST) break;
  }
  return step / 100;
}

/** The page's own colors under a theme: each backdrop color as strong as text allows. */
export function washColors(stops: string[], mode: Mode): string[] {
  return stops.map((stop) => mix(BG[mode], stop, washStrength(stop, mode)));
}

/** What the page is filled with under a theme, corner to corner: your own color, or the ready-made theme's. Null for the app's own glow. */
export function pageColors(theme: Pick<PageTheme, "backdrop" | "backdropColor">, mode: Mode): string[] | null {
  const own = trueColor(theme);
  if (own) return [own, own];
  const stops = washStops(theme);
  return stops && washColors(stops, mode);
}

/** The app's own page and raised panels, for a page with colored cards and no color of its own. */
export const OWN_PLAIN: Record<Mode, { bg: string; raised: string }> = {
  night: { bg: BG.night, raised: RAISED.night },
  paper: { bg: BG.paper, raised: RAISED.paper },
};

/** A washed page's plain background and raised panels (menus), where the gradient doesn't reach. */
export function pagePlain(theme: ThemeColors, mode: Mode): { bg: string; raised: string } {
  const own = trueColor(theme);
  // Menus sit like cards, so over your own color they are your cards' color.
  if (own) return { bg: own, raised: cardFill(theme, mode) ?? RAISED[mode] };
  const bg = pageColors(theme, mode)?.[1];
  if (!bg) return OWN_PLAIN[mode];
  return { bg, raised: mode === "night" ? hardestSurface(bg, mode) : RAISED.paper };
}

/** The light text on a shelf's back (.shelf-empty in globals.css), in either mode. */
export const SHELF_BACK_INK = "#f4efe4";

/** A shelf's back on the app's own page (--shelf-back in globals.css). */
export const OWN_SHELF_BACK: Record<Mode, string> = { night: "#3d3731", paper: "#4a3f35" };

/** The faintest text on a shelf's back (a missing book's number), as a share of SHELF_BACK_INK. */
export const SHELF_BACK_FAINT = 0.8;

/** How far apart, on any of red, green and blue (0 to 255), two colors must be to tell them apart. */
export const SAME_AT_A_GLANCE = 28;

/**
 * What the Blur shelf back is drawn in (shelf-look.ts): a deep shade of the page's color, dark
 * enough in either mode for pale keepsakes to stand out and for light text to read.
 * Paper's is a little softer. On a Night page nearly that dark already it's a lighter shade
 * instead, so the back still shows.
 */
export function shelfBackColor(theme: ThemeColors, mode: Mode): string {
  // Blur, on any page; Color too while cards are see-through (shelfColorBack).
  const color = trueColor(theme) ?? washStops(theme)?.[0];
  if (!color) return OWN_SHELF_BACK[mode];
  const page = pageColors(theme, mode)![1];
  // A color you picked fills the page as it is, so its own lightness counts, not Night or Paper.
  const side = trueColor(theme) ? textMode(color) : mode;
  let back = "#000000";
  for (let step = 50; step <= 100; step++) {
    back = mix(color, "#000000", step / 100);
    if (side === "paper") back = mix(back, "#ffffff", 0.15);
    if (contrast(SHELF_BACK_INK, back) >= 7) break;
  }
  if (side !== "night" || contrast(back, page) >= 1.25) return back;
  // As much lighter than the page as the faintest text on a back still reads at.
  let lift = 14;
  do back = mix(page, "#ffffff", lift / 100);
  while (--lift >= 0 && contrast(mix(back, SHELF_BACK_INK, SHELF_BACK_FAINT), back) < MIN_CONTRAST);
  return back;
}

/** How much of a page the Blur shelf back covers (--back-haze). */
export const SHELF_HAZE = 0.62;

/**
 * The Blur shelf back in a theme: a veil of white or black exactly as light as the shelf
 * back's own shade would leave the page. A haze in that shade hid the glow of your theme book
 * behind the shelves, and the bookcase stood on a block of the bare color (Connor, 2026-12-26).
 * "Book cover" has no color, only the glow, so its veil is measured on the app's plain page. Null in
 * the app's own look, whose haze keeps its own tone.
 */
export function shelfHaze(theme: ThemeColors, mode: Mode): { color: string; alpha: number } | null {
  const page = pageColors(theme, mode)?.[1] ?? (theme.backdrop === "cover" ? BG[mode] : null);
  if (!page) return null;
  const hazed = luminance(mix(page, shelfBackColor(theme, mode), SHELF_HAZE));
  const lighter = hazed > luminance(page);
  const color = lighter ? "#ffffff" : "#000000";
  let percent = 0;
  while (percent < 100 && (lighter ? luminance(mix(page, color, percent / 100)) < hazed : luminance(mix(page, color, percent / 100)) > hazed)) percent++;
  return { color, alpha: percent / 100 };
}

/**
 * What the Color shelf back is drawn in: tied to the Cards setting, so there is no extra color
 * to pick. Cards with a color of their own lend it: the cards' own fill where that is dark
 * enough for pale keepsakes and light text (Night, mostly), and a deeper shade of their color
 * where cards are pale (Paper). See-through cards show the page, so the back is the page's
 * (shelfBackColor), as it is when the cards' color is the page's own, which would hide the back.
 */
export function shelfColorBack(theme: ThemeColors, mode: Mode): string {
  const fromPage = shelfBackColor(theme, mode);
  const tone = cardTone(theme, mode);
  let back = cardFill(theme, mode);
  if (!tone || !back) return fromPage;
  for (let step = 0; step <= 100 && contrast(SHELF_BACK_INK, back) < 7; step++) back = mix(tone, "#000000", step / 100);
  return sameAtAGlance(back, pageColors(theme, mode)?.[1] ?? BG[mode]) ? fromPage : back;
}

/** True when two colors are too alike to tell a panel of one from a page of the other. */
function sameAtAGlance(a: string, b: string): boolean {
  const [x, y] = [rgb(a), rgb(b)];
  return x.every((v, i) => Math.abs(v - y[i]) < SAME_AT_A_GLANCE);
}

type ThemeColors = Pick<PageTheme, "backdrop" | "accent" | "accentColor" | "backdropColor" | "cards" | "cardColor">;

/** The accent before it's made readable: the picked color, or the preset's tone in this mode. */
function accentTone(theme: Pick<PageTheme, "accent" | "accentColor">, mode: Mode): string {
  return (theme.accent === "custom" ? theme.accentColor : PRESET_ACCENTS[theme.accent][mode]) ?? PRESET_ACCENTS.cream[mode];
}

/**
 * The color the Cards setting gives cards, before it's fitted to the page: the solid panel's,
 * your accent or a color of their own. Null when they're see-through.
 */
export function cardTone(theme: ThemeColors, mode: Mode): string | null {
  if (theme.cards === "plain") return RAISED[mode];
  return (theme.cards === "accent" ? accentTone(theme, mode) : theme.cards === "custom" ? theme.cardColor : null) ?? null;
}

/** See-through cards over a color you picked: Night's or Paper's own, with up to this much of your color. */
export const CARD_BASE: Record<Mode, string> = { night: BG.night, paper: RAISED.paper };
export const CARD_TINT_MAX: Record<Mode, number> = { night: 0.55, paper: 0.12 };
/** Chips and fields: a little darker than what they sit on (--washed-surface-sunken). */
const SUNKEN: Record<Mode, { color: string; alpha: number }> = { night: { color: "#000000", alpha: 0.18 }, paper: PAPER_SUNKEN };

/** How much of `color` a see-through card lets in with its faintest text still at 4.5:1. */
export function cardTint(color: string, mode: Mode): number {
  const ink = INK_FAINT[mode];
  let step = Math.round(CARD_TINT_MAX[mode] * 100);
  for (; step > 0; step--) {
    const card = mix(CARD_BASE[mode], color, step / 100);
    const surfaces = [card, mix(card, SUNKEN[mode].color, SUNKEN[mode].alpha)];
    if (surfaces.every((s) => contrast(mix(s, ink.color, ink.alpha), s) >= MIN_CONTRAST)) break;
  }
  return step / 100;
}

/**
 * The color cards are filled with in this mode, as strong as text allows, or null when they're
 * see-through over the app's own page or a ready-made theme. Over a color you picked, see-through
 * cards come out as this color; themeStyle() draws them as a pane, so the cover glow shows too.
 */
export function cardFill(theme: ThemeColors, mode: Mode): string | null {
  const own = trueColor(theme);
  if (theme.cards === "match" && own) return mix(CARD_BASE[mode], own, cardTint(own, mode));
  const tone = cardTone(theme, mode);
  return tone && theme.cards !== "plain" ? washColors([tone], mode)[0] : tone;
}

/** True when text needs the firmer tones (.washed): the page or its cards are filled with a color. */
export function isWashed(theme: ThemeColors): boolean {
  return washStops(theme) !== null || theme.cards === "accent" || (theme.cards === "custom" && !!theme.cardColor);
}

/** Which mode's text reads on a page of this color: Night's light text or Paper's dark, whichever stands out more. */
export function textMode(color: string): Mode {
  return contrast("#ffffff", color) >= contrast("#000000", color) ? "night" : "paper";
}

/** Where text goes over a color you picked: straight on the page, or on Night's or Paper's cards. */
export type Place = Mode | "page";

/** What's under the text there, and which mode's text it is. */
function ground(theme: ThemeColors, place: Place): { surface: string; mode: Mode } {
  const own = trueColor(theme)!;
  return place === "page" ? { surface: own, mode: textMode(own) } : { surface: cardFill(theme, place)!, mode: place };
}

/** How strong a soft badge is: half of a deep shade under light text, a little of the color under dark. */
export const SOFT: Record<Mode, number> = { night: 0.5, paper: 0.14 };

/** A soft badge of `color` on `surface`. */
export function softOn(surface: string, color: string, mode: Mode, share = SOFT[mode]): string {
  return mix(surface, mode === "night" ? mix("#000000", color, 0.3) : color, share);
}

/** The most of a fill, up to `max`, that pure white or black still reads on: under dark text on a middling color even black only just reads. */
function readableShare(max: number, mode: Mode, fill: (share: number) => string): number {
  let step = Math.round(max * 100);
  while (step > 0 && contrast(TONES[mode].strong, fill(step / 100)) < MIN_CONTRAST) step--;
  return step / 100;
}

/** How strong soft badges are there (softOn), and how deep chips and fields sink (SUNKEN). */
function shares(theme: ThemeColors, place: Place): { soft: number; sunken: number } {
  const { surface, mode } = ground(theme, place);
  return {
    soft: readableShare(SOFT[mode], mode, (share) => softOn(surface, TONES[mode].strong, mode, share)),
    sunken: readableShare(SUNKEN[mode].alpha, mode, (share) => mix(surface, SUNKEN[mode].color, share)),
  };
}

/** The place itself, and the chips and fields there. */
function textSurfaces(theme: ThemeColors, place: Place): string[] {
  const { surface, mode } = ground(theme, place);
  return [surface, mix(surface, SUNKEN[mode].color, shares(theme, place).sunken)];
}

/** Everything accent-colored text or an accent button can sit on in this mode, on the app's own page or a ready-made theme. */
export function accentSurfaces(theme: ThemeColors, mode: Mode): string[] {
  // Paper's own page too: it's a little darker than its cards.
  const own = [RAISED[mode], ACCENT_INK[mode], ...(mode === "paper" ? [hardestSurface(BG.paper, mode)] : [])];
  const card = cardFill(theme, mode);
  return [...own, ...[...(pageColors(theme, mode) ?? []), ...(card ? [card] : [])].map((page) => hardestSurface(page, mode))];
}

/**
 * `color` made readable on `surfaces`: same hue, lightness stepped lighter (Night) or darker
 * (Paper) one percent at a time until it reaches `min` on all of them, and with `soft` on its
 * own soft badge of that strength there too.
 */
export function fitAccent(color: string, mode: Mode, surfaces: string[], min = MIN_CONTRAST, soft: number | null = null): string {
  const worst = (c: string) => Math.min(...surfaces.flatMap((s) => [contrast(c, s), ...(soft === null ? [] : [contrast(c, softOn(s, c, mode, soft))])]));
  const [h, s, start] = toHsl(color);
  let l = start;
  let out = color;
  for (let i = 0; i < 100 && worst(out) < min; i++) {
    l = Math.max(0, Math.min(1, l + (mode === "night" ? 0.01 : -0.01)));
    out = fromHsl(h, s, l);
  }
  return out;
}

/** Text and little touches over a color you picked. The numbers are how much of the ink shows. */
export interface TextTones {
  ink: string;
  muted: number;
  faint: number;
  /** A field's edge, at 3:1. */
  edge: number;
  /** Chips and fields: this much of SUNKEN over what they sit on. */
  sunken: number;
  /** Soft badges (softOn). */
  soft: number;
  success: string;
  warning: string;
  danger: string;
  focus: string;
  ring: string;
}

/** Where each tone starts: a washed page's (--washed-* in globals.css), firmed up only where your color needs it. */
const TONES: Record<Mode, TextTones & { strong: string }> = {
  night: { ink: "#f4efe4", strong: "#ffffff", muted: 0.84, faint: 0.76, edge: 0.56, sunken: 0.18, soft: SOFT.night, success: "#99dab3", warning: "#f3c484", danger: "#f8c1b9", focus: "#d5c8ed", ring: "#f28b7d" },
  paper: { ink: "#211d18", strong: "#000000", muted: 0.84, faint: 0.78, edge: 0.7, sunken: 0.06, soft: SOFT.paper, success: "#205336", warning: "#663f09", danger: "#901c13", focus: "#513f80", ring: "#8a540c" },
};

/**
 * The text there over a color you picked: the usual tones, or pure white or black and firmer
 * grays on a middling color. Null for every other backdrop, which keeps the --washed-* tones.
 */
export function textTones(theme: ThemeColors, place: Place): TextTones | null {
  if (!trueColor(theme)) return null;
  const { mode } = ground(theme, place);
  const { soft, sunken } = shares(theme, place);
  const surfaces = textSurfaces(theme, place);
  const start = TONES[mode];
  const ink = surfaces.every((s) => contrast(start.ink, s) >= 7) ? start.ink : start.strong;
  const share = (from: number, min: number) => {
    let step = Math.round(from * 100);
    while (step < 100 && surfaces.some((s) => contrast(mix(s, ink, step / 100), s) < min)) step = Math.min(100, step + 2);
    return step / 100;
  };
  const status = (c: string) => fitAccent(c, mode, surfaces, MIN_CONTRAST, soft);
  return {
    ink,
    muted: share(start.muted, MIN_CONTRAST),
    faint: share(start.faint, MIN_CONTRAST),
    edge: share(start.edge, 3),
    sunken,
    soft,
    success: status(start.success),
    warning: status(start.warning),
    danger: status(start.danger),
    focus: fitAccent(start.focus, mode, surfaces, 3),
    ring: fitAccent(start.ring, mode, surfaces, 3),
  };
}

/** The fill of a chip or field over your color, as CSS. */
export const SUNKEN_COLOR: Record<Mode, string> = { night: SUNKEN.night.color, paper: SUNKEN.paper.color };

export interface ResolvedAccent {
  night: string;
  paper: string;
  /** Straight on the page of a color you picked, in both modes; `night` and `paper` are then for its cards. Null for every other backdrop. */
  page: string | null;
  /** What you picked, for "we lightened it a little" (null for presets). */
  picked: string | null;
}

/**
 * The accent to draw with in each mode, or null for Cream on the app's own backdrop (nothing
 * changes). Presets keep their tones unless the backdrop's wash would make them hard to read.
 */
export function resolveAccent(theme: ThemeColors): ResolvedAccent | null {
  const custom = theme.accent === "custom" ? theme.accentColor : null;
  if (!custom && theme.accent === "custom") return null;
  if (theme.accent === "cream" && !isWashed(theme)) return null;
  if (!trueColor(theme)) {
    const fit = (mode: Mode) => fitAccent(accentTone(theme, mode), mode, accentSurfaces(theme, mode));
    return { night: fit("night"), paper: fit("paper"), page: null, picked: custom };
  }
  const fit = (place: Place) => {
    const { mode } = ground(theme, place);
    return fitAccent(accentTone(theme, mode), mode, [ACCENT_INK[mode], ...textSurfaces(theme, place)], MIN_CONTRAST, shares(theme, place).soft);
  };
  return { night: fit("night"), paper: fit("paper"), page: fit("page"), picked: custom };
}

/** True when anything differs from the app's own look. */
export function isCustomized(theme: PageTheme): boolean {
  return theme.backdrop !== "glow" || theme.accent !== "cream" || theme.font !== "serif" || theme.cards !== "match";
}

/** Which preset a theme matches, or null when it's your own mix. Cards are picked apart from presets, so they don't count. */
export function presetFor(theme: PageTheme): (typeof PRESETS)[number]["id"] | null {
  const hit = PRESETS.find((p) => p.theme.backdrop === theme.backdrop && p.theme.accent === theme.accent && p.theme.font === theme.font);
  return hit?.id ?? null;
}

/** "Night, Old library": what your app is wearing, for the row in Settings. `theme` is null for the app's own look. */
export function themeName(mode: ThemeSetting, theme: PageTheme | null): string {
  const label = theme && (PRESETS.find((p) => p.id === presetFor(theme))?.label ?? "Your own");
  return [LABELS.theme[mode], label].filter(Boolean).join(", ");
}

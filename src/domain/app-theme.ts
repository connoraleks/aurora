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
 * Mirrored on iPhone in ios/Aurora/Domain/AppTheme.swift; both are checked against
 * ios/AuroraTests/Fixtures/app-theme-cases.json so the two always pick the same colors.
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
const BG: Record<Mode, string> = { night: "#0e0c0b", paper: "#f5f0e8" };
const RAISED: Record<Mode, string> = { night: "#1b1816", paper: "#fffdf9" };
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
  cream: { night: "#f0b768", paper: "#a24b26" },
  rose: { night: "#ec8d82", paper: "#a63f37" },
  amber: { night: "#edb055", paper: "#8a5510" },
  sage: { night: "#93c4a0", paper: "#3b6849" },
  sky: { night: "#86b8e2", paper: "#2c5c85" },
  lilac: { night: "#b7a2e3", paper: "#5c4791" },
} as const;

/** The color stops of each washing backdrop (Aurora and Book cover keep the app's own glow). */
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

/** A theme's backdrop colors, or null for Aurora and Book cover (the app's own glow). */
export function washStops(theme: Pick<PageTheme, "backdrop" | "backdropColor">): string[] | null {
  if (theme.backdrop === "custom") return theme.backdropColor ? customStops(theme.backdropColor) : null;
  return BACKDROP_STOPS[theme.backdrop] ?? null;
}

/**
 * The colors the page itself is drawn from: a custom backdrop skips the lighter tint, which
 * turns gray once it's dark enough to read on.
 */
export function pageStops(theme: Pick<PageTheme, "backdrop" | "backdropColor">): string[] | null {
  if (theme.backdrop !== "custom") return washStops(theme);
  return theme.backdropColor ? [theme.backdropColor, mix(theme.backdropColor, "#000000", 0.12), mix(theme.backdropColor, "#000000", 0.35)] : null;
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

/** The page's gradient under a theme, corner to corner, as CSS. */
export function washCss(stops: string[], mode: Mode): string {
  return `linear-gradient(140deg, ${washColors(stops, mode).join(", ")})`;
}

/** The app's own page and raised panels, for a page with colored cards and no color of its own. */
export const OWN_PLAIN: Record<Mode, { bg: string; raised: string }> = {
  night: { bg: BG.night, raised: RAISED.night },
  paper: { bg: BG.paper, raised: RAISED.paper },
};

/** A washed page's plain background and raised panels (menus), where the gradient doesn't reach. */
export function washPlain(stops: string[], mode: Mode): { bg: string; raised: string } {
  const bg = washColors(stops, mode)[1];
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
export function shelfBackColor(stops: string[] | null, mode: Mode): string {
  // Blur, on any page; Color too while cards are see-through (shelfColorBack).
  if (!stops) return OWN_SHELF_BACK[mode];
  let back = "#000000";
  for (let step = 50; step <= 100; step++) {
    back = mix(stops[0], "#000000", step / 100);
    if (mode === "paper") back = mix(back, "#ffffff", 0.15);
    if (contrast(SHELF_BACK_INK, back) >= 7) break;
  }
  const page = washColors(stops, mode)[1];
  if (mode !== "night" || contrast(back, page) >= 1.25) return back;
  // As much lighter than the page as the faintest text on a back still reads at.
  let lift = 14;
  do back = mix(page, "#ffffff", lift / 100);
  while (--lift >= 0 && contrast(mix(back, SHELF_BACK_INK, SHELF_BACK_FAINT), back) < MIN_CONTRAST);
  return back;
}

/**
 * What the Color shelf back is drawn in: tied to the Cards setting, so there is no extra color
 * to pick. Cards with a color of their own lend it: the cards' own fill where that is dark
 * enough for pale keepsakes and light text (Night, mostly), and a deeper shade of their color
 * where cards are pale (Paper). See-through cards show the page, so the back is the page's
 * (shelfBackColor), as it is when the cards' color is the page's own, which would hide the back.
 */
export function shelfColorBack(theme: ThemeColors, mode: Mode): string {
  const stops = pageStops(theme);
  const fromPage = shelfBackColor(stops, mode);
  const tone = cardTone(theme, mode);
  let back = cardFill(theme, mode);
  if (!tone || !back) return fromPage;
  for (let step = 0; step <= 100 && contrast(SHELF_BACK_INK, back) < 7; step++) back = mix(tone, "#000000", step / 100);
  return sameAtAGlance(back, stops ? washColors(stops, mode)[1] : BG[mode]) ? fromPage : back;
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

/** The color cards are filled with in this mode, as strong as text allows, or null when they're see-through. */
export function cardFill(theme: ThemeColors, mode: Mode): string | null {
  const tone = cardTone(theme, mode);
  return tone && theme.cards !== "plain" ? washColors([tone], mode)[0] : tone;
}

/** True when text needs the firmer tones (.washed): the page or its cards are filled with a color. */
export function isWashed(theme: ThemeColors): boolean {
  return washStops(theme) !== null || theme.cards === "accent" || (theme.cards === "custom" && !!theme.cardColor);
}

/** Everything accent-colored text or an accent button can sit on, in this mode. */
export function accentSurfaces(mode: Mode, stops: string[] | null, card: string | null = null): string[] {
  return [RAISED[mode], ACCENT_INK[mode], ...[...(stops ? washColors(stops, mode) : []), ...(card ? [card] : [])].map((page) => hardestSurface(page, mode))];
}

/**
 * `color` made readable on `surfaces`: same hue, lightness stepped lighter (Night) or darker
 * (Paper) one percent at a time until it reaches 4.5:1 on all of them.
 */
export function fitAccent(color: string, mode: Mode, surfaces: string[]): string {
  const worst = (c: string) => Math.min(...surfaces.map((s) => contrast(c, s)));
  const [h, s, start] = toHsl(color);
  let l = start;
  let out = color;
  for (let i = 0; i < 100 && worst(out) < MIN_CONTRAST; i++) {
    l = Math.max(0, Math.min(1, l + (mode === "night" ? 0.01 : -0.01)));
    out = fromHsl(h, s, l);
  }
  return out;
}

export interface ResolvedAccent {
  night: string;
  paper: string;
  /** What you picked, for "we lightened it a little" (null for presets). */
  picked: string | null;
}

/**
 * The accent to draw with in each mode, or null for Cream on the app's own backdrop (nothing
 * changes). Presets keep their tones unless the backdrop's wash would make them hard to read.
 */
export function resolveAccent(theme: ThemeColors): ResolvedAccent | null {
  const stops = pageStops(theme);
  const custom = theme.accent === "custom" ? theme.accentColor : null;
  if (!custom && theme.accent === "custom") return null;
  if (theme.accent === "cream" && !isWashed(theme)) return null;
  return {
    night: fitAccent(accentTone(theme, "night"), "night", accentSurfaces("night", stops, cardFill(theme, "night"))),
    paper: fitAccent(accentTone(theme, "paper"), "paper", accentSurfaces("paper", stops, cardFill(theme, "paper"))),
    picked: custom,
  };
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

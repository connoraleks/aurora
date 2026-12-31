import { BACKDROP_STOPS, customStops, DEFAULT_CUSTOM_ACCENT, DEFAULT_CUSTOM_BACKDROP, DEFAULT_CUSTOM_CARD, PRESET_ACCENTS, PRESETS, presetFor, themeName } from "./app-theme";
import { CARD_HINTS, CARD_LABELS, CARD_STYLES, cleanLine, coverGlowLine, DEFAULT_THEME, FONT_LABELS, HEADING_FONTS, THEME_BOOK_HINT, THEME_NOTE_MAX, type PageTheme } from "./profile-space";
import { BACKDROP_STYLES, DEFAULT_SETTINGS, GLOW_HINT, LABELS, THEMES, type ThemeSetting } from "./settings";
import { ask, type SharedCases } from "./shared-cases-ask";

// Theme and colors: what there is to pick, and its words (shared-cases.ts says what these are for).

const option = (key: string, label: string, hint: string | null = null) => ({ key, label, hint });

const LISTS = {
  modes: () => THEMES.map((key) => option(key, LABELS.theme[key])),
  glows: () => BACKDROP_STYLES.map((key) => option(key, LABELS.backdrop_style[key], LABELS.backdrop_style_hint[key])),
  cards: () => CARD_STYLES.map((key) => option(key, CARD_LABELS[key], CARD_HINTS[key])),
  fonts: () => HEADING_FONTS.map((key) => option(key, FONT_LABELS[key])),
};

const theme = (over: Partial<PageTheme>): PageTheme => ({ ...DEFAULT_THEME, ...over });
const WORN: PageTheme[] = [
  ...PRESETS.map((p) => theme(p.theme)),
  theme({ backdrop: "library", accent: "amber", cards: "plain" }),
  theme({ backdrop: "library", accent: "rose" }),
  theme({ backdrop: "rain", accent: "sky", font: "mono" }),
  theme({ backdrop: "custom", backdropColor: "#2f6f73", accent: "custom", accentColor: "#5b8def" }),
];

export const THEME_CASES: Record<string, SharedCases> = {
  "theme-choices": ask("src/domain/settings.ts", Object.keys(LISTS) as (keyof typeof LISTS)[], (list) => LISTS[list]()),
  "theme-ready": ask("src/domain/app-theme.ts", ["themes"], () => PRESETS.map(({ id, label, theme: t }) => ({ id, label, ...t }))),
  "theme-words": ask("src/domain/profile-space.ts", ["words"], () => ({
    accent: DEFAULT_CUSTOM_ACCENT,
    backdrop: DEFAULT_CUSTOM_BACKDROP,
    card: DEFAULT_CUSTOM_CARD,
    noteMax: THEME_NOTE_MAX,
    bookHint: THEME_BOOK_HINT,
    glowHint: GLOW_HINT,
    look: { theme: DEFAULT_SETTINGS.theme, style: DEFAULT_SETTINGS.backdrop_style, intensity: DEFAULT_SETTINGS.backdrop_intensity },
  })),
  /** What the app wears, in words, and which ready-made theme that is. */
  "theme-name": ask(
    "src/domain/app-theme.ts",
    [{ mode: "system" as ThemeSetting, theme: null as PageTheme | null }, ...WORN.flatMap((worn, i) => [{ mode: THEMES[i % THEMES.length], theme: worn as PageTheme | null }])],
    ({ mode, theme: worn }) => ({ name: themeName(mode, worn), ready: worn && presetFor(worn) }),
  ),
  "theme-glow-line": ask(
    "src/domain/profile-space.ts",
    [
      { title: "Dune", appWide: true },
      { title: "Dune", appWide: false },
      { title: null, appWide: true },
      { title: null, appWide: false },
    ],
    ({ title, appWide }) => coverGlowLine(title, appWide),
  ),
  "clean-line": ask(
    "src/domain/profile-space.ts",
    ["", "   ", "I reread it\n\nevery  winter ", "\u00a0twice\u2003a year\u00a0", "x".repeat(200), `${"word ".repeat(27)}ends here and goes on`],
    (text) => cleanLine(text, THEME_NOTE_MAX),
  ),
  "theme-swatches": ask("src/domain/app-theme.ts", ["accents", "backdrops", "#5b8def", "#ffffff", "#000000"], (of) =>
    of === "accents" ? { accents: PRESET_ACCENTS } : of === "backdrops" ? { backdrops: BACKDROP_STOPS } : { own: customStops(of) },
  ),
};

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  ACCENT_INK,
  BACKDROP_STOPS,
  MIN_CONTRAST,
  PRESETS,
  PRESET_ACCENTS,
  WASH_MAX,
  accentSurfaces,
  cardFill,
  contrast,
  hardestSurface,
  isCustomized,
  mix,
  pageStops,
  presetFor,
  resolveAccent,
  themeName,
  washColors,
  washPlain,
} from "./app-theme";
import { CARD_STYLES, DEFAULT_THEME, type PageTheme } from "./profile-space";

const read = (path: string) => readFileSync(join(__dirname, path), "utf8");
const swiftTheme = read("../../ios/Aurora/Domain/AppTheme.swift");
const swiftTests = read("../../ios/AuroraTests/AppThemeTests.swift");

/** The cases AppThemeTests.swift checks the iPhone app against. */
function swiftCases() {
  const block = swiftTests.split("// app-theme cases: start")[1].split("// app-theme cases: end")[0];
  const str = (v: string) => (v === "nil" ? null : JSON.parse(v));
  return [...block.matchAll(/Case\(backdrop: (".*?"), accent: (".*?"), accentColor: (nil|".*?"), backdropColor: (nil|".*?")(?:, cards: (".*?"), cardColor: (nil|".*?"))?, night: (nil|".*?"), paper: (nil|".*?")\)/g)].map(
    (m) => ({
      theme: { backdrop: str(m[1]), accent: str(m[2]), font: "serif", accentColor: str(m[3]), backdropColor: str(m[4]), cards: m[5] ? str(m[5]) : "match", cardColor: m[6] ? str(m[6]) : null } as PageTheme,
      night: str(m[7]) as string | null,
      paper: str(m[8]) as string | null,
    }),
  );
}

describe("app theme", () => {
  it("picks the same colors as the iPhone app", () => {
    const cases = swiftCases();
    expect(cases.length).toBeGreaterThan(10);
    for (const c of cases) {
      const r = resolveAccent(c.theme);
      expect({ night: r?.night ?? null, paper: r?.paper ?? null }, `${c.theme.backdrop}/${c.theme.accent}/${c.theme.accentColor}`).toEqual({
        night: c.night,
        paper: c.paper,
      });
    }
  });

  it("keeps every accent readable on everything it can sit on", () => {
    const accents = [...Object.keys(PRESET_ACCENTS), "custom"] as PageTheme["accent"][];
    const backdrops = [...Object.keys(BACKDROP_STOPS), "glow", "custom"] as PageTheme["backdrop"][];
    const colors = ["#5b8def", "#ffeb3b", "#1a1a1a", "#ffffff", "#000000", "#ff00ff", "#00ff88", "#7f7f7f"];
    for (const accent of accents)
      for (const backdrop of backdrops)
        for (const color of colors) {
          for (const cards of CARD_STYLES) {
            const theme: PageTheme = { ...DEFAULT_THEME, accent, backdrop, accentColor: color, backdropColor: color, cards, cardColor: color };
            const r = resolveAccent(theme);
            if (!r) continue;
            const stops = pageStops(theme);
            for (const mode of ["night", "paper"] as const)
              for (const s of accentSurfaces(mode, stops, cardFill(theme, mode)))
                expect(contrast(r[mode], s), `${accent}/${backdrop}/${color}/${cards} cards, ${mode} on ${s}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
          }
        }
  });

  // Any backdrop color fills the page (2026-12-24): these read the tokens a washed page draws with.
  it("keeps every washed text color readable on every backdrop", () => {
    const css = read("../app/globals.css");
    const start = css.indexOf("--washed-surface-sunken");
    const night = css.slice(start, css.indexOf("}", start));
    const paperStart = css.indexOf("--washed-surface-sunken", start + 10);
    const paper = css.slice(paperStart, css.indexOf("}", paperStart));
    const token = (body: string, name: string): { color: string; alpha: number } => {
      const v = body.match(new RegExp(`--washed-${name}: ([^;]+);`))![1];
      const rgb = v.match(/^rgb\((\d+) (\d+) (\d+) \/ ([\d.]+)\)$/);
      return rgb ? { color: `#${[1, 2, 3].map((i) => Number(rgb[i]).toString(16).padStart(2, "0")).join("")}`, alpha: Number(rgb[4]) } : { color: v, alpha: 1 };
    };
    const colors = ["#4f787c", "#ffeb3b", "#1a1a1a", "#ffffff", "#000000", "#ff00ff", "#00ff88", "#0000ff", "#ff0000", "#f5e6c8"];
    const themes = [...Object.keys(BACKDROP_STOPS).map((b) => ({ backdrop: b, backdropColor: null })), ...colors.map((c) => ({ backdrop: "custom", backdropColor: c }))];
    for (const theme of themes as Pick<PageTheme, "backdrop" | "backdropColor">[])
      for (const [mode, body] of [["night", night], ["paper", paper]] as const) {
        const stops = pageStops(theme)!;
        for (const page of [...washColors(stops, mode), washPlain(stops, mode).raised]) {
          const surfaces = page === washPlain(stops, mode).raised ? [page] : [page, hardestSurface(page, mode)];
          for (const surface of surfaces) {
            const at = `${theme.backdrop} ${theme.backdropColor} ${mode} on ${surface}`;
            const on = (name: string) => { const t = token(body, name); return contrast(mix(surface, t.color, t.alpha), surface); };
            for (const name of ["ink-muted", "ink-faint", "success", "warning", "danger"]) expect(on(name), `${name}, ${at}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
            for (const name of ["field-edge", "focus", "ring-streak"]) expect(on(name), `${name}, ${at}`).toBeGreaterThanOrEqual(3);
          }
        }
      }
  });

  it("gives cards a look of their own, whatever the backdrop is", () => {
    const teal: PageTheme = { ...DEFAULT_THEME, backdrop: "custom", backdropColor: "#4f787c", accent: "custom", accentColor: "#e8b86b" };
    expect(cardFill(teal, "night")).toBeNull();
    expect(cardFill({ ...teal, cards: "plain" }, "night")).toBe("#1b1816");
    // The same color as the page would be with it as a backdrop, so the washed text tones read on it.
    for (const mode of ["night", "paper"] as const) {
      expect(cardFill({ ...teal, cards: "custom", cardColor: "#6b4a7a" }, mode)).toBe(washColors(["#6b4a7a"], mode)[0]);
      expect(cardFill({ ...teal, cards: "accent" }, mode)).toBe(washColors(["#e8b86b"], mode)[0]);
    }
    expect(isCustomized({ ...DEFAULT_THEME, cards: "plain" })).toBe(true);
    // Presets leave your cards alone, so they still match with any cards.
    expect(presetFor({ ...DEFAULT_THEME, backdrop: "meadow", accent: "sage", font: "rounded", cards: "accent" })).toBe("meadow");
  });

  it("fills the page with your color instead of nearly black", () => {
    // Connor's teal: the shelf widget draws it as is; the page used to end up near #1c2526.
    const [top] = washColors(pageStops({ backdrop: "custom", backdropColor: "#4f787c" })!, "night");
    expect(contrast(top, "#0e0c0b")).toBeGreaterThan(1.8);
  });

  it("uses a color exactly as picked when it already reads well", () => {
    const r = resolveAccent({ ...DEFAULT_THEME, accent: "custom", accentColor: "#ffeb3b" });
    expect(r).toEqual({ night: "#ffeb3b", paper: "#827500", picked: "#ffeb3b" });
  });

  it("leaves the app alone for its own look", () => {
    expect(resolveAccent(DEFAULT_THEME)).toBeNull();
    expect(isCustomized(DEFAULT_THEME)).toBe(false);
    expect(isCustomized({ ...DEFAULT_THEME, font: "mono" })).toBe(true);
    expect(presetFor({ ...DEFAULT_THEME, backdrop: "meadow", accent: "sage", font: "rounded" })).toBe("meadow");
    expect(presetFor({ ...DEFAULT_THEME, backdrop: "meadow", accent: "rose", font: "rounded" })).toBeNull();
  });

  it("names what your app is wearing", () => {
    expect(themeName("night", null)).toBe("Night");
    expect(themeName("system", { ...DEFAULT_THEME, backdrop: "library", accent: "amber" })).toBe("Match device, Old library");
    expect(themeName("paper", { ...DEFAULT_THEME, backdrop: "library", accent: "sky" })).toBe("Paper, Your own");
  });

  it("AppTheme.swift carries the same presets and numbers", () => {
    expect(swiftTheme).toContain(`static let washMaxNight = ${WASH_MAX.night}`);
    expect(swiftTheme).toContain(`static let washMaxPaper = ${WASH_MAX.paper}`);
    expect(swiftTheme).toContain(`static let accentInkNight = "${ACCENT_INK.night}"`);
    expect(swiftTheme).toContain(`static let accentInkPaper = "${ACCENT_INK.paper}"`);
    for (const [name, tones] of Object.entries(PRESET_ACCENTS)) expect(swiftTheme).toContain(`.${name}: ("${tones.night}", "${tones.paper}")`);
    for (const [name, stops] of Object.entries(BACKDROP_STOPS)) expect(swiftTheme).toContain(`.${name}: [${stops!.map((s) => `"${s}"`).join(", ")}]`);
    for (const p of PRESETS)
      expect(swiftTheme).toContain(`Preset(id: "${p.id}", label: "${p.label}", backdrop: .${p.theme.backdrop}, accent: .${p.theme.accent}, font: .${p.theme.font})`);
  });
});

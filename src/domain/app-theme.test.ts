import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  ACCENT_INK,
  BACKDROP_STOPS,
  MIN_CONTRAST,
  PRESETS,
  PRESET_ACCENTS,
  WASH_OPACITY,
  accentSurfaces,
  contrast,
  isCustomized,
  presetFor,
  resolveAccent,
  themeName,
  washStops,
} from "./app-theme";
import { DEFAULT_THEME, type PageTheme } from "./profile-space";

const read = (path: string) => readFileSync(join(__dirname, path), "utf8");
const swiftTheme = read("../../ios/Aurora/Domain/AppTheme.swift");
const swiftTests = read("../../ios/AuroraTests/AppThemeTests.swift");

/** The cases AppThemeTests.swift checks the iPhone app against. */
function swiftCases() {
  const block = swiftTests.split("// app-theme cases: start")[1].split("// app-theme cases: end")[0];
  const str = (v: string) => (v === "nil" ? null : JSON.parse(v));
  return [...block.matchAll(/Case\(backdrop: (".*?"), accent: (".*?"), accentColor: (nil|".*?"), backdropColor: (nil|".*?"), night: (nil|".*?"), paper: (nil|".*?")\)/g)].map(
    (m) => ({
      theme: { backdrop: str(m[1]), accent: str(m[2]), font: "serif", accentColor: str(m[3]), backdropColor: str(m[4]) } as PageTheme,
      night: str(m[5]) as string | null,
      paper: str(m[6]) as string | null,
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
          const theme: PageTheme = { ...DEFAULT_THEME, accent, backdrop, accentColor: color, backdropColor: color };
          const r = resolveAccent(theme);
          if (!r) continue;
          const stops = washStops(theme);
          for (const s of accentSurfaces("night", stops)) expect(contrast(r.night, s), `${accent}/${backdrop}/${color} Night on ${s}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
          for (const s of accentSurfaces("paper", stops)) expect(contrast(r.paper, s), `${accent}/${backdrop}/${color} Paper on ${s}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
        }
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
    expect(swiftTheme).toContain(`static let washNight = ${WASH_OPACITY.night}`);
    expect(swiftTheme).toContain(`static let washPaper = ${WASH_OPACITY.paper}`);
    expect(swiftTheme).toContain(`static let accentInkNight = "${ACCENT_INK.night}"`);
    expect(swiftTheme).toContain(`static let accentInkPaper = "${ACCENT_INK.paper}"`);
    for (const [name, tones] of Object.entries(PRESET_ACCENTS)) expect(swiftTheme).toContain(`.${name}: ("${tones.night}", "${tones.paper}")`);
    for (const [name, stops] of Object.entries(BACKDROP_STOPS)) expect(swiftTheme).toContain(`.${name}: [${stops!.map((s) => `"${s}"`).join(", ")}]`);
    for (const p of PRESETS)
      expect(swiftTheme).toContain(`Preset(id: "${p.id}", label: "${p.label}", backdrop: .${p.theme.backdrop}, accent: .${p.theme.accent}, font: .${p.theme.font})`);
  });
});

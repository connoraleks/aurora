import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";
import { tokens } from "./tokens";

/**
 * WCAG 2.1 AA: text needs 4.5:1 against what it sits on, in Night and in Paper. The colours
 * are read from globals.css itself, so changing a token there that drops a pair below the
 * line fails here. Also checks that tokens.ts and the iPhone app's Theme.swift carry the
 * same text colours as the stylesheet.
 */

type Rgba = [number, number, number, number];
type Rgb = [number, number, number];

const read = (path: string) => readFileSync(fileURLToPath(new URL(path, import.meta.url)), "utf8");
const css = read("../app/globals.css");
const themeSwift = read("../../ios/Aurora/Design/Theme.swift");
// The tones for a page filled with a theme's color, apart from the app's own.
const swiftWashed = themeSwift.slice(themeSwift.indexOf("enum Washed {"), themeSwift.indexOf("}", themeSwift.indexOf("enum Washed {")));
const swift = themeSwift.replace(swiftWashed, "");

function parseColor(value: string): Rgba {
  const v = value.trim().toLowerCase();
  const hex = v.match(/^#([0-9a-f]{6})$/);
  if (hex) return [0, 2, 4].map((i) => parseInt(hex[1].slice(i, i + 2), 16)).concat(1) as Rgba;
  const fn = v.match(/^rgba?\(([^)]+)\)$/);
  if (fn) {
    const parts = fn[1].split(/[\s,/]+/).filter(Boolean).map(Number);
    return [parts[0], parts[1], parts[2], parts[3] ?? 1];
  }
  throw new Error(`Not a colour this test can read: ${value}`);
}

/** The custom properties of the first rule that starts with `selector`. */
function block(selector: string): Record<string, string> {
  const start = css.indexOf(`${selector} {`);
  if (start < 0) throw new Error(`No rule for ${selector} in globals.css`);
  const body = css.slice(start, css.indexOf("\n}", start));
  return Object.fromEntries([...body.matchAll(/--([\w-]+):\s*([^;]+);/g)].map((m) => [m[1], m[2]]));
}

const over = (fg: Rgba, bg: Rgb): Rgb => [0, 1, 2].map((i) => fg[i] * fg[3] + bg[i] * (1 - fg[3])) as Rgb;
function luminance(c: Rgb) {
  const [r, g, b] = c.map((v) => {
    const s = v / 255;
    return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}
function ratio(a: Rgb, b: Rgb) {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

const THEMES = { Night: block('[data-theme="night"]'), Paper: block('[data-theme="paper"]') };

describe.each(Object.entries(THEMES))("%s contrast", (_name, vars) => {
  const color = (name: string) => parseColor(vars[name]);
  const bg = over(color("bg"), [0, 0, 0]);
  const raised = over(color("surface-raised"), bg);
  // Everything text is drawn on: the page, a glass card over it, a raised panel, and the
  // sunken fill (fields, chips) over each of those.
  const grounds: Record<string, Rgb> = {
    page: bg,
    card: over(color("surface"), bg),
    raised,
    "sunken on the page": over(color("surface-sunken"), bg),
    "sunken on a raised panel": over(color("surface-sunken"), raised),
  };

  it.each(["ink", "ink-muted", "ink-faint", "accent", "success", "warning", "danger"])("%s text reads on every surface", (name) => {
    for (const [ground, base] of Object.entries(grounds)) {
      expect(ratio(over(color(name), base), base), `${name} on ${ground}`).toBeGreaterThanOrEqual(4.5);
    }
  });

  it.each(["accent", "success", "warning", "danger"])("%s text reads on its own soft badge", (name) => {
    for (const base of [bg, raised]) {
      const soft = over(color(`${name}-soft`), base);
      expect(ratio(over(color(name), soft), soft), `${name} on ${name}-soft`).toBeGreaterThanOrEqual(4.5);
    }
  });

  it("button labels read on their buttons", () => {
    expect(ratio(over(color("primary-ink"), bg), over(color("primary"), bg))).toBeGreaterThanOrEqual(4.5);
    expect(ratio(over(color("accent-ink"), bg), over(color("accent"), bg))).toBeGreaterThanOrEqual(4.5);
    // The danger button writes in the page colour.
    expect(ratio(bg, over(color("danger"), bg))).toBeGreaterThanOrEqual(4.5);
  });

  it("a text field's edge can be found on every surface (3:1)", () => {
    // The edge is drawn over the field's own fill: the sunken fill on the website, the glass
    // surface on iPhone. It has to stand out from what is outside the field and from the fill.
    for (const [ground, base] of [["page", bg], ["card", over(color("surface"), bg)], ["raised", raised]] as const) {
      for (const fillName of ["surface-sunken", "surface"]) {
        const fill = over(color(fillName), base);
        const edge = over(color("field-edge"), fill);
        expect(ratio(edge, base), `field edge on ${ground}, ${fillName} fill`).toBeGreaterThanOrEqual(3);
        if (fillName === "surface-sunken") expect(ratio(edge, fill), `field edge against its fill on ${ground}`).toBeGreaterThanOrEqual(3);
      }
    }
  });

  it("the Streak ring and the gradient's start stand out from the page (3:1)", () => {
    const start = parseColor(vars["aurora-start"]);
    expect(vars["aurora"], "--aurora starts with --aurora-start").toContain(`${vars["aurora-start"]} 0%`);
    expect(ratio(over(color("ring-streak"), bg), bg), "ring-streak").toBeGreaterThanOrEqual(3);
    expect(ratio(over(start, bg), bg), "aurora start").toBeGreaterThanOrEqual(3);
  });

  it("the focus ring stands out from the page (3:1)", () => {
    expect(ratio(over(color("focus"), bg), bg)).toBeGreaterThanOrEqual(3);
  });
});

describe("the three copies of the palette agree", () => {
  const camel = (name: string) => name.replace(/-(\w)/g, (_m, c: string) => c.toUpperCase());
  const NAMES = ["bg", "surface", "surface-raised", "surface-sunken", "line", "line-strong", "field-edge", "ink", "ink-muted", "ink-faint", "primary", "primary-ink", "accent", "accent-hover", "accent-ink", "accent-soft", "success", "warning", "danger", "focus"];

  it.each([
    ["light", THEMES.Paper],
    ["dark", THEMES.Night],
  ] as const)("tokens.ts %s matches globals.css", (mode, vars) => {
    const copy = tokens.color[mode] as Record<string, unknown>;
    for (const name of NAMES) {
      expect(parseColor(String(copy[camel(name)])), name).toEqual(parseColor(vars[name]));
    }
  });

  it("tokens.ts has Paper's glow and the tones of a page filled with a theme's color", () => {
    const glows = [THEMES.Paper, THEMES.Night].map((vars) => [1, 2, 3].map((n) => vars[`glow-${n}`]));
    expect([tokens.color.light.glow, tokens.color.dark.glow]).toEqual(glows);
    // In globals.css Night's come first, then Paper's.
    for (const [at, mode] of (["dark", "light"] as const).entries()) {
      for (const name of ["surface-sunken", "field-edge", "ink-muted", "ink-faint", "success", "warning", "danger", "focus"]) {
        const web = [...css.matchAll(new RegExp(`--washed-${name}: ([^;]+);`, "g"))][at][1];
        expect(parseColor((tokens.color.washed[mode] as Record<string, string>)[camel(name)]), `${name} ${mode}`).toEqual(parseColor(web));
      }
    }
  });

  it("the system theme's light half matches Paper", () => {
    const system = block('[data-theme="system"]');
    for (const name of [...NAMES, "ring-streak", "aurora", "aurora-start"]) expect(system[name], name).toBe(THEMES.Paper[name]);
  });

  it("Increase Contrast: the website and the iPhone app use the same firmer values", () => {
    const more = css.slice(css.indexOf("@media (prefers-contrast: more)"));
    const rule = (selector: string) => {
      const start = more.indexOf(`${selector} {`);
      const body = more.slice(start, more.indexOf("}", start));
      return Object.fromEntries([...body.matchAll(/--([\w-]+):\s*([^;]+);/g)].map((m) => [m[1], m[2]]));
    };
    const web = { Light: rule('[data-theme="paper"]'), Dark: rule('[data-theme="night"]') };
    for (const name of ["line", "line-strong", "field-edge", "ink-muted", "ink-faint"]) {
      for (const mode of ["Light", "Dark"] as const) {
        const m = swift.match(new RegExp(`static let (?:${camel(name)}|base${camel(`-${name}`)}) = .*highContrast${mode}: \\.hex\\(0x([0-9A-Fa-f]{6})(?:,\\s*([\\d.]+))?\\)`));
        expect(m, `Theme.${camel(name)} highContrast${mode}`).not.toBeNull();
        expect([...parseColor(`#${m![1]}`).slice(0, 3), m![2] ? Number(m![2]) : 1], `${name} ${mode}`).toEqual(parseColor(web[mode][name]));
        const copy = tokens.color.highContrast[mode === "Light" ? "light" : "dark"] as Record<string, string>;
        expect(parseColor(copy[camel(name)]), `tokens.ts ${name} ${mode}`).toEqual(parseColor(web[mode][name]));
      }
    }
    // The system theme's light half repeats Paper's values.
    const system = css.slice(css.indexOf("@media (prefers-contrast: more) and (prefers-color-scheme: light)"));
    for (const name of ["line", "line-strong", "field-edge", "ink-muted", "ink-faint"]) expect(system).toContain(`--${name}: ${web.Light[name]};`);
  });

  const swiftColor = (source: string): Rgba => {
    const m = source.match(/\.hex\(0x([0-9A-Fa-f]{6})(?:,\s*([\d.]+))?\)/);
    if (!m) throw new Error(`Not a colour: ${source}`);
    return [...parseColor(`#${m[1]}`).slice(0, 3), m[2] ? Number(m[2]) : 1] as Rgba;
  };

  it("a page filled with a theme's color uses the same tones on the website and the iPhone app", () => {
    // Night's come first, then Paper's, then Paper's again for the system theme.
    const web = (name: string) => [...css.matchAll(new RegExp(`--washed-${name}: ([^;]+);`, "g"))].map((m) => m[1]);
    for (const name of ["surface-sunken", "field-edge", "ink-muted", "ink-faint", "success", "danger"]) {
      const [night, paper, system] = web(name);
      expect(system, `${name} (system)`).toBe(paper);
      const line = swiftWashed.match(new RegExp(`static let ${camel(name)} = dynamic\\(light: (.+?\\)), dark: (.+?\\))\\)`));
      expect(line, `Theme.Washed.${camel(name)}`).not.toBeNull();
      expect(swiftColor(line![1]), `${name} (Paper)`).toEqual(parseColor(paper));
      expect(swiftColor(line![2]), `${name} (Night)`).toEqual(parseColor(night));
    }
  });

  it("a cover glows over a theme's color as strongly on both", () => {
    const pageTheming = read("../../ios/Aurora/Friends/PageTheming.swift");
    expect(pageTheming).toContain(`static let coverStrength = ${css.match(/--cover-strength: ([\d.]+);/)![1]}`);
    expect(pageTheming).toContain(`static let calmCover = ${css.match(/--calm-cover-on-color: ([\d.]+);/)![1]}`);
    expect(swift).toContain(`static let calmCover = ${css.match(/--calm-cover: ([\d.]+);/)![1]}`);
  });

  it("Theme.swift matches globals.css", () => {
    for (const name of ["bg", "surface", "surface-raised", "surface-sunken", "line", "line-strong", "field-edge", "ink", "ink-muted", "ink-faint", "primary", "primary-ink", "accent", "accent-ink", "accent-soft", "success", "danger"]) {
      // Colors a theme can replace (accent, primary) keep the app's own as `base…` (AppThemeStore).
      const base = `base${camel(name)[0].toUpperCase()}${camel(name).slice(1)}`;
      const line = swift.match(new RegExp(`static let (?:${camel(name)}|${base}) = dynamic(?:Color)?\\(light: (.+?\\)), dark: (.+?\\))[,)]`));
      expect(line, `Theme.${camel(name)}`).not.toBeNull();
      expect(swiftColor(line![1]), `${name} (Paper)`).toEqual(parseColor(THEMES.Paper[name]));
      expect(swiftColor(line![2]), `${name} (Night)`).toEqual(parseColor(THEMES.Night[name]));
    }
  });
});

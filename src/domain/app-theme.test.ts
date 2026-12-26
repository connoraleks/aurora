import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  ACCENT_INK,
  BACKDROP_STOPS,
  MIN_CONTRAST,
  OWN_PLAIN,
  OWN_SHELF_BACK,
  PRESETS,
  PRESET_ACCENTS,
  SAME_AT_A_GLANCE,
  SHELF_BACK_FAINT,
  SHELF_BACK_INK,
  SHELF_HAZE,
  WASH_MAX,
  accentSurfaces,
  cardFill,
  contrast,
  hardestSurface,
  isCustomized,
  mix,
  pageColors,
  pagePlain,
  presetFor,
  resolveAccent,
  shelfBackColor,
  shelfColorBack,
  shelfHaze,
  softOn,
  textMode,
  textTones,
  themeName,
  washColors,
} from "./app-theme";
import { CARD_STYLES, DEFAULT_THEME, type PageTheme } from "./profile-space";
import { SHELF_BACK_WOOD } from "./shelf-look";

const read = (path: string) => readFileSync(join(__dirname, path), "utf8");
const swiftTheme = read("../../ios/Aurora/Domain/AppTheme.swift");
const swiftTests = read("../../ios/AuroraTests/AppThemeTests.swift");

/** The cases AppThemeTests.swift checks the iPhone app against. */
function swiftCases() {
  const block = swiftTests.split("// app-theme cases: start")[1].split("// app-theme cases: end")[0];
  const str = (v: string) => (v === "nil" ? null : JSON.parse(v));
  return [...block.matchAll(/Case\(backdrop: (".*?"), accent: (".*?"), accentColor: (nil|".*?"), backdropColor: (nil|".*?")(?:, cards: (".*?"), cardColor: (nil|".*?"))?, night: (nil|".*?"), paper: (nil|".*?")(?:, page: (".*?"))?\)/g)].map(
    (m) => ({
      theme: { backdrop: str(m[1]), accent: str(m[2]), font: "serif", accentColor: str(m[3]), backdropColor: str(m[4]), cards: m[5] ? str(m[5]) : "match", cardColor: m[6] ? str(m[6]) : null } as PageTheme,
      night: str(m[7]) as string | null,
      paper: str(m[8]) as string | null,
      page: (m[9] ? str(m[9]) : null) as string | null,
    }),
  );
}

describe("app theme", () => {
  it("picks the same colors as the iPhone app", () => {
    const cases = swiftCases();
    expect(cases.length).toBeGreaterThan(10);
    for (const c of cases) {
      const r = resolveAccent(c.theme);
      expect({ night: r?.night ?? null, paper: r?.paper ?? null, page: r?.page ?? null }, `${c.theme.backdrop}/${c.theme.accent}/${c.theme.accentColor}`).toEqual({
        night: c.night,
        paper: c.paper,
        page: c.page,
      });
    }
  });

  it("draws text over a color you picked in the same tones as the iPhone app", () => {
    const block = swiftTests.split("// text tones: start")[1].split("// text tones: end")[0];
    const cases = [...block.matchAll(/ToneCase\(color: "(.*?)", cards: "(.*?)",\s+night: "(.*?)",\s+paper: "(.*?)",\s+page: "(.*?)"\)/g)];
    expect(cases.length).toBeGreaterThan(4);
    const percent = (share: number) => Math.round(share * 100);
    for (const [, color, cards, ...expected] of cases) {
      const theme: PageTheme = { ...DEFAULT_THEME, backdrop: "custom", backdropColor: color, accent: "custom", accentColor: "#e8b86b", cards: cards as PageTheme["cards"] };
      (["night", "paper", "page"] as const).forEach((place, i) => {
        const t = textTones(theme, place)!;
        const first = place === "page" ? textMode(color) : cardFill(theme, place);
        expect([first, t.ink, ...[t.muted, t.faint, t.edge, t.sunken, t.soft].map(percent), t.success, t.warning, t.danger, t.focus, t.ring].join(" "), `${color} ${place}`).toBe(expected[i]);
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
            if (backdrop === "custom") continue; // checked below, on the page and on its cards
            for (const mode of ["night", "paper"] as const)
              for (const s of accentSurfaces(theme, mode))
                expect(contrast(r[mode], s), `${accent}/${backdrop}/${color}/${cards} cards, ${mode} on ${s}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
          }
        }
  });

  /** Colors that are hard to read on, and Connor's own. The grays sit where white and black text read equally badly. */
  const HARD = ["#005871", "#4f787c", "#ffeb3b", "#1a1a1a", "#ffffff", "#000000", "#ff00ff", "#00ff88", "#0000ff", "#ff0000", "#f5e6c8", "#757575", "#767676", "#7a7a7a", "#808080", "#d9604f"];

  it("shows a color you picked exactly as picked, in Night and in Paper", () => {
    for (const color of HARD) {
      const theme: PageTheme = { ...DEFAULT_THEME, backdrop: "custom", backdropColor: color };
      for (const mode of ["night", "paper"] as const) {
        expect(new Set(pageColors(theme, mode))).toEqual(new Set([color]));
        expect(pagePlain(theme, mode).bg).toBe(color);
      }
      // Night's cards are dark and Paper's are light, whatever the color.
      expect(contrast(cardFill(theme, "night")!, "#ffffff"), color).toBeGreaterThan(7);
      expect(contrast(cardFill(theme, "paper")!, "#000000"), color).toBeGreaterThan(12);
    }
    // The color alone decides the page's text.
    expect(textMode("#005871")).toBe("night");
    expect(textMode("#f5e6c8")).toBe("paper");
  });

  it("keeps text readable on a color you picked, and on its cards", () => {
    for (const color of HARD)
      for (const cards of CARD_STYLES)
        for (const place of ["night", "paper", "page"] as const) {
          const mode = place === "page" ? textMode(color) : place;
          const theme: PageTheme = { ...DEFAULT_THEME, backdrop: "custom", backdropColor: color, cards, cardColor: cards === "custom" ? "#6b4a7a" : null, accent: "custom", accentColor: "#c1fffe" };
          const t = textTones(theme, place)!;
          const sunk = (s: string) => mix(s, mode === "night" ? "#000000" : "#211d18", t.sunken);
          const plain = place === "page" ? color : cardFill(theme, place)!;
          for (const s of [plain, sunk(plain)]) {
            const at = `${color}, ${cards} cards, ${place} on ${s}`;
            for (const a of [1, t.muted, t.faint]) expect(contrast(mix(s, t.ink, a), s), `ink ${a}, ${at}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
            expect(contrast(mix(s, t.ink, t.edge), s), `edge, ${at}`).toBeGreaterThanOrEqual(3);
            for (const c of [t.focus, t.ring]) expect(contrast(c, s), at).toBeGreaterThanOrEqual(3);
            for (const c of [t.success, t.warning, t.danger, resolveAccent(theme)![place]!]) {
              expect(contrast(c, s), `${c}, ${at}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
              if (s === plain) expect(contrast(c, softOn(s, c, mode, t.soft)), `${c} on its badge, ${at}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
            }
          }
        }
    // The accent keeps its color on cards, even when the page needs it nearly white.
    const muted: PageTheme = { ...DEFAULT_THEME, backdrop: "custom", backdropColor: "#4f787c", accent: "custom", accentColor: "#e8b86b" };
    expect(resolveAccent(muted)).toMatchObject({ night: "#e8b86b", page: "#fcf5eb" });
    // Ready-made themes keep their wash.
    expect(textTones({ ...DEFAULT_THEME, backdrop: "rain" }, "night")).toBeNull();
  });

  // The ready-made themes, and the cards over a color you picked (globals.css): these read the tokens a washed page draws with.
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
    const reads = (body: string, surfaces: string[], at: string) => {
      for (const surface of surfaces) {
        const on = (name: string) => { const t = token(body, name); return contrast(mix(surface, t.color, t.alpha), surface); };
        for (const name of ["ink-muted", "ink-faint", "success", "warning", "danger"]) expect(on(name), `${name}, ${at} on ${surface}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
        for (const name of ["field-edge", "focus", "ring-streak"]) expect(on(name), `${name}, ${at} on ${surface}`).toBeGreaterThanOrEqual(3);
      }
    };
    for (const [mode, body] of [["night", night], ["paper", paper]] as const) {
      for (const backdrop of Object.keys(BACKDROP_STOPS) as PageTheme["backdrop"][]) {
        const theme: PageTheme = { ...DEFAULT_THEME, backdrop };
        reads(body, [...pageColors(theme, mode)!.flatMap((page) => [page, hardestSurface(page, mode)]), pagePlain(theme, mode).raised], `${backdrop} ${mode}`);
      }
      const sunken = token(body, "surface-sunken");
      for (const backdropColor of HARD) {
        const card = cardFill({ ...DEFAULT_THEME, backdrop: "custom", backdropColor }, mode)!;
        reads(body, [card, mix(card, sunken.color, sunken.alpha)], `cards over ${backdropColor} ${mode}`);
      }
    }
  });

  it("gives cards a look of their own, whatever the backdrop is", () => {
    const teal: PageTheme = { ...DEFAULT_THEME, backdrop: "custom", backdropColor: "#4f787c", accent: "custom", accentColor: "#e8b86b" };
    // See-through over your own color: Night's or Paper's card, tinted with it.
    expect([cardFill(teal, "night"), cardFill(teal, "paper")]).toEqual(["#324749", "#dcdacd"]);
    expect(cardFill({ ...teal, backdrop: "rain" }, "night")).toBeNull();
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

  it("draws the same shelf backs as the iPhone app", () => {
    const cases = swiftCases();
    const block = swiftTests.split("// shelf-back cases: start")[1].split("// shelf-back cases: end")[0];
    const backs = [...block.matchAll(/ShelfBack\(blurNight: "(.*?)", blurPaper: "(.*?)", colorNight: "(.*?)", colorPaper: "(.*?)"\)/g)].map((m) => m.slice(1, 5));
    expect(backs.length).toBe(cases.length);
    cases.forEach(({ theme }, i) => {
      expect(
        [shelfBackColor(theme, "night"), shelfBackColor(theme, "paper"), shelfColorBack(theme, "night"), shelfColorBack(theme, "paper")],
        `${theme.backdrop}/${theme.cards}/${theme.cardColor}`,
      ).toEqual(backs[i]);
    });
    // The stylesheet's own look comes Night first, then Paper twice (picked, and following the device).
    const css = read("../app/globals.css");
    expect(swiftTheme).toContain(`static let shelfBackInk = "${SHELF_BACK_INK}"`);
    expect(swiftTheme).toContain(`static let ownShelfBackNight = "${OWN_SHELF_BACK.night}"`);
    expect(swiftTheme).toContain(`static let ownShelfBackPaper = "${OWN_SHELF_BACK.paper}"`);
    expect(swiftTheme).toContain(`static let sameAtAGlance: Double = ${SAME_AT_A_GLANCE}`);
    expect(swiftTheme).toContain(`static let shelfBackFaint = ${SHELF_BACK_FAINT}`);
    expect(css).toContain(`--ink-faint: color-mix(in srgb, var(--shelf-back-ink) ${SHELF_BACK_FAINT * 100}%, transparent);`);
    expect([...css.matchAll(/^\s*--shelf-back: (#[0-9a-f]{6});/gm)].map((m) => m[1])).toEqual([OWN_SHELF_BACK.night, OWN_SHELF_BACK.paper, OWN_SHELF_BACK.paper]);
    expect(css).toContain(`--shelf-back-ink: ${SHELF_BACK_INK};`);
  });

  it("keeps every shelf back dark enough for pale keepsakes and light text", () => {
    const backdrops = [...Object.keys(BACKDROP_STOPS), "glow", "cover", "custom"] as PageTheme["backdrop"][];
    const colors = ["#5b8def", "#ffeb3b", "#1a1a1a", "#ffffff", "#000000", "#ff00ff", "#00ff88", "#7f7f7f", "#005871", "#f5e6c8"];
    // The faintest text on a back: a missing book's number, at 80% of the ink (globals.css, SeriesShelf.swift).
    const faint = (back: string) => contrast(mix(back, SHELF_BACK_INK, SHELF_BACK_FAINT), back);
    const seen = new Set<string>(Object.values(OWN_SHELF_BACK));
    for (const backdrop of backdrops)
      for (const backdropColor of colors)
        for (const cards of CARD_STYLES)
          for (const cardColor of colors.slice(0, 5)) {
            const theme: PageTheme = { ...DEFAULT_THEME, backdrop, backdropColor, accent: "custom", accentColor: cardColor, cards, cardColor };
            for (const mode of ["night", "paper"] as const) {
              seen.add(shelfBackColor(theme, mode));
              seen.add(shelfColorBack(theme, mode));
            }
          }
    for (const wood of Object.values(SHELF_BACK_WOOD)) if (wood) seen.add(wood.from).add(wood.to);
    expect(seen.size).toBeGreaterThan(30);
    for (const back of seen) {
      expect(contrast(SHELF_BACK_INK, back), back).toBeGreaterThanOrEqual(5.9);
      expect(faint(back), `faint text on ${back}`).toBeGreaterThanOrEqual(MIN_CONTRAST);
    }
  });

  it("draws the Blur shelf back as a veil the cover glow shows through, as light as before", () => {
    const block = swiftTests.split("// shelf-haze cases: start")[1].split("// shelf-haze cases: end")[0];
    const hazes = [...block.matchAll(/"(.*?)"/g)].map((m) => m[1]);
    const words = (theme: PageTheme) => (["night", "paper"] as const).map((m) => shelfHaze(theme, m)).map((h) => (h ? `${h.color} ${h.alpha.toFixed(2)}` : "own")).join(", ");
    expect(swiftCases().map(({ theme }) => words(theme))).toEqual(hazes);
    for (const { theme } of swiftCases())
      for (const mode of ["night", "paper"] as const) {
        const haze = shelfHaze(theme, mode);
        if (!haze) continue;
        const page = pageColors(theme, mode)?.[1] ?? OWN_PLAIN[mode].bg;
        // White, black or nothing, so whatever hue glows behind it stays.
        expect(["#ffffff", "#000000"]).toContain(haze.color);
        const [veiled, shade] = [mix(page, haze.color, haze.alpha), mix(page, shelfBackColor(theme, mode), SHELF_HAZE)];
        expect(contrast(veiled, shade), `${theme.backdrop} ${mode}`).toBeLessThan(1.05);
        expect(contrast(veiled, page), `${theme.backdrop} ${mode} shows`).toBeGreaterThan(1.05);
      }
    expect(swiftTheme).toContain(`static let shelfHazeShare = ${SHELF_HAZE}`);
    expect(read("../app/globals.css")).toContain(`var(--shelf-haze, color-mix(in srgb, var(--shelf-back) ${SHELF_HAZE * 100}%, transparent))`);
  });

  it("ties the Color shelf back to your cards", () => {
    const teal: PageTheme = { ...DEFAULT_THEME, backdrop: "custom", backdropColor: "#4f787c", accent: "custom", accentColor: "#e8b86b" };
    for (const mode of ["night", "paper"] as const) {
      // See-through cards show the page, so the back is the page's.
      expect(shelfColorBack(teal, mode)).toBe(shelfBackColor(teal, mode));
      // The app's own look has one tone.
      expect(shelfColorBack(DEFAULT_THEME, mode)).toBe(OWN_SHELF_BACK[mode]);
    }
    // Cards the color of the page would hide the back, so it's the page's own shade for backs.
    const same: PageTheme = { ...teal, backdropColor: "#1b1816", cards: "plain" };
    expect(cardFill(same, "night")).toBe("#1b1816");
    expect(shelfColorBack(same, "night")).toBe(shelfBackColor(same, "night"));
    // A color you picked is the page in both modes, so its Blur is too.
    expect(shelfBackColor(teal, "paper")).toBe(shelfBackColor(teal, "night"));
    // Night cards are dark enough as they are; pale Paper cards lend a deeper shade of their color.
    const plum: PageTheme = { ...teal, cards: "custom", cardColor: "#6b4a7a" };
    expect(shelfColorBack(plum, "night")).toBe(cardFill(plum, "night"));
    expect(shelfColorBack(plum, "paper")).toBe("#624470");
    expect(shelfColorBack({ ...teal, cards: "accent" }, "night")).toBe(cardFill({ ...teal, cards: "accent" }, "night"));
    // Solid cards: the dark panel in Night, a deep gray of the light one in Paper.
    expect(shelfColorBack({ ...teal, cards: "plain" }, "night")).toBe("#1b1816");
    expect(shelfColorBack({ ...teal, cards: "plain" }, "paper")).toBe("#514f49");
  });

  it("uses a color exactly as picked when it already reads well", () => {
    const r = resolveAccent({ ...DEFAULT_THEME, accent: "custom", accentColor: "#ffeb3b" });
    expect(r).toEqual({ night: "#ffeb3b", paper: "#645a00", page: null, picked: "#ffeb3b" });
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

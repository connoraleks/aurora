import { describe, expect, it } from "vitest";
import { PRESETS, contrast, type Mode } from "./app-theme";
import { GLOW_PEAKS, cardTheme, checkoutTheme, walletTheme } from "./card-theme";
import { parseTheme } from "./profile-space";

const MODES: Mode[] = ["night", "paper"];
const PAPER_CARDS: Record<Mode, string> = { night: "#efe0bd", paper: "#fdf6e6" };
/** Easy and awkward colors: dark, pale, middling, pure. */
const COLORS = ["#005871", "#c1fffe", "#f2c6d0", "#808080", "#ffe600", "#1b1f8a", "#000000", "#ffffff", "#d9645a", "#6f9a5e"];
const mine = parseTheme({ backdrop: "custom", backdrop_color: "#005871", accent: "custom", accent_color: "#c1fffe" });

/** The themes to read the card in, by accent, so no one test has to go through them all. */
const themes: [string, ReturnType<typeof parseTheme>[]][] = [
  ["a ready-made theme", PRESETS.map((p) => parseTheme(p.theme))],
  ...COLORS.map((accent_color): [string, ReturnType<typeof parseTheme>[]] => [
    `the accent ${accent_color}`,
    [
      parseTheme({ accent: "custom", accent_color }),
      parseTheme({ accent: "custom", accent_color, card_style: "accent" }),
      parseTheme({ backdrop: "sunset", accent: "custom", accent_color, card_style: "custom", card_color: "#6b4a7a" }),
      ...COLORS.flatMap((backdrop_color) => ["match", "plain", "accent", "custom"].map((card_style) => parseTheme({ backdrop: "custom", backdrop_color, accent: "custom", accent_color, card_style, card_color: "#7a2e52" }))),
    ],
  ]),
];

describe("the library card in its owner's theme", () => {
  it("is your page's color exactly, with your accent on the card", () => {
    expect(cardTheme(mine, "night")).toMatchObject({ page: ["#005871", "#005871"], accent: "#c1fffe" });
    // Paper changes the card, never the page.
    const paper = cardTheme(mine, "paper")!;
    expect(paper.page).toEqual(["#005871", "#005871"]);
    expect(paper.panel).not.toBe(cardTheme(mine, "night")!.panel);
    expect(walletTheme(mine)).toMatchObject({ card: "#005871", label: "#c1fffe" });
  });

  it("follows the Cards setting", () => {
    const panel = (card_style: string) => cardTheme(parseTheme({ backdrop: "custom", backdrop_color: "#005871", accent: "rose", card_style, card_color: "#7a2e52" }), "night")!.panel;
    expect(new Set(["match", "plain", "accent", "custom"].map(panel)).size).toBe(4);
  });

  it("keeps the app's own look without a theme's colors", () => {
    for (const theme of [parseTheme(null), parseTheme({ font: "mono" }), parseTheme({ backdrop: "cover" })]) {
      expect(walletTheme(theme)).toBeNull();
      for (const mode of MODES) {
        expect(cardTheme(theme, mode)).toBeNull();
        expect(checkoutTheme(theme, mode, PAPER_CARDS[mode])).toBeNull();
      }
    }
  });

  it.each(themes)("can be read in %s, on the front, the back and in Wallet", (_, group) => {
    const hard: string[] = [];
    const check = (what: string, theme: unknown, text: string, on: string) => {
      if (contrast(text, on) < 4.5) hard.push(`${what} ${text} on ${on}: ${contrast(text, on).toFixed(2)} ${JSON.stringify(theme)}`);
    };
    for (const theme of group) {
      for (const mode of MODES) {
        const front = cardTheme(theme, mode);
        const back = checkoutTheme(theme, mode, PAPER_CARDS[mode]);
        if (!front || !back) continue;
        for (const on of front.panel ? [front.panel] : GLOW_PEAKS[mode])
          for (const part of ["ink", "soft", "accent"] as const) check(`${mode} ${part}`, theme, front[part], on);
        check(`${mode} pocket`, theme, back.onPocket, back.pocket);
        for (const part of ["red", "stamp"] as const) check(`${mode} ${part}`, theme, back[part], PAPER_CARDS[mode]);
      }
      const wallet = walletTheme(theme);
      if (wallet) for (const part of ["ink", "label"] as const) check(`wallet ${part}`, theme, wallet[part], wallet.card);
    }
    expect(hard).toEqual([]);
  });
});

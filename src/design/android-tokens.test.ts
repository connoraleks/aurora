import { describe, expect, it } from "vitest";
import { BOOKPLATE_MOTIF_PATHS } from "../domain/bookplate-motifs";
import { PICTURE_COLOR_LABELS, PICTURE_LABELS, PICTURE_PAINTS, PICTURE_SHOWN_IN } from "../domain/profile-picture";
import { PROFILE_PICTURE_ART } from "../domain/profile-picture-art";
import { tokens } from "./tokens";

/**
 * The Android app's colors, ready-made pictures and bookplates are made from the website's here.
 *
 * When this fails after you changed one: run `npm run tokens` and commit the files with your
 * change. Never edit them by hand.
 */

const { light, dark, washed, highContrast, ...shared } = tokens.color;

/** "#f4efe4" or "rgba(255,255,255,0.05)" as 0xAARRGGBB. */
function argb(color: string): string {
  const hex = color.match(/^#([0-9a-f]{6})$/);
  const rgba = color.match(/^rgba\((\d+),(\d+),(\d+),([\d.]+)\)$/);
  if (!hex && !rgba) throw new Error(`Not a color this can write: ${color}`);
  const byte = (n: number) => Math.round(n).toString(16).padStart(2, "0");
  const digits = hex ? `ff${hex[1]}` : [Number(rgba![4]) * 255, ...rgba!.slice(1, 4).map(Number)].map(byte).join("");
  return `0x${digits.toUpperCase()}`;
}

const list = (colors: readonly string[]) => `listOf(${colors.map(argb).join(", ")})`;
const value = (v: string | readonly string[]) => (typeof v === "string" ? argb(v) : list(v));
type Colors = Record<string, string | readonly string[]>;

const kotlinClass = (name: string, colors: Colors) => [
  `data class ${name}(`,
  ...Object.entries(colors).map(([key, v]) => `    val ${key}: ${typeof v === "string" ? "Long" : "List<Long>"},`),
  ")",
];
const instance = (name: string, type: string, colors: Colors) => [`    val ${name} = ${type}(`, ...Object.entries(colors).map(([key, v]) => `        ${key} = ${value(v)},`), "    )"];

function kotlinFile(): string {
  return [
    "// Made from src/design/tokens.ts by `npm run tokens`. Don't edit this file by hand: change that",
    "// one and run the command. The website's tests fail when the two differ.",
    "",
    "package live.bookworms.rules",
    "",
    "/** The app's own colors in Night or Paper, each as 0xAARRGGBB. */",
    ...kotlinClass("Palette", dark),
    "",
    "/** Text, fields and chips on a page filled with a theme's color. */",
    ...kotlinClass("WashedPalette", washed.dark),
    "",
    "/** What changes when somebody asks their phone for more contrast. */",
    ...kotlinClass("HighContrastPalette", highContrast.dark),
    "",
    "object Tokens {",
    ...instance("night", "Palette", dark),
    ...instance("paper", "Palette", light),
    ...instance("washedNight", "WashedPalette", washed.dark),
    ...instance("washedPaper", "WashedPalette", washed.light),
    ...instance("highContrastNight", "HighContrastPalette", highContrast.dark),
    ...instance("highContrastPaper", "HighContrastPalette", highContrast.light),
    "",
    "    /** The brand's gradient, and Paper's with its deeper start. */",
    `    val aurora = ${list(shared.aurora)}`,
    `    val auroraPaper = ${list(shared.auroraPaper)}`,
    "",
    "    /** The metals of a stamp, bronze, silver and gold, where the light catches them and where it doesn't reach. */",
    ...(["stamp", "stampLight", "stampDark"] as const).map((name) => `    val ${name} = ${list([shared[name].bronze, shared[name].silver, shared[name].gold])}`),
    "}",
    "",
  ].join("\n");
}

describe("the Android app's colors", () => {
  it("says what tokens.ts says", async () => {
    await expect(kotlinFile()).toMatchFileSnapshot("../../android/rules/src/main/kotlin/live/bookworms/rules/Tokens.kt");
  });

  it("has the same colors in Night and Paper", () => {
    expect(Object.keys(light).sort()).toEqual(Object.keys(dark).sort());
    expect(Object.keys(washed.light)).toEqual(Object.keys(washed.dark));
    expect(Object.keys(highContrast.light)).toEqual(Object.keys(highContrast.dark));
  });

  it("writes a color the way Android reads one", () => {
    expect(argb("#f4efe4")).toBe("0xFFF4EFE4");
    expect(argb("rgba(255,255,255,0.05)")).toBe("0x0DFFFFFF");
    expect(() => argb("oklch(0.5 0.1 20)")).toThrow();
  });
});

describe("the Android app's ready-made pictures", () => {
  it("are the website's drawings in the website's colors, by the same names", async () => {
    const pictures = { labels: PICTURE_LABELS, colors: PICTURE_COLOR_LABELS, art: PROFILE_PICTURE_ART, paints: PICTURE_PAINTS, shownIn: PICTURE_SHOWN_IN };
    await expect(`${JSON.stringify(pictures, null, 1)}\n`).toMatchFileSnapshot("../../android/app/src/main/res/raw/profile_pictures.json");
  });
});

describe("the Android app's bookplates", () => {
  it("carry the website's line drawings", async () => {
    await expect(`${JSON.stringify(BOOKPLATE_MOTIF_PATHS, null, 1)}\n`).toMatchFileSnapshot("../../android/app/src/main/res/raw/bookplate_motifs.json");
  });
});

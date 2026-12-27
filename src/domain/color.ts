/**
 * Color arithmetic, in one place: reading and writing "#rrggbb", mixing, how light a color is,
 * and whether text can be read on another. Themes, spines, cards and the year's colors all
 * use it. The iPhone app's is ios/Shared/ColorMath.swift, with the same numbers.
 */

/** Red, green and blue, 0 to 255. */
export type RGB = readonly [number, number, number];

export const rounded = (c: RGB): RGB => [Math.round(c[0]), Math.round(c[1]), Math.round(c[2])];

/** Null for anything that isn't exactly "#rrggbb". */
export function parseHex(hex: string): RGB | null {
  const m = /^#([0-9a-f]{6})$/i.exec(hex);
  if (!m) return null;
  const n = parseInt(m[1], 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

/** A color known to be written "#rrggbb" (one of the app's own, or one already checked); black if it isn't. */
export const rgbOf = (hex: string): RGB => parseHex(hex) ?? [0, 0, 0];

const byte = (v: number) => Math.round(Math.min(255, Math.max(0, v))).toString(16).padStart(2, "0");

export const toHex = (c: RGB) => `#${c.map(byte).join("")}`;

/** "#rrggbb" at a strength from 0 to 1, as "#rrggbbaa". */
export const withAlpha = (hex: string, alpha: number) => hex + byte(alpha * 255);

/** `a` with `t` (0 to 1) of `b` in it. */
export const mixColors = (a: RGB, b: RGB, t: number): RGB => [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t];

/** How light a color looks, 0 (black) to 1 (white), as WCAG counts it. */
export function luminance([r, g, b]: RGB): number {
  const ch = (v: number) => {
    const s = v / 255;
    return s <= 0.03928 ? s / 12.92 : ((s + 0.055) / 1.055) ** 2.4;
  };
  return 0.2126 * ch(r) + 0.7152 * ch(g) + 0.0722 * ch(b);
}

/** WCAG contrast: 1 (the same color) to 21 (black on white). Text needs 4.5. */
export function contrast(a: RGB, b: RGB): number {
  const [hi, lo] = [luminance(a), luminance(b)].sort((x, y) => y - x);
  return (hi + 0.05) / (lo + 0.05);
}

/** How colorful: 0 for grays, 1 for a pure hue. */
export function chroma([r, g, b]: RGB): number {
  return (Math.max(r, g, b) - Math.min(r, g, b)) / 255;
}

/** Hue in degrees, saturation and lightness 0 to 1. */
export function toHsl(c: RGB): [number, number, number] {
  const [r, g, b] = [c[0] / 255, c[1] / 255, c[2] / 255];
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  const d = max - min;
  if (d === 0) return [0, 0, l];
  const h = max === r ? ((g - b) / d + 6) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return [h * 60, d / (1 - Math.abs(2 * l - 1)), l];
}

export function fromHsl(h: number, s: number, l: number): RGB {
  const c = (1 - Math.abs(2 * l - 1)) * s;
  const x = c * (1 - Math.abs(((h / 60) % 2) - 1));
  const m = l - c / 2;
  const [r, g, b] = h < 60 ? [c, x, 0] : h < 120 ? [x, c, 0] : h < 180 ? [0, c, x] : h < 240 ? [0, x, c] : h < 300 ? [x, 0, c] : [c, 0, x];
  return rounded([(r + m) * 255, (g + m) * 255, (b + m) * 255]);
}

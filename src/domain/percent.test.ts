import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";
import { amountPercent, percentText, reachPercent, wholePercent } from "./progress";

/**
 * One way to round a percent for showing, on the website and the iPhone app. The numbers
 * in SAMPLES are also checked by ios/AuroraTests (PercentTests), so the two can't drift.
 */
const SAMPLES: [value: number, whole: number, reach: number, amount: number][] = [
  [0, 0, 0, 0],
  [0.4, 0, 1, 0],
  [0.5, 0, 1, 1],
  [41.2, 41, 42, 41],
  [44.6, 44, 45, 45],
  [99.6, 99, 100, 100],
  [100, 100, 100, 100],
  [120, 100, 100, 120],
  [-3, 0, 0, 0],
];

describe("rounding a percent for showing", () => {
  it("rounds a place in a book down, a place something waits at up, and an amount to the nearest", () => {
    for (const [value, whole, reach, amount] of SAMPLES) {
      expect(wholePercent(value), `place ${value}`).toBe(whole);
      expect(reachPercent(value), `waits at ${value}`).toBe(reach);
      expect(amountPercent(value), `amount ${value}`).toBe(amount);
    }
    expect(percentText(99.6)).toBe("99%");
    expect(wholePercent(Number.NaN)).toBe(0);
  });

  /** Every source file under a folder, skipping tests and build output. */
  function sources(dir: string, extensions: string[]): string[] {
    const out: string[] = [];
    for (const name of readdirSync(dir)) {
      if (name === "node_modules" || name === "build" || name.startsWith(".")) continue;
      const path = join(dir, name);
      if (statSync(path).isDirectory()) out.push(...sources(path, extensions));
      else if (extensions.some((e) => name.endsWith(e)) && !/\.test\.tsx?$/.test(name) && !/Tests?\.swift$/.test(name)) out.push(path);
    }
    return out;
  }

  const root = process.cwd();
  const offenders = (files: string[], pattern: RegExp, allowed: Record<string, string>) =>
    files
      .filter((file) => !allowed[relative(root, file)])
      .flatMap((file) =>
        readFileSync(file, "utf8")
          .split("\n")
          .map((line, i) => (pattern.test(line) ? `${relative(root, file)}:${i + 1}: ${line.trim()}` : null))
          .filter((x): x is string => x !== null),
      );

  it("is not done by hand on the website", () => {
    // `${Math.floor(x)}%` in a string, or {Math.floor(x)}% in markup: use percentText,
    // reachPercent or amountPercent from src/domain/progress.ts.
    const byHand = /Math\.(floor|round|ceil)\([^`"']*\)\}%/;
    const allowed = {
      "src/domain/bookcase.ts": "a width for the page's styles, to a tenth of a percent; not a number anyone reads",
    };
    expect(offenders(sources(join(root, "src"), [".ts", ".tsx"]), byHand, allowed)).toEqual([]);
  });

  it("is not done by hand on the iPhone", () => {
    // "\(Int(x.rounded(.down)))%" or "\(Int(x))%": use Percent.text, Percent.whole,
    // Percent.reach or Percent.amount from ios/Shared/Percent.swift.
    const byHand = /\\\(Int\([^"]*\)\)%/;
    const allowed = {
      "ios/Aurora/Reader/ReaderPresets.swift": "the reader's text size as a percent of normal, not a place in a book",
      "ios/Aurora/Reader/ReaderSettingsSheet.swift": "the reader's text size as a percent of normal, not a place in a book",
    };
    expect(offenders(sources(join(root, "ios"), [".swift"]), byHand, allowed)).toEqual([]);
  });
});

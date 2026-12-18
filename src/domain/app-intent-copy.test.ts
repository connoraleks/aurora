import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";

/**
 * App Store Connect refuses an upload when the text of a Shortcuts action or widget setting
 * (an App Intent's title, description, parameters or phrases) names an Apple product:
 * "ITMS-90626: Invalid Siri Support ... cannot contain 'iphone'". The compiler doesn't catch
 * it and the build only fails after upload, so this reads the files that declare App Intents
 * and checks their quoted text.
 */
const BANNED = /\b(iphones?|ipads?|ipod|apple watch|siri|apple)\b/i;
const ROOTS = ["ios/Aurora", "ios/AuroraWidgets", "ios/AuroraShare", "ios/Shared"];

function swiftFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return swiftFiles(path);
    return name.endsWith(".swift") ? [path] : [];
  });
}

/** Lines that are part of an intent's own text, not the code that runs behind it. */
const INTENT_TEXT = /IntentDescription\(|LocalizedStringResource|@Parameter|title:|description:|phrases:|shortTitle:|categoryName:|Summary\(|TypeDisplayRepresentation|DisplayRepresentation|^\s*"/;

describe("Shortcuts and widget setting text", () => {
  it("never names an Apple product, which App Store Connect rejects", () => {
    const found: string[] = [];
    for (const root of ROOTS) {
      for (const path of swiftFiles(root)) {
        const source = readFileSync(path, "utf8");
        if (!/\bimport AppIntents\b/.test(source)) continue;
        source.split("\n").forEach((line, index) => {
          if (/^\s*\/\//.test(line) || !INTENT_TEXT.test(line)) return;
          for (const [, text] of line.matchAll(/"((?:[^"\\]|\\.)*)"/g)) {
            if (BANNED.test(text)) found.push(`${path}:${index + 1}: ${text}`);
          }
        });
      }
    }
    expect(found).toEqual([]);
  });
});

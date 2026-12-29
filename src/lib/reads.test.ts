import { describe, expect, it } from "vitest";
import * as reads from "./reads";
import { sameOrder } from "./shared-reads";

/**
 * src/lib/reads.ts is the one place a column list the apps share is written. The iPhone's
 * copy, ios/Shared/Reads.swift, and Android's, Reads.kt, are made from it here.
 *
 * When this fails after you changed reads.ts: run `npm run reads` and commit the Swift and
 * Kotlin files with your change. Never edit either by hand.
 */

const lists = (Object.entries(reads) as [string, string][]).sort(([a], [b]) => a.localeCompare(b));

/** MEETING_COLUMNS → meetingColumns. */
function swiftName(name: string): string {
  return name.toLowerCase().replace(/_([a-z0-9])/g, (_, letter: string) => letter.toUpperCase());
}

function swiftFile(): string {
  const lines = lists.map(([name, list]) => `    static let ${swiftName(name)} = "${list}"`);
  return [
    "// Made from src/lib/reads.ts by `npm run reads`. Don't edit this file by hand: change that",
    "// one and run the command. The website's tests fail when the two differ.",
    "",
    "/// What the iPhone app and the website both ask the database for, written once. What each",
    "/// list is for is said beside it in src/lib/reads.ts.",
    "enum Reads {",
    ...lines,
    "}",
    "",
  ].join("\n");
}

function kotlinFile(): string {
  const lines = lists.map(([name, list]) => `    const val ${name} = "${list}"`);
  return [
    "// Made from src/lib/reads.ts by `npm run reads`. Don't edit this file by hand: change that",
    "// one and run the command. The website's tests fail when the two differ.",
    "",
    "package live.bookworms.rules",
    "",
    "/**",
    " * What the Android app, the iPhone app and the website all ask the database for, written",
    " * once. What each list is for is said beside it in src/lib/reads.ts.",
    " */",
    "object Reads {",
    ...lines,
    "}",
    "",
  ].join("\n");
}

describe("the column lists the apps share", () => {
  it("the iPhone's copy says what reads.ts says", async () => {
    await expect(swiftFile()).toMatchFileSnapshot("../../ios/Shared/Reads.swift");
  });

  it("Android's copy says what reads.ts says", async () => {
    await expect(kotlinFile()).toMatchFileSnapshot("../../android/rules/src/main/kotlin/live/bookworms/rules/Reads.kt");
  });

  it("each list can be written as a Swift or Kotlin string and is a well-formed column list", () => {
    for (const [name, list] of lists) {
      expect(name, name).toMatch(/^[A-Z][A-Z0-9_]*$/);
      expect(list, name).toMatch(/^[a-z0-9_:!(), ]+$/);
      let depth = 0;
      for (const ch of list) {
        if (ch === "(") depth++;
        if (ch === ")") depth--;
        expect(depth, name).toBeGreaterThanOrEqual(0);
      }
      expect(depth, name).toBe(0);
    }
  });

  it("no list is here twice under two names", () => {
    const seen = new Map<string, string>();
    for (const [name, list] of lists) {
      const key = sameOrder(list);
      expect(seen.get(key), `${name} is the same list as ${seen.get(key)}`).toBeUndefined();
      seen.set(key, name);
    }
  });
});

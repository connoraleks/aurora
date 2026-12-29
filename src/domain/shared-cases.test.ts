import { existsSync, readdirSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { SHARED_CASES } from "./shared-cases";

/**
 * Writes and checks shared/cases, what the Android app's rules are tested against.
 *
 * When this fails after you changed a rule: run `npm run cases`, commit the files with your
 * change, and give Android the same rule (android/rules). Never edit the files by hand.
 */
const FOLDER = join(process.cwd(), "shared/cases");

/** One case to a line, so a change shows which question got a new answer. */
function file({ from, cases }: (typeof SHARED_CASES)[string]): string {
  return `{"from": ${JSON.stringify(from)}, "cases": [\n${cases.map((c) => `  ${JSON.stringify(c)}`).join(",\n")}\n]}\n`;
}

describe("the rules Android shares with the website", () => {
  for (const [name, shared] of Object.entries(SHARED_CASES)) {
    it(`${name}: shared/cases has the website's answers`, async () => {
      expect(existsSync(join(process.cwd(), shared.from)), shared.from).toBe(true);
      // What JSON can't hold would arrive on Android as something else.
      expect(JSON.parse(JSON.stringify(shared.cases))).toEqual(shared.cases);
      await expect(file(shared)).toMatchFileSnapshot(`../../shared/cases/${name}.json`);
    });
  }

  it("has no file that nothing here writes", () => {
    const written = Object.keys(SHARED_CASES).map((name) => `${name}.json`);
    expect(readdirSync(FOLDER).filter((name) => !written.includes(name))).toEqual([]);
  });
});

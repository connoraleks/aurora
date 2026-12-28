import { describe, expect, it } from "vitest";
import { verdict } from "./android-verdict.mjs";

describe("what a failing Android build does to a change", () => {
  it("only warns about a change to the website or iPhone app, until the Android app is public", () => {
    expect(verdict(["src/domain/progress.ts", "shared/cases/percent.json"], false)).toMatchObject({ passes: true, says: expect.stringMatching(/^::warning::/) });
  });

  it("stops a change to the Android app, or to this check", () => {
    for (const file of ["android/rules/src/main/kotlin/Percent.kt", ".github/workflows/android.yml", ".github/scripts/android-verdict.mjs"]) {
      expect(verdict(["README.md", file], false), file).toMatchObject({ passes: false, says: expect.stringMatching(/^::error::/) });
    }
  });

  it("stops every change once the Android app is public", () => {
    expect(verdict(["src/domain/progress.ts"], true)).toMatchObject({ passes: false, says: expect.stringMatching(/^::error::/) });
  });

  it("stops when it can't tell what changed", () => {
    expect(verdict([], false).passes).toBe(false);
  });
});

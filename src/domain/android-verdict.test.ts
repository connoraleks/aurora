import { existsSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { GENERATED, isPublic, verdict } from "../../scripts/android-verdict.mjs";

describe("what a failing Android build does to a change", () => {
  it("only warns about a change to the website or iPhone app, until the Android app is public", () => {
    expect(verdict(["src/domain/progress.ts", "shared/cases/percent.json"], false)).toMatchObject({ passes: true, says: expect.stringMatching(/^::warning::/) });
  });

  it("only warns when all it touches in android/ is what npm run tokens and reads write there", () => {
    const written = ["src/design/tokens.ts", "src/lib/reads.ts", ...GENERATED];
    expect(verdict(written, false).passes).toBe(true);
    expect(verdict([...written, "android/rules/src/main/kotlin/live/bookworms/rules/Percent.kt"], false).passes).toBe(false);
    for (const file of GENERATED) expect(existsSync(file), file).toBe(true);
  });

  it("reads whether Android is public from the list of features", () => {
    expect(isPublic("export const ANDROID_PUBLIC = true;")).toBe(true);
    expect(isPublic("export const ANDROID_PUBLIC: boolean = true")).toBe(true);
    expect(() => isPublic("export const ANDROID_IS_PUBLIC = true;")).toThrow("ANDROID_PUBLIC");
    expect(isPublic("// when ANDROID_PUBLIC = true, it blocks\nexport const ANDROID_PUBLIC = false;")).toBe(false);
  });

  it("stops a change to the Android app, or to this check", () => {
    for (const file of ["android/rules/src/main/kotlin/Percent.kt", ".github/workflows/android.yml", "scripts/android-verdict.mjs"]) {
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

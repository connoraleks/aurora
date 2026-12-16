import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

/**
 * Every iPhone sheet closes through `sheetClose` (ios/Aurora/Design/SheetClose.swift), so its
 * Cancel/Close/Done stays put on iOS 27 (no bar minimizing on scroll) and shows in the folded
 * Duo's side column. A hand-made close button in a sheet's toolbar skips both.
 */
const root = fileURLToPath(new URL("../../ios/Aurora", import.meta.url));

function swiftFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return name === "Debug" ? [] : swiftFiles(path);
    return name.endsWith(".swift") && name !== "SheetClose.swift" ? [path] : [];
  });
}

const handMadeClose =
  /ToolbarItem\(placement: \.(?:cancellationAction|confirmationAction)\) \{\s*Button\((?:"(?:Cancel|Close|Done|Not now)"|sent \? "Done" : "Cancel")\) \{ (?:dismiss\(\)|\w+ = (?:nil|false)) \}/g;

describe("sheet close buttons", () => {
  it("go through sheetClose", () => {
    const offenders = swiftFiles(root).flatMap((path) =>
      [...readFileSync(path, "utf8").matchAll(handMadeClose)].map(
        (m) => `${path.slice(root.length + 1)}: ${m[0].split("\n")[0]}`,
      ),
    );
    expect(offenders).toEqual([]);
  });
});

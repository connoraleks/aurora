import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

/**
 * Every iPhone sheet closes through `sheetClose` (ios/Aurora/Design/SheetClose.swift), so its
 * way out is the same round ✕ everywhere, stays put on iOS 27 (no bar minimizing on scroll) and
 * sits at the top of the folded Duo's side column. A hand-made Cancel, Close or Done in a sheet's
 * toolbar skips all three, and so does the old `placement:` argument.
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

  it("are an ✕, not a word or a back arrow", () => {
    const old = /\.sheetCloseToolbarItem\(placement:|\.sheetClose\([^)\n]*look:/g;
    const offenders = swiftFiles(root).flatMap((path) =>
      [...readFileSync(path, "utf8").matchAll(old)].map((m) => `${path.slice(root.length + 1)}: ${m[0]}`),
    );
    expect(offenders).toEqual([]);
  });
});

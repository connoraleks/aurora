import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

/**
 * An iPhone form says why a save failed with `FormErrorSection` or `FormErrorText`
 * (ios/Aurora/Design/FormError.swift), which scroll it into view. A hand-made row can sit below
 * the fold, where a failed save looks like Save did nothing.
 */
const root = fileURLToPath(new URL("../../ios/Aurora", import.meta.url));

function swiftFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return swiftFiles(path);
    return name.endsWith(".swift") && name !== "FormError.swift" ? [path] : [];
  });
}

const files = swiftFiles(root).map((path) => ({ name: path.slice(root.length + 1), text: readFileSync(path, "utf8") }));

describe("why a form's save failed", () => {
  it("is never a hand-made section", () => {
    const handMade = /Section\s*\{\s*Text\(error\)\.foregroundStyle\(Theme\.danger\)/;
    expect(files.filter((f) => handMade.test(f.text)).map((f) => f.name)).toEqual([]);
  });

  it("is scrolled to wherever it is shown", () => {
    const count = (text: string, part: RegExp) => [...text.matchAll(part)].length;
    const unpaired = files.filter(
      (f) => count(f.text, /FormError(?:Section|Text)\(/g) !== count(f.text, /\.showsFormError\(/g),
    );
    expect(unpaired.map((f) => f.name)).toEqual([]);
  });
});

import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

/**
 * A pop-up drawn over the whole page (a portal) goes on the themed layer, `themeRoot()` in
 * src/components/ui/theme-root.ts, never on <body>: your theme's colors are set inside <body>,
 * so a menu put on <body> itself came out near-black with the app's own accent on a themed page.
 */
const root = fileURLToPath(new URL("..", import.meta.url));

function sources(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sources(path);
    return /\.tsx?$/.test(name) && !/\.test\.tsx?$/.test(name) ? [path] : [];
  });
}

describe("pop-ups drawn over the page", () => {
  it("go on the themed layer, not on <body>", () => {
    const offenders = sources(root)
      .filter((path) => {
        const text = readFileSync(path, "utf8");
        return text.includes("createPortal(") && text.includes("document.body");
      })
      .map((path) => path.slice(root.length));
    expect(offenders).toEqual([]);
  });

  it("have a themed layer to go on: the app's root and a profile's", () => {
    for (const file of ["app/(app)/layout.tsx", "app/(app)/people/[username]/page.tsx"]) {
      expect(readFileSync(join(root, file), "utf8"), file).toContain("data-theme-root");
    }
  });
});

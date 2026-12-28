import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

/**
 * On iPhone every page on a tab is opened by a value: `NavigationLink(value: SomeRoute(…))`, with
 * its page in `socialDestinations` or the tab's own list. A page pushed directly
 * (`NavigationLink { … }`) isn't on the tab's path, so a page opened from it goes under it instead
 * of over it: a book tapped on a series left you on the series, and Back then showed the book
 * (2026-12-28). It also keeps the tab from reopening where you were.
 */
const root = fileURLToPath(new URL("../../ios/Aurora", import.meta.url));

/** How many each file may hold, and why it does no harm there. */
const DIRECT: Record<string, { count: number; why: string }> = {
  "Friends/ProfileSpaceViews.swift": { count: 1, why: "the genre list in Customize your page, which leads nowhere further" },
  "Library/PlacesView.swift": { count: 2, why: "Settings and Book files, sheets with a stack of their own" },
  "Settings/AcknowledgementsView.swift": { count: 1, why: "Settings, a sheet with a stack of its own" },
  "Settings/SettingsView.swift": { count: 7, why: "Settings, a sheet with a stack of its own" },
  "Shelf/BookPageSections.swift": { count: 1, why: "a book's Chapters, which lead nowhere further" },
  "Shelf/LogProgressSheet.swift": { count: 1, why: "the log sheet, with a stack of its own" },
  "Stats/StatsView.swift": { count: 1, why: "Saved words, which lead nowhere further" },
};

function swiftFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return name === "Debug" ? [] : swiftFiles(path);
    return name.endsWith(".swift") ? [path] : [];
  });
}

/** Links that carry their page with them instead of a value. */
function directLinks(source: string): number {
  const code = source
    .split("\n")
    .filter((line) => !line.trim().startsWith("//"))
    .join("\n");
  return [...code.matchAll(/\bNavigationLink\s*(\{|\(\s*destination:|\("[^"\n]*"\)\s*\{)/g)].length;
}

describe("pages on an iPhone tab", () => {
  it("are opened by a value, apart from the few that do no harm", () => {
    const found: Record<string, number> = {};
    for (const path of swiftFiles(root)) {
      const count = directLinks(readFileSync(path, "utf8"));
      if (count > 0) found[path.slice(root.length + 1)] = count;
    }
    expect(found).toEqual(Object.fromEntries(Object.entries(DIRECT).map(([file, { count }]) => [file, count])));
  });

  it("knows a direct link when it sees one", () => {
    expect(directLinks("NavigationLink { Page() } label: { Text(name) }")).toBe(1);
    expect(directLinks('NavigationLink("Widgets") { WidgetsPage() }')).toBe(1);
    expect(directLinks("NavigationLink(value: BookRoute(bookId: id)) { Text(name) }")).toBe(0);
    expect(directLinks('NavigationLink("See all", value: PhoneBooksRoute())')).toBe(0);
  });
});

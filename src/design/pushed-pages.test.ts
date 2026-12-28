import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

/**
 * On iPhone every page on a tab is opened by a value: `NavigationLink(value: SomeRoute(…))`, with
 * its page in `socialDestinations` or the tab's own list. A page pushed directly
 * (`NavigationLink { … }`) isn't on the tab's path, so a page opened from it goes under it instead
 * of over it: a book tapped on a series left you on the series, and Back then showed the book
 * (2026-12-28). It also keeps the tab from reopening where you were. A page opened from code has the
 * same trouble with `navigationDestination(item:)`; `.opensPage($route)` (OpensPage.swift) puts it on
 * the path.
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

/** The same for pages opened from code. */
const FROM_CODE: Record<string, { count: number; why: string }> = {
  "Clubs/ShareBookSheet.swift": { count: 1, why: "the sheet's second step, in a stack of its own" },
  "Reader/ReadAlong/ReadAlongViews.swift": { count: 1, why: "how sharing works, in a sheet with a stack of its own" },
};

function swiftFiles(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return name === "Debug" ? [] : swiftFiles(path);
    return name.endsWith(".swift") ? [path] : [];
  });
}

function withoutComments(source: string): string {
  return source
    .split("\n")
    .filter((line) => !line.trim().startsWith("//"))
    .join("\n");
}

/** Pages opened by setting an item or a switch, off the path. */
function openedFromCode(source: string): number {
  return [...withoutComments(source).matchAll(/\.navigationDestination\(\s*(item|isPresented):/g)].length;
}

/** Links that carry their page with them instead of a value. */
function directLinks(source: string): number {
  return [...withoutComments(source).matchAll(/\bNavigationLink\s*(\{|\(\s*destination:|\("[^"\n]*"\)\s*\{)/g)].length;
}

function perFile(count: (source: string) => number): Record<string, number> {
  const found = swiftFiles(root).map((path) => [path.slice(root.length + 1), count(readFileSync(path, "utf8"))] as const);
  return Object.fromEntries(found.filter(([, n]) => n > 0));
}

function allowed(list: Record<string, { count: number }>): Record<string, number> {
  return Object.fromEntries(Object.entries(list).map(([file, { count }]) => [file, count]));
}

describe("pages on an iPhone tab", () => {
  it("are opened by a value, apart from the few that do no harm", () => {
    expect(perFile(directLinks)).toEqual(allowed(DIRECT));
  });

  it("go on the path when they're opened from code too", () => {
    expect(perFile(openedFromCode)).toEqual(allowed(FROM_CODE));
  });

  it("have a path to go on in every stack that shows them", () => {
    const without = swiftFiles(root).filter((path) => {
      const source = withoutComments(readFileSync(path, "utf8"));
      return source.includes(".socialDestinations(api:") && !source.includes("PageStack {") && !source.includes(".popsToRoot(on:");
    });
    expect(without).toEqual([]);
  });

  it("knows a direct link when it sees one", () => {
    expect(directLinks("NavigationLink { Page() } label: { Text(name) }")).toBe(1);
    expect(directLinks('NavigationLink("Widgets") { WidgetsPage() }')).toBe(1);
    expect(directLinks("NavigationLink(value: BookRoute(bookId: id)) { Text(name) }")).toBe(0);
    expect(directLinks('NavigationLink("See all", value: PhoneBooksRoute())')).toBe(0);
    expect(openedFromCode(".navigationDestination(item: $opened) { Page($0) }")).toBe(1);
    expect(openedFromCode(".navigationDestination(for: BookRoute.self) { Page($0) }")).toBe(0);
  });
});

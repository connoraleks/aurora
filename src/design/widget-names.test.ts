import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

/**
 * The iPhone widgets offer the same backgrounds in four lists (Continue reading and Book and
 * stats, the Bookshelf, the Cover, Today's rings and Reading goal). iOS reads the names out of the source when it builds, so they
 * can't come from one constant; this keeps the same background under the same name in Edit Widget.
 */
const source = (name: string) => readFileSync(fileURLToPath(new URL(`../../ios/AuroraWidgets/${name}`, import.meta.url)), "utf8");

/** The names an AppEnum shows, by case. */
function names(file: string, type: string): Record<string, string> {
  const list = source(file).match(new RegExp(`\\[${type}: DisplayRepresentation\\] = \\[([\\s\\S]*?)\\n    \\]`))?.[1];
  expect(list, `${type} in ${file}`).toBeTruthy();
  return Object.fromEntries([...list!.matchAll(/\.(\w+): "([^"]+)"/g)].map(([, key, name]) => [key, name]));
}

describe("widget backgrounds", () => {
  const backdrop = names("WidgetStyle.swift", "WidgetBackdrop");
  const shelf = names("ShelfWidgetSettings.swift", "ShelfBackground");
  const cover = names("Timeline.swift", "CoverColors");
  const stats = names("TodayRingsWidget.swift", "StatsBackground");

  it("have the same names on Continue reading, Book and stats, and the Bookshelf", () => {
    expect(Object.keys(backdrop).sort()).toEqual(["clear", "cover", "night", "softCover", "theme"]);
    expect(backdrop).toEqual({ clear: shelf.smoked, night: shelf.night, softCover: shelf.softCover, cover: shelf.cover, theme: shelf.theme });
  });

  it("have the same names on the Cover", () => {
    expect(cover).toEqual({ theme: backdrop.theme, cover: backdrop.cover });
  });

  it("have the same names on Today's rings and Reading goal", () => {
    expect(stats).toEqual({ black: shelf.black, clear: backdrop.clear, night: backdrop.night, theme: backdrop.theme });
  });

  it("offer your theme once on the Bookshelf, and still draw widgets saved with the choice that was removed", () => {
    expect(Object.values(shelf).filter((name) => name.startsWith("My app theme"))).toEqual(["My app theme's accent", "My app theme"]);
    expect(source("ShelfWidgetSettings.swift")).toContain('rawValue == "themeMain" ? .theme : nil');
  });
});

import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { BACKDROP_STYLES, backdropScale, DEFAULT_SETTINGS, LABELS, parseGenres, preferredProgressMode } from "./settings";
import { normalizeSettings } from "./settings-schema";

describe("parseGenres", () => {
  it("trims, capitalises, de-duplicates and caps", () => {
    expect(parseGenres("fantasy,  Sci-fi , ,Fantasy\nmystery")).toEqual(["Fantasy", "Sci-fi", "Mystery"]);
    expect(parseGenres(Array.from({ length: 20 }, (_, i) => `g${i}`))).toHaveLength(12);
    expect(parseGenres("x".repeat(50))[0]).toHaveLength(32);
  });
});

describe("normalizeSettings", () => {
  it("fills defaults and ignores bad values", () => {
    expect(normalizeSettings(null)).toEqual(DEFAULT_SETTINGS);
    expect(normalizeSettings({ theme: "paper" }).theme).toBe("paper");
    expect(normalizeSettings({ theme: "neon" })).toEqual(DEFAULT_SETTINGS);
    // "Picked for you" is on unless the reader switched it off.
    expect(DEFAULT_SETTINGS.weekly_picks).toBe(true);
    expect(normalizeSettings({ weekly_picks: false }).weekly_picks).toBe(false);
    // Icons are standard unless the reader picked large.
    expect(DEFAULT_SETTINGS.icon_size).toBe("standard");
    expect(normalizeSettings({ icon_size: "large" }).icon_size).toBe("large");
    expect(normalizeSettings({ icon_size: "huge" }).icon_size).toBe("standard");
  });
});

describe("backdropScale", () => {
  it("is zero for plain and scales with intensity", () => {
    expect(backdropScale({ backdrop_style: "plain", backdrop_intensity: 100 })).toBe(0);
    expect(backdropScale({ backdrop_style: "cover", backdrop_intensity: 50 })).toBe(0.5);
  });
});

describe("preferredProgressMode", () => {
  it("uses time for audiobooks and the reader's unit otherwise", () => {
    expect(preferredProgressMode("audiobook", "page")).toBe("left");
    expect(preferredProgressMode("ebook", "page")).toBe("page");
    expect(preferredProgressMode(null, "percent")).toBe("percent");
  });
});

describe("background style hints", () => {
  it("say the same thing on the iPhone (SettingsView.backdropHint)", () => {
    const swift = readFileSync(join(__dirname, "../../ios/Aurora/Settings/SettingsView.swift"), "utf8");
    for (const style of BACKDROP_STYLES) {
      expect(swift).toContain(JSON.stringify(LABELS.backdrop_style_hint[style]));
    }
  });
});

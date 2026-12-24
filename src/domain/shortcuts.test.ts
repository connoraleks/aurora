import { describe, expect, it } from "vitest";
import { SHORTCUTS, isShortcut, shortcutTarget } from "./shortcuts";

describe("shortcutTarget", () => {
  it("opens the book you're reading now", () => {
    expect(shortcutTarget("log", "b1")).toBe("/books/b1#log");
    expect(shortcutTarget("continue", "b1")).toBe("/books/b1");
    expect(shortcutTarget("timer", "b1")).toBe("/books/b1?timer=start#log");
  });

  it("opens Home when nothing is being read", () => {
    expect(shortcutTarget("log", null)).toBe("/home");
    expect(shortcutTarget("continue", null)).toBe("/home");
    expect(shortcutTarget("timer", null)).toBe("/home");
  });

  it("Search needs no book", () => {
    expect(shortcutTarget("search", null)).toBe("/search");
    expect(shortcutTarget("search", "b1")).toBe("/search");
  });
});

describe("SHORTCUTS", () => {
  it("are the same four, in the same order, as the iPhone app's icon", () => {
    expect(SHORTCUTS.map((s) => s.name)).toEqual(["Log progress", "Continue reading", "Search", "Start timer"]);
  });

  it("knows its own ids", () => {
    expect(isShortcut("log")).toBe(true);
    expect(isShortcut("nope")).toBe(false);
  });
});

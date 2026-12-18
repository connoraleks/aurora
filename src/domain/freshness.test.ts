import { describe, expect, it } from "vitest";
import { SOCIAL_RELOAD_GAP_MS, countRose, needsReload } from "./freshness";

describe("social freshness", () => {
  it("loads when it never has", () => {
    expect(needsReload(null, 1_000)).toBe(true);
    expect(needsReload(undefined, 1_000)).toBe(true);
  });

  it("skips a reload moments after the last one, and reloads after the gap", () => {
    const last = 50_000;
    expect(needsReload(last, last + 1_000)).toBe(false);
    expect(needsReload(last, last + SOCIAL_RELOAD_GAP_MS - 1)).toBe(false);
    expect(needsReload(last, last + SOCIAL_RELOAD_GAP_MS)).toBe(true);
    expect(needsReload(last, last + 60 * 60_000)).toBe(true);
  });

  it("matches the iPhone app's 10 second gap", () => {
    expect(SOCIAL_RELOAD_GAP_MS).toBe(10_000);
  });

  it("reloads when a count rises, not when it's read or first known", () => {
    expect(countRose(0, 1)).toBe(true);
    expect(countRose(2, 3)).toBe(true);
    expect(countRose(3, 0)).toBe(false);
    expect(countRose(1, 1)).toBe(false);
    expect(countRose(null, 4)).toBe(false);
  });
});

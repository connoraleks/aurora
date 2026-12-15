import { describe, expect, it } from "vitest";
import { nextMenuIndex } from "./use-menu-keys";

describe("menu arrow keys", () => {
  it("move down and up, wrapping at the ends", () => {
    expect(nextMenuIndex("ArrowDown", 0, 3)).toBe(1);
    expect(nextMenuIndex("ArrowDown", 2, 3)).toBe(0);
    expect(nextMenuIndex("ArrowUp", 0, 3)).toBe(2);
    expect(nextMenuIndex("ArrowUp", 2, 3)).toBe(1);
  });

  it("start from the first or last item when focus is not on one", () => {
    expect(nextMenuIndex("ArrowDown", -1, 3)).toBe(0);
    expect(nextMenuIndex("ArrowUp", -1, 3)).toBe(2);
  });

  it("jump to the ends with Home and End", () => {
    expect(nextMenuIndex("Home", 2, 4)).toBe(0);
    expect(nextMenuIndex("End", 0, 4)).toBe(3);
  });

  it("leave other keys and empty menus alone", () => {
    expect(nextMenuIndex("Tab", 1, 3)).toBeNull();
    expect(nextMenuIndex("Enter", 1, 3)).toBeNull();
    expect(nextMenuIndex("ArrowDown", -1, 0)).toBeNull();
  });
});

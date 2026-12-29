import { describe, expect, it } from "vitest";
import { pulled, swipeKind } from "./swipe-times";

describe("swiping a chat left for its times", () => {
  it("waits for the finger to choose, and leaves up and down to scrolling", () => {
    expect(swipeKind(-4, 3)).toBeNull();
    expect(swipeKind(-20, 5)).toBe("times");
    expect(swipeKind(-20, 18)).toBe("scroll");
    expect(swipeKind(3, 30)).toBe("scroll");
    // To the right is the browser's way back.
    expect(swipeKind(30, 0)).toBe("scroll");
  });

  it("brings the times in with the finger, and no further than all the way", () => {
    expect(pulled(-10)).toBe(0);
    expect(pulled(-38)).toBe(0.5);
    expect(pulled(-400)).toBe(1);
    expect(pulled(50)).toBe(0);
  });
});

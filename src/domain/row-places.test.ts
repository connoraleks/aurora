import { describe, expect, it } from "vitest";
import { makesRoom, moveItem, placeAt, reach } from "./row-places";

// The same rows as testAHeldRowGoesWhereItIsOverHalfOfTheNext in ios/AuroraTests/SharedShelfTests.swift.
const tall = [60, 140, 80, 60];

describe("a row held by hand", () => {
  it("goes past a neighbor once over half of it", () => {
    expect([0, 69, 71, 181, 900].map((moved) => placeAt(0, moved, tall))).toEqual([0, 0, 1, 2, 3]);
    expect([-71, -171, -900].map((moved) => placeAt(2, moved, tall))).toEqual([1, 0, 0]);
    expect(placeAt(3, 40, tall)).toBe(3);
    expect(placeAt(0, 50, [60])).toBe(0);
  });

  it("can go to the first place and the last", () => {
    expect(reach(2, tall)).toEqual({ up: 200, down: 60 });
  });

  it("is given room by the ones it passes", () => {
    expect(tall.map((_, i) => makesRoom(i, 0, 2, 60))).toEqual([0, -60, -60, 0]);
    expect(tall.map((_, i) => makesRoom(i, 3, 1, 60))).toEqual([0, 60, 60, 0]);
  });

  it("leaves the list in its new order, or as it was", () => {
    expect(moveItem(["a", "b", "c"], 2, 0)).toEqual(["c", "a", "b"]);
    expect(moveItem(["a", "b", "c"], 0, 1)).toEqual(["b", "a", "c"]);
    expect(moveItem(["a", "b"], 0, 5)).toEqual(["a", "b"]);
    expect(moveItem(["a", "b"], -1, 0)).toEqual(["a", "b"]);
  });
});

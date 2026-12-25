import { describe, expect, it } from "vitest";
import { describeSeries, pickSeries, titleSpellings } from "./hardcover";

describe("Hardcover series", () => {
  it("picks a series", () => {
    expect(pickSeries([])).toBeNull();
    expect(pickSeries([{ position: null, series: { id: 1, name: "X", slug: null, books_count: 2, primary_books_count: null } }])?.series?.name).toBe("X");
  });

  it("asks for a title the ways it may be written", () => {
    expect(titleSpellings("The Butcher’s Masquerade")).toEqual(["The Butcher’s Masquerade", "The Butcher's Masquerade"]);
    expect(titleSpellings("Words of Radiance (The Stormlight Archive, #2)")).toEqual(["Words of Radiance (The Stormlight Archive, #2)", "Words of Radiance"]);
    expect(titleSpellings("(500)")).toEqual(["(500)"]);
  });
});

describe("series label", () => {
  it("describes a book's place", () => {
    expect(describeSeries({ series_name: "Sherlock Holmes", series_position: "3.00", series_count: 9 })).toBe("Book 3 of 9 in Sherlock Holmes");
    expect(describeSeries({ series_name: "Discworld", series_position: 2.5, series_count: 41 })).toBe("Book 2.5 in Discworld");
    expect(describeSeries({ series_name: "Discworld", series_position: null, series_count: 41 })).toBe("Part of Discworld");
    expect(describeSeries({ series_name: null, series_position: 1, series_count: 2 })).toBeNull();
  });
});

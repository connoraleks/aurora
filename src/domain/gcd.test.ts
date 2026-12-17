import { describe, expect, it } from "vitest";
import { collectsLabel } from "@/domain/comics";
import { gcdIssueNumber, gcdOriginName, isbnLookups, parseGcdReprintOrigins, pickGcdIssue, sameIssueNumber } from "@/domain/gcd";

describe("isbnLookups", () => {
  it("tries the ISBN as printed: hyphenated, with the ISBN-10 after it, then the ISBN-10 alone", () => {
    expect(isbnLookups({ isbn13: "9781607066019", isbn13h: "978-1-60706-601-9", isbn10h: "1-60706-601-7" })).toEqual([
      "978-1-60706-601-9",
      "978-1-60706-601-9; 1-60706-601-7",
      "1-60706-601-7",
    ]);
  });

  it("has only the one form for a 979 ISBN, and the digits when it can't be hyphenated", () => {
    expect(isbnLookups({ isbn13: "9798888880001", isbn13h: "979-8-88888-000-1", isbn10h: null })).toEqual(["979-8-88888-000-1"]);
    expect(isbnLookups({ isbn13: "9790000000001", isbn13h: null, isbn10h: null })).toEqual(["9790000000001"]);
  });
});

describe("pickGcdIssue", () => {
  it("prefers the main edition over a variant", () => {
    expect(pickGcdIssue({ results: [{ id: 9, variant_of: 5 }, { id: 5, variant_of: null }] })).toBe("5");
    expect(pickGcdIssue({ results: [{ id: 9, variant_of: 5 }] })).toBe("9");
    expect(pickGcdIssue({ results: [] })).toBeNull();
    expect(pickGcdIssue(null)).toBeNull();
  });
});

describe("gcdIssueNumber", () => {
  it("reads the number from GCD's descriptor", () => {
    expect(gcdIssueNumber("5")).toBe("5");
    expect(gcdIssueNumber("v2#3")).toBe("3");
    expect(gcdIssueNumber("[v2]#12")).toBe("12");
    expect(gcdIssueNumber("1 - The Fall")).toBe("1");
    expect(gcdIssueNumber("[nn]")).toBeNull();
    expect(gcdIssueNumber("")).toBeNull();
    expect(gcdIssueNumber(7)).toBeNull();
  });
});

describe("parseGcdReprintOrigins", () => {
  const row = (id: number, series: string, descriptor: string) => ({
    origin_issue: { id, series_name: series, descriptor },
    target_issue: { id: 100, series_name: "World War Hulk", descriptor: "[nn]" },
  });

  it("lists each reprinted issue once, in order, and turns them into the collects line", () => {
    const origins = parseGcdReprintOrigins(
      {
        results: [
          row(1, "World War Hulk", "1"),
          row(1, "World War Hulk", "1"),
          row(2, "World War Hulk", "2"),
          row(3, "World War Hulk", "3"),
          row(4, "World War Hulk", "4"),
          row(5, "World War Hulk", "5"),
          row(100, "World War Hulk", "[nn]"),
          { origin_issue: { id: "x", series_name: "Bad" } },
        ],
      },
      "100",
    );
    expect(origins).toHaveLength(5);
    expect(origins[0]).toEqual({ gcdId: "1", seriesName: "World War Hulk", number: "1" });
    expect(collectsLabel(origins.map(gcdOriginName))).toBe("World War Hulk #1–5");
  });

  it("names a one-shot by its series alone", () => {
    expect(gcdOriginName({ gcdId: "1", seriesName: "World War Hulk Prologue: World Breaker", number: null })).toBe(
      "World War Hulk Prologue: World Breaker",
    );
  });
});

describe("sameIssueNumber", () => {
  it("ignores leading zeros and case", () => {
    expect(sameIssueNumber("001", "1")).toBe(true);
    expect(sameIssueNumber("1.MU", "1.mu")).toBe(true);
    expect(sameIssueNumber("10", "1")).toBe(false);
    expect(sameIssueNumber("0", "0")).toBe(true);
  });
});

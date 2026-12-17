import { describe, expect, it } from "vitest";
import { collectsLabel } from "@/domain/comics";
import { gcdIssueNumber, gcdOriginName, isbnLookups, parseGcdReprintOrigins, pickGcdIssue, sameIssueNumber } from "@/domain/gcd";

describe("isbnLookups", () => {
  it("tries the ISBN as printed first, then plain, both ISBNs, the ISBN-10, and the barcode", () => {
    expect(isbnLookups({ isbn13: "9780785131236", isbn13h: "978-0-7851-3123-6", isbn10h: "0-7851-3123-X" })).toEqual([
      { field: "isbn", value: "978-0-7851-3123-6" },
      { field: "isbn", value: "9780785131236" },
      { field: "isbn", value: "978-0-7851-3123-6; 0-7851-3123-X" },
      { field: "isbn", value: "0-7851-3123-X; 978-0-7851-3123-6" },
      { field: "isbn", value: "0-7851-3123-X" },
      { field: "barcode", value: "9780785131236" },
    ]);
  });

  it("skips the ISBN-10 forms for a 979 ISBN", () => {
    expect(isbnLookups({ isbn13: "9798888880001", isbn13h: "979-8-88888-000-1", isbn10h: null }).map((l) => l.value)).toEqual([
      "979-8-88888-000-1",
      "9798888880001",
      "9798888880001",
    ]);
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

import { describe, expect, it } from "vitest";
import { CSV_LIMITS, CsvTooLargeError, csvRecords } from "./csv";

describe("csvRecords", () => {
  it("keys rows by the header", () => {
    expect(csvRecords("Title,Author\nDune,Frank Herbert\n")).toEqual({
      headers: ["Title", "Author"],
      records: [{ Title: "Dune", Author: "Frank Herbert" }],
    });
  });

  it("refuses files far bigger than any export", () => {
    expect(() => csvRecords(",".repeat(CSV_LIMITS.columns) + "\nx")).toThrow(CsvTooLargeError);
    expect(() => csvRecords("Title\n" + "x\n".repeat(CSV_LIMITS.rows + 1))).toThrow(CsvTooLargeError);
  });

  it("cuts very long cells", () => {
    const { records } = csvRecords(`Title\n${"a".repeat(CSV_LIMITS.cell + 50)}`);
    expect(records[0].Title).toHaveLength(CSV_LIMITS.cell);
  });
});

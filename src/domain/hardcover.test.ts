import { describe, expect, it } from "vitest";
import { booksOut, describeSeries, pickSeries, titleSpellings } from "./hardcover";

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

describe("how many books of a series are out", () => {
  const today = "2026-12-27";
  type Date = string | number | null;
  const series = (total: number | null, ...books: [number | null, Date][]) => ({
    id: 1,
    books_count: 40,
    primary_books_count: total,
    book_series: books.map(([position, date]) => ({
      position,
      book: { release_date: typeof date === "string" ? date : null, release_year: typeof date === "number" ? date : null },
    })),
  });

  it("leaves off announced books, with a date to come or none yet", () => {
    expect(booksOut(series(9, [7, "2024-11-11"], [8, "2026-05-12"], [9, "2027-06-01"]), today)).toBe(8);
    expect(booksOut(series(10, [5, "2024-12-06"], [6, null], [7, null], [8, 2031], [9, null], [10, null]), today)).toBe(5);
    expect(booksOut(series(9, [8, "2026-05-12"], [9, "2027-06-01"]), "2027-06-01")).toBe(9);
  });

  it("keeps the catalog's number otherwise", () => {
    // A gap in the dates, a number that already left the announced book out, a prequel, no places at all.
    expect(booksOut(series(3, [1, 1954], [2, null], [3, 1955]), today)).toBe(3);
    expect(booksOut(series(8, [8, "2026-05-12"], [9, null]), today)).toBe(8);
    expect(booksOut(series(4, [0, 1937], [1, 1954], [2, 1954], [3, 1955], [3.5, null]), today)).toBe(4);
    expect(booksOut(series(13, [null, 1953]), today)).toBe(13);
    expect(booksOut(series(3, [1, null], [2, null]), today)).toBe(3);
    expect(booksOut(series(7, [9, 2001]), today)).toBe(7);
  });

  it("counts a place once any edition of it is out", () => {
    expect(booksOut(series(2, [1, 2020], [2, 2027], [2, 2026]), today)).toBe(2);
    expect(booksOut({ ...series(null), book_series: null }, today)).toBe(40);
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

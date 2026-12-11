import { describe, expect, it } from "vitest";
import { describeSeries, pickSeries, toImportArgs, toTenPointRating, type HardcoverUserBook } from "./hardcover";

const base: HardcoverUserBook = {
  id: 42,
  status_id: 3,
  rating: 4.5,
  first_started_reading_date: "2024-03-10",
  last_read_date: "2024-02-01",
  edition: { isbn_13: "978-0-14-043908-3", pages: 120 },
  book: {
    id: 7,
    title: " A Study in Scarlet ",
    pages: 108,
    release_year: 1887,
    image: { url: "https://assets.hardcover.app/edition/1/content.jpeg" },
    contributions: [{ author: { name: "Arthur Conan Doyle" } }, { author: { name: "Arthur Conan Doyle" } }, { author: null }],
    book_series: [
      { position: 12, featured: false, series: { id: 1, name: "Omnibus", slug: "omnibus", books_count: 40, primary_books_count: null } },
      { position: 1, featured: true, series: { id: 2, name: "Sherlock Holmes", slug: "sherlock-holmes", books_count: 60, primary_books_count: 9 } },
    ],
  },
};

describe("Hardcover import mapping", () => {
  it("maps a finished book with its featured series", () => {
    expect(toImportArgs(base)).toEqual({
      p_hardcover_id: "7",
      p_title: "A Study in Scarlet",
      p_authors: ["Arthur Conan Doyle"],
      p_cover_url: "https://assets.hardcover.app/edition/1/content.jpeg",
      p_page_count: 120,
      p_isbn13: "9780140439083",
      p_published_year: 1887,
      p_series_id: "2",
      p_series_name: "Sherlock Holmes",
      p_series_slug: "sherlock-holmes",
      p_series_position: 1,
      p_series_count: 9,
      p_status: "finished",
      p_rating: 9,
      p_started_on: null, // started after the finish date: dropped
      p_finished_on: "2024-02-01",
      p_user_book_id: "42",
    });
  });

  it("skips ignored entries and books without a title; paused counts as reading", () => {
    expect(toImportArgs({ ...base, status_id: 6 })).toBeNull();
    expect(toImportArgs({ ...base, book: null })).toBeNull();
    expect(toImportArgs({ ...base, status_id: 4 })?.p_status).toBe("reading");
    expect(toImportArgs({ ...base, status_id: 1 })?.p_finished_on).toBeNull();
  });

  it("converts half-star ratings", () => {
    expect(toTenPointRating(0.5)).toBe(1);
    expect(toTenPointRating(3)).toBe(6);
    expect(toTenPointRating(0)).toBeNull();
    expect(toTenPointRating(null)).toBeNull();
  });

  it("picks a series", () => {
    expect(pickSeries([])).toBeNull();
    expect(pickSeries([{ position: null, series: { id: 1, name: "X", slug: null, books_count: 2, primary_books_count: null } }])?.series?.name).toBe("X");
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

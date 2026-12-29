import { describe, expect, it } from "vitest";
import { BANNER_MAX, bannerBooks, favoriteStacks, headerNumbers, type ShelvedBook } from "./favorite-books";
import { withTitleSeries } from "./series-shelf";

// The same cases as ios/AuroraTests/FavoriteBooksTests.swift.
const book = (id: string, over: Partial<Omit<ShelvedBook, "book">> & { author?: string; series?: [string, number]; cover?: string | null } = {}): ShelvedBook => ({
  id: `e-${id}`,
  status: over.status ?? "finished",
  rating: over.rating ?? null,
  updated_at: over.updated_at ?? "2026-12-01T00:00:00Z",
  book: {
    id,
    title: id,
    authors: [over.author ?? "Stephen King"],
    cover_url: over.cover === undefined ? `https://covers.test/${id}.jpg` : over.cover,
    series_name: over.series?.[0] ?? null,
    series_position: over.series?.[1] ?? null,
  },
});
const ids = (books: { id: string }[]) => books.map((b) => b.id);

describe("favoriteStacks", () => {
  it("stacks an author's books, best first, and counts the ones read", () => {
    const shelf = [
      book("Cell", { rating: 4 }),
      book("It", { rating: 10 }),
      book("Holly", { status: "want_to_read" }),
      book("Misery", { status: "reading" }),
      book("Carrie", { rating: 8 }),
      book("Dune", { author: "Frank Herbert", rating: 10 }),
    ];
    const { authors } = favoriteStacks({ authors: ["stephen king"], series: [] }, shelf);
    expect(authors).toHaveLength(1);
    expect(ids(authors[0].books)).toEqual(["It", "Carrie", "Cell", "Misery"]);
    expect(authors[0]).toMatchObject({ name: "stephen king", detail: "3 read" });
  });

  it("puts a book without a cover behind the ones with one, and says how many when none is read", () => {
    const shelf = [book("It", { cover: null, status: "want_to_read" }), book("Cujo", { status: "want_to_read" })];
    const { authors } = favoriteStacks({ authors: ["Stephen King"], series: [] }, shelf);
    expect(ids(authors[0].books)).toEqual(["Cujo", "It"]);
    expect(authors[0].detail).toBe("2 books");
  });

  it("shows a series in reading order with how much of it is in the library", () => {
    const shelf = [
      book("Death's End", { series: ["The Three-Body Problem", 3], status: "want_to_read" }),
      book("The Dark Forest", { series: ["The Three-Body Problem", 2] }),
      book("The Three-Body Problem", { series: ["The Three-Body Problem", 1] }),
    ];
    const { series } = favoriteStacks({ authors: [], series: ["Three-Body Problem"] }, shelf);
    expect(ids(series[0].books)).toEqual(["The Three-Body Problem", "The Dark Forest", "Death's End"]);
    expect(series[0].detail).toBe("3 in library");
  });

  it("finds a series the catalog has two names for by either", () => {
    const shelf = withTitleSeries([
      book("The Dark Forest", { series: ["The Three-Body Problem", 2] }),
      book("The Three-Body Problem", { series: ["Remembrance of Earth's Past", 1] }),
      book("The Redemption of Time", { author: "Baoshu", series: ["Remembrance of Earth's Past", 4] }),
    ]);
    const { series } = favoriteStacks({ authors: [], series: ["The Three-Body Problem", "Remembrance of Earth's Past"] }, shelf);
    expect(series.map((s) => [s.key, s.detail])).toEqual([
      ["threebodyproblem", "3 in library"],
      ["threebodyproblem", "3 in library"],
    ]);
    expect(ids(series[0].books)).toEqual(["The Three-Body Problem", "The Dark Forest", "The Redemption of Time"]);
  });

  it("keeps a favorite with no book on the shelf as a name", () => {
    expect(favoriteStacks({ authors: ["Ursula K. Le Guin"], series: ["Earthsea"] }, [])).toEqual({
      authors: [],
      series: [],
      otherAuthors: ["Ursula K. Le Guin"],
      otherSeries: ["Earthsea"],
    });
  });
});

describe("bannerBooks", () => {
  const top = (id: string) => ({ id, title: id, authors: [], cover_url: `https://covers.test/${id}.jpg` });

  it("starts with the Top 8, then favorites taking turns, then the best rated", () => {
    const shelf = [
      book("It", { rating: 10 }),
      book("Carrie", { rating: 8 }),
      book("1984", { author: "George Orwell", rating: 9 }),
      book("Emma", { author: "Jane Austen", rating: 6 }),
      book("Persuasion", { author: "Jane Austen", rating: 7 }),
      book("Later", { author: "Someone", status: "want_to_read", rating: null }),
    ];
    expect(ids(bannerBooks([top("Dune"), top("It")], { authors: ["Stephen King", "George Orwell"], series: [] }, shelf))).toEqual([
      "Dune",
      "It",
      "1984",
      "Carrie",
      "Persuasion",
      "Emma",
    ]);
  });

  it("is empty with less than a row, skips books without a cover and stops at its limit", () => {
    const some = (n: number) => Array.from({ length: n }, (_, i) => book(`b${i}`));
    expect(bannerBooks([], { authors: [], series: [] }, some(4))).toEqual([]);
    expect(bannerBooks([], { authors: [], series: [] }, [...some(4), book("bare", { cover: null })])).toEqual([]);
    expect(bannerBooks([], { authors: [], series: [] }, some(30))).toHaveLength(BANNER_MAX);
  });
});

describe("headerNumbers", () => {
  it("leaves out zeros, and everything for someone who can't see the reading", () => {
    const shelf = [{ status: "reading" }, { status: "reading" }, { status: "finished" }];
    expect(headerNumbers({ books_all_time: 57, books_this_year: 22 }, shelf, 15)).toEqual([
      { value: 57, label: "books read", opens: "books" },
      { value: 22, label: "this year", opens: "year" },
      { value: 2, label: "reading now", opens: "reading" },
      { value: 15, label: "trophies", opens: "trophies" },
    ]);
    expect(headerNumbers({ books_all_time: 1, books_this_year: 0 }, [], 1)).toEqual([
      { value: 1, label: "book read", opens: "books" },
      { value: 1, label: "trophy", opens: "trophies" },
    ]);
    expect(headerNumbers(null, shelf, 15)).toEqual([]);
  });

  it("has no list of this year's books for a reader who hides when they read", () => {
    expect(headerNumbers({ books_all_time: 3, books_this_year: 2 }, [], 0, false).map((n) => n.opens)).toEqual(["books", null]);
  });
});

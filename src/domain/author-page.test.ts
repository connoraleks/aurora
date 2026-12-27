import { describe, expect, it } from "vitest";
import type { AuthorBook } from "./author-catalog";
import { authorLife, authorSpace, placeInSeries, readInSeries, seriesTileLabel, sortTiles, tileSpoken, upNextLine, type AuthorShelfEntry } from "./author-page";

// The same made-up author as ios/AuroraTests/AuthorPageTests.swift.
const own = (title: string, status: string, more: Partial<AuthorShelfEntry> = {}, series?: [string, number | null, number?]): AuthorShelfEntry => ({
  id: `e-${title}`,
  status,
  updated_at: "2026-01-01T00:00:00Z",
  rating: null,
  ...more,
  book: {
    id: `b-${title}`,
    title,
    authors: ["Ann Vale"],
    cover_url: `https://covers.example/${title}.jpg`,
    page_count: 300,
    series_name: series?.[0] ?? null,
    series_position: series?.[1] ?? null,
    series_count: series?.[2] ?? null,
  },
});
const theirs = (title: string, series?: [string, number | null], more: Partial<AuthorBook> = {}): AuthorBook => ({
  title,
  subtitle: null,
  authors: ["Ann Vale"],
  coverUrl: `https://covers.example/${title}.jpg`,
  publishedYear: 2000,
  pageCount: 300,
  isbn13: null,
  openLibraryId: `OL-${title}`,
  googleBooksId: null,
  seriesName: series?.[0] ?? null,
  seriesPosition: series?.[1] ?? null,
  ...more,
});
const space = (mine: AuthorShelfEntry[], catalog: AuthorBook[]) => authorSpace(mine, catalog, readInSeries(mine));

const HARBOR = [
  theirs("The Lamp", ["The Harbor", 1]),
  theirs("The Rope", ["The Harbor", 2]),
  theirs("The Tide", ["The Harbor", 3]),
  theirs("The Bell", ["The Harbor", 4]),
];

describe("authorSpace", () => {
  it("puts a series in order with your books in place of the catalog's", () => {
    const s = space([own("The Rope", "reading", {}, ["Harbor Series", 2]), own("The Harbor I: The Lamp", "finished", {}, ["Harbor Series", 1])], HARBOR);
    expect(s.series).toHaveLength(1);
    expect(s.series[0]).toMatchObject({ name: "Harbor Series", read: 1, total: 4 });
    expect(s.series[0].tiles.map((t) => [t.title, t.status])).toEqual([
      ["The Harbor I: The Lamp", "finished"],
      ["The Rope", "reading"],
      ["The Tide", null],
      ["The Bell", null],
    ]);
    expect(s.standalone).toEqual([]);
  });

  it("offers the book after the ones you've read or started", () => {
    const s = space([own("The Rope", "reading", {}, ["Harbor", 2]), own("The Lamp", "finished", {}, ["Harbor", 1])], HARBOR);
    expect(s.upNext?.tile.title).toBe("The Tide");
    expect(upNextLine(s.upNext!)).toBe("Harbor, book 3");
  });

  it("offers nothing from a series you haven't started, finished, or gave up on", () => {
    expect(space([], HARBOR).upNext).toBeNull();
    expect(space([own("The Lamp", "want_to_read", {}, ["Harbor", 1])], HARBOR).upNext).toBeNull();
    expect(space([own("The Lamp", "finished", {}, ["Harbor", 1]), own("The Rope", "did_not_finish", {}, ["Harbor", 2])], HARBOR).upNext).toBeNull();
    expect(space(["The Lamp", "The Rope", "The Tide", "The Bell"].map((t, i) => own(t, "finished", {}, ["Harbor", i + 1])), HARBOR).upNext).toBeNull();
  });

  it("leads with the series you're in the middle of", () => {
    const s = space(
      [own("Moth", "finished", {}, ["Wings", 1]), own("The Lamp", "reading", {}, ["Harbor", 1])],
      [...HARBOR, theirs("Wasp", ["Wings", 2])],
    );
    expect(s.series.map((x) => x.name)).toEqual(["Harbor", "Wings"]);
    expect(s.upNext?.tile.title).toBe("The Rope");
  });

  it("finds a book's series in the catalog when your copy doesn't say, but never over your own fix", () => {
    expect(space([own("The Lamp", "finished")], HARBOR).series[0].tiles[0]).toMatchObject({ title: "The Lamp", status: "finished", position: 1 });
    const fixed = space([own("The Lamp", "finished", { series_name: "" })], HARBOR);
    expect(fixed.standalone.map((t) => t.title)).toEqual(["The Lamp"]);
  });

  it("recognizes your copy of another edition by the id search gave", () => {
    const s = space([own("Lampen", "finished")], [theirs("The Lamp", undefined, { bookId: "b-Lampen", shelf: "finished" })]);
    expect(s.standalone.map((t) => t.title)).toEqual(["Lampen"]);
  });

  it("counts what the catalog says the series has, and books by its other authors", () => {
    const s = authorSpace([own("The Rope", "finished", {}, ["Harbor", 2, 9])], HARBOR, { harbor: 3 });
    expect(s.series[0]).toMatchObject({ read: 3, total: 9 });
  });

  it("stands one book of a series among the others", () => {
    const s = space([], [theirs("Moth", ["Wings", 1]), theirs("Salt")]);
    expect(s.series).toEqual([]);
    expect(s.standalone.map((t) => [t.title, t.position])).toEqual([
      ["Moth", null],
      ["Salt", null],
    ]);
  });

  it("adds up your numbers", () => {
    const s = space([own("Salt", "finished", { rating: 9, total_pages: 412 }), own("Moth", "finished", { rating: 8 }), own("Wasp", "reading")], []);
    expect(s.numbers).toEqual({ read: 2, pages: 712, average: 4.3 });
    expect(space([], HARBOR).numbers).toEqual({ read: 0, pages: 0, average: null });
  });

  it("puts your covers first in the banner, and none when there's less than a row", () => {
    expect(space([own("Salt", "finished")], HARBOR).banner.map((t) => t.title)).toEqual(["Salt", "The Lamp", "The Rope", "The Tide", "The Bell"]);
    expect(space([], HARBOR).banner).toEqual([]);
  });
});

describe("the standalone books", () => {
  const tiles = space([own("The Moth", "finished", { book: { ...own("The Moth", "finished").book, published_year: 1990 } })], [
    theirs("Salt", undefined, { publishedYear: 1980 }),
    theirs("The Moth"),
    theirs("Ash", undefined, { publishedYear: 2010, coverUrl: null }),
  ]).standalone;
  it("sort by most read, newest or title", () => {
    expect(sortTiles(tiles, "read").map((t) => t.title)).toEqual(["Salt", "The Moth", "Ash"]);
    expect(sortTiles(tiles, "new").map((t) => t.title)).toEqual(["Ash", "The Moth", "Salt"]);
    expect(sortTiles(tiles, "title").map((t) => t.title)).toEqual(["Ash", "The Moth", "Salt"]);
  });
});

describe("words", () => {
  const [lamp, rope] = space([own("The Rope", "reading", {}, ["Harbor", 2.5])], HARBOR.slice(0, 1)).series[0].tiles;
  it("label a cover in a series", () => {
    expect(seriesTileLabel(lamp)).toBe("1");
    expect(seriesTileLabel(rope)).toBe("2.5 · Reading");
    expect(tileSpoken(lamp, {})).toBe("The Lamp, book 1, Not in your library");
    expect(tileSpoken(rope, { reading: "Reading now" })).toBe("The Rope, book 2.5, Reading now");
  });
  it("say when the author was born", () => {
    expect(authorLife("1947–")).toBe("Born 1947");
    expect(authorLife("1835–1910")).toBe("1835–1910");
    expect(authorLife(null)).toBeNull();
  });
});

describe("placeInSeries", () => {
  it("opens a long series on the last one you read", () => {
    const at = (...read: string[]) => placeInSeries(space(read.map((t) => own(t, "finished")), HARBOR).series[0]);
    expect(at()).toBe(0);
    expect(at("The Lamp")).toBe(0);
    expect(at("The Lamp", "The Rope")).toBe(1);
    expect(at("The Lamp", "The Rope", "The Tide", "The Bell")).toBe(3);
  });
});

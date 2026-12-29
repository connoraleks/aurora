import { describe, expect, it } from "vitest";
import type { AuthorBook } from "./author-catalog";
import type { AuthorShelfEntry } from "./author-page";
import { addRestLabel, booksKnown, gatherSeries, joinSeries, librarySeries, mergeSeries, numberedTitle, rankSeries, seriesCountLine, seriesHref, seriesLine, seriesSpace, shelfForSeries, type SeriesResult } from "./series-search";

const book = (title: string, seriesName: string | null, seriesPosition: number | null, author = "Frank Herbert", more: Partial<AuthorBook> = {}): AuthorBook => ({
  title,
  subtitle: null,
  authors: author ? [author] : [],
  coverUrl: `https://covers/${title}`,
  publishedYear: 1965,
  pageCount: null,
  isbn13: null,
  openLibraryId: `OL-${title}`,
  googleBooksId: null,
  seriesName,
  seriesPosition,
  ...more,
});

const copy = (title: string, status: string, series: [string, number | null] | null, author = "Frank Herbert", own?: string): AuthorShelfEntry => ({
  id: `copy-${title}`,
  status,
  updated_at: "2026-12-01T00:00:00Z",
  rating: null,
  series_name: own,
  book: { id: `book-${title}`, title, authors: [author], cover_url: null, series_name: series?.[0] ?? null, series_position: series?.[1] ?? null },
});

const result = (name: string, count = 3, author: string | null = "Frank Herbert", more: Partial<SeriesResult> = {}): SeriesResult => ({
  key: name.toLowerCase().replace(/[^a-z]/g, ""),
  name,
  author,
  count,
  books: [],
  ...more,
});

describe("gatherSeries", () => {
  it("puts the books of one series together in reading order, however its name is written", () => {
    const [dune, ...rest] = gatherSeries([book("Dune Messiah", "Dune", 2), book("Dune", "Dune Chronicles", 1), book("The Road to Dune", "Dune", null), book("Emma", null, null, "Jane Austen")]);
    expect(rest).toEqual([]);
    expect([dune.key, dune.name, dune.author]).toEqual(["dune", "Dune", "Frank Herbert"]);
    expect(dune.books.map((b) => b.title)).toEqual(["Dune", "Dune Messiah", "The Road to Dune"]);
  });

  it("keeps one book in a place, the most read", () => {
    expect(gatherSeries([book("Dune", "Dune", 1), book("Dune, Part One", "Dune", 1), book("DUNE", "Dune", null)])[0].books.map((b) => b.title)).toEqual(["Dune"]);
  });

  it("lets a series change hands, and tells two series of one name apart", () => {
    const wheel = gatherSeries([book("The Eye of the World", "Wheel of Time", 1, "Robert Jordan"), book("The Gathering Storm", "Wheel of Time", 12, "Brandon Sanderson")]);
    expect(wheel).toHaveLength(1);
    const kings = gatherSeries([book("King One", "Kings", 1, "Ann"), book("Other One", "Kings", 1, "Bob"), book("Other Two", "Kings", 2, "Bob")]);
    expect(kings.map((g) => [g.author, g.books.map((b) => b.title)])).toEqual([
      ["Ann", ["King One"]],
      ["Bob", ["Other One", "Other Two"]],
    ]);
  });

  it("takes the author from the books that name one", () => {
    expect(gatherSeries([book("King of Wrath", "Kings of Sin", 1, ""), book("King of Pride", "Kings of Sin", 2, "Ana Huang")])[0].author).toBe("Ana Huang");
  });
});

describe("booksKnown", () => {
  it("counts the books, or as far as their numbers go", () => {
    expect(booksKnown([{ seriesPosition: 1 }, { seriesPosition: 5 }])).toBe(5);
    expect(booksKnown([{ seriesPosition: null }, { seriesPosition: 1.5 }])).toBe(2);
    expect(booksKnown([])).toBe(0);
  });
});

describe("rankSeries", () => {
  it("puts the exact name first, then names, then authors, and leaves out a series of one", () => {
    const list = [result("Legends of Dune"), result("Great Schools", 3, "Dune Smith"), result("Dune"), result("Dune Alone", 1), result("Emma")];
    expect(rankSeries("dune", list).map((s) => s.name)).toEqual(["Dune", "Legends of Dune", "Great Schools"]);
  });
});

describe("joinSeries", () => {
  it("makes one of the same series, filling in what the first doesn't say", () => {
    const covers = [{ title: "Dune", authors: [], coverUrl: "https://c" }];
    const joined = joinSeries([result("Dune", 6, null)], [result("Dune", 8, "Frank Herbert", { books: covers }), result("Dune", 2, "Somebody Else")]);
    expect(joined.map((s) => [s.author, s.count, s.books.length])).toEqual([
      ["Frank Herbert", 8, 1],
      ["Somebody Else", 2, 0],
    ]);
  });
});

describe("librarySeries and mergeSeries", () => {
  const shelf = [copy("Dune Messiah", "want_to_read", ["Dune", 2]), copy("Dune", "finished", ["Dune", 1]), copy("Emma", "finished", null, "Jane Austen")];
  it("finds the series of your own books", () => {
    expect(librarySeries("dun", shelf).map((s) => [s.name, s.author, s.count, s.libraryCount, s.books.map((b) => b.title)])).toEqual([
      ["Dune", "Frank Herbert", 2, 2, ["Dune", "Dune Messiah"]],
    ]);
    expect(librarySeries("emma", shelf)).toEqual([]);
  });
  it("lists yours first, with the catalog's count, and each series once", () => {
    const merged = mergeSeries(librarySeries("dune", shelf), [result("Legends of Dune"), result("Dune", 6)], 5);
    expect(merged.map((s) => [s.name, s.count, s.libraryCount])).toEqual([
      ["Dune", 6, 2],
      ["Legends of Dune", 3, 0],
    ]);
  });
});

describe("the words", () => {
  it("says whose series it is and how much of it you have", () => {
    expect(seriesLine({ author: "Frank Herbert", count: 6, libraryCount: 1 })).toBe("Frank Herbert · 6 books · 1 in your library");
    expect(seriesLine({ author: null, count: 2, libraryCount: 0 })).toBe("2 books");
  });
  it("links to the page by name and author", () => {
    expect(seriesHref("The Dark Tower", "Stephen King")).toBe("/series/The%20Dark%20Tower?author=Stephen%20King");
    expect(seriesHref("Saga/Two")).toBe("/series/Saga%2FTwo");
  });
});

describe("seriesSpace", () => {
  const found = [book("Dune", "Dune", 1), book("Dune Messiah", "Dune", 2), book("Children of Dune", "Dune", 3)];
  it("shows the series in order with yours marked, and what's missing", () => {
    const space = seriesSpace("Dune", "Frank Herbert", [copy("Dune", "finished", null), copy("Emma", "finished", null, "Jane Austen")], found);
    expect(space.tiles.map((t) => [t.title, t.position, t.status])).toEqual([
      ["Dune", 1, "finished"],
      ["Dune Messiah", 2, null],
      ["Children of Dune", 3, null],
    ]);
    expect(space.missing.map((t) => t.title)).toEqual(["Dune Messiah", "Children of Dune"]);
    expect(seriesCountLine(space)).toBe("3 books · 1 in your library");
    expect(addRestLabel(space)).toBe("Add the other 2 books");
  });
  it("shows yours before the catalog answers, and leaves out one you took out of the series", () => {
    const shelf = [copy("Dune", "finished", ["Dune", 1]), copy("Dune Messiah", "reading", ["Dune", 2]), copy("Children of Dune", "reading", ["Dune", 3], "Frank Herbert", "")];
    const space = seriesSpace("Dune", null, shelf, []);
    expect(space.tiles.map((t) => t.title)).toEqual(["Dune", "Dune Messiah"]);
    expect(addRestLabel(space)).toBeNull();
  });
  it("keeps another author's copy only when its place is free", () => {
    const shelf = [copy("Hunters of Dune", "finished", ["Dune", 7], "Brian Herbert"), copy("Other Dune", "finished", ["Dune", 2], "Somebody Else")];
    expect(seriesSpace("Dune", "Frank Herbert", shelf, found).tiles.map((t) => t.title)).toEqual(["Dune", "Dune Messiah", "Children of Dune", "Hunters of Dune"]);
  });
  it("words the button by what you have", () => {
    const space = (mine: number, missing: number) => ({ mine, missing: Array.from({ length: missing }, () => ({})) as never });
    expect(addRestLabel(space(0, 6))).toBe("Add all 6 books");
    expect(addRestLabel(space(2, 1))).toBe("Add the other book");
  });
  it("numbers the titles, and leaves alone one without a number", () => {
    expect(numberedTitle({ title: "Dune Messiah", position: 2 })).toBe("2. Dune Messiah");
    expect(numberedTitle({ title: "The Road to Dune", position: 2.5 })).toBe("2.5. The Road to Dune");
    expect(numberedTitle({ title: "The Road to Dune", position: null })).toBe("The Road to Dune");
  });
  it("takes only the copies that could be on the page", () => {
    const shelf = [copy("Dune", "finished", ["Dune", 1]), copy("The Dosadi Experiment", "reading", null), copy("Emma", "finished", null, "Jane Austen")];
    expect(shelfForSeries("dune", null, shelf).map((e) => e.book.title)).toEqual(["Dune"]);
    expect(shelfForSeries("Dune", "Frank Herbert", shelf).map((e) => e.book.title)).toEqual(["Dune", "The Dosadi Experiment"]);
  });
});

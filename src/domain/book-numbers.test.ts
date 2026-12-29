import { describe, expect, it } from "vitest";
import {
  bookNumbers,
  bookOrders,
  finishedYears,
  formatsLine,
  groupBooks,
  numbersGroup,
  numbersTeaser,
  orderedBooks,
  pickScope,
  scopeLabel,
  scopeParam,
  type NumbersBook,
} from "./book-numbers";

let next = 0;
const book = (over: Partial<NumbersBook> = {}): NumbersBook => ({
  id: `b${++next}`,
  title: `Book ${next}`,
  authors: ["Ursula K. Le Guin"],
  coverUrl: null,
  genre: "fantasy",
  publishedYear: 1969,
  pages: 300,
  seconds: null,
  format: "physical",
  rating: 8,
  finishedOn: "2026-03-02",
  ...over,
});

const year = { kind: "year", year: 2026 } as const;
const all = { kind: "all" } as const;

describe("which books count", () => {
  it("counts a book in the year it was finished", () => {
    const books = [book(), book({ finishedOn: "2025-12-31" }), book({ finishedOn: null })];
    expect(bookNumbers(books, year).all.books).toBe(1);
    expect(bookNumbers(books, { kind: "year", year: 2025 }).all.books).toBe(1);
    // A finished book with no day still counts, in all time only.
    expect(bookNumbers(books, all).all.books).toBe(3);
  });

  it("lists the years that have a finished book, newest first", () => {
    expect(finishedYears([book({ finishedOn: "2024-05-01" }), book(), book({ finishedOn: null }), book()])).toEqual([
      2026, 2024,
    ]);
  });

  it("opens on this year when something was finished in it, else on all time", () => {
    const lately = [book(), book({ finishedOn: "2024-05-01" })];
    expect(pickScope(undefined, lately, 2026)).toEqual(year);
    expect(pickScope("2024", lately, 2026)).toEqual({ kind: "year", year: 2024 });
    expect(pickScope("all", lately, 2026)).toEqual(all);
    // A year with nothing in it, or nonsense, is not a page.
    expect(pickScope("2019", lately, 2026)).toEqual(year);
    expect(pickScope("soon", lately, 2026)).toEqual(year);
    expect(pickScope(undefined, [book({ finishedOn: "2024-05-01" })], 2026)).toEqual(all);
    // Dates kept private: all time is all there is.
    expect(pickScope("2026", [book({ finishedOn: null })], 2026)).toEqual(all);
  });

  it("names a scope for the switch and for a link", () => {
    expect([scopeLabel(year), scopeParam(year)]).toEqual(["2026", "2026"]);
    expect([scopeLabel(all), scopeParam(all)]).toEqual(["All time", "all"]);
  });

  it("adds up pages read and time listened by how each copy was read", () => {
    const n = bookNumbers(
      [
        book({ pages: 300 }),
        book({ pages: 200, format: "ebook" }),
        book({ pages: 400, format: "audiobook", seconds: 36_000 }),
      ],
      year,
    );
    expect(n.pages).toBe(500);
    expect(n.seconds).toBe(36_000);
  });
});

describe("ratings", () => {
  const n = bookNumbers(
    [book({ rating: 10 }), book({ rating: 7 }), book({ rating: 7 }), book({ rating: 10 }), book({ rating: null })],
    year,
  );

  it("has a bar for every half star", () => {
    expect(n.ratings.bars.map((b) => b.books)).toEqual([0, 0, 0, 0, 0, 0, 2, 0, 0, 2]);
    expect(n.ratings.bars[6].label).toBe("3.5 stars");
    expect(n.ratings.bars[6].bar).toBe(1);
    expect(n.ratings.rated).toBe(4);
    expect(n.all.average).toBe(4.3);
  });

  it("names the rating given most often, the higher one in a tie", () => {
    expect(n.ratings.most?.key).toBe("10");
    expect(n.ratings.five.books).toBe(2);
    expect(n.ratings.unrated.books).toBe(1);
  });

  it("names none when nothing is rated", () => {
    expect(bookNumbers([book({ rating: null })], year).ratings.most).toBeNull();
  });
});

describe("genres", () => {
  const books = [
    book({ rating: 6 }),
    book({ rating: 6 }),
    book({ rating: 6 }),
    book({ rating: null }),
    book({ genre: "mystery", rating: 10 }),
    book({ genre: "mystery", rating: 9 }),
    book({ genre: "mystery", rating: 9 }),
    book({ genre: "romance", rating: 10 }),
    book({ genre: null }),
    book({ genre: "not-a-genre" }),
  ];
  const n = bookNumbers(books, year);

  it("lists them most read first, with bars against the biggest", () => {
    expect(n.genres.most.map((g) => [g.label, g.books, g.average])).toEqual([
      ["Fantasy", 4, 3],
      ["Mystery", 3, 4.7],
      ["Romance", 1, 5],
    ]);
    expect(n.genres.most.map((g) => g.bar)).toEqual([1, 0.75, 0.25]);
  });

  it("ranks highest rated only among genres with three rated books", () => {
    // One five-star romance doesn't top the list.
    expect(n.genres.best.map((g) => g.label)).toEqual(["Mystery", "Fantasy"]);
  });

  it("counts the books with no genre apart", () => {
    expect(n.genres.none?.books).toBe(2);
    expect(bookNumbers([book()], year).genres.none).toBeNull();
  });

  it("says what the page behind a bar is called", () => {
    expect([n.genres.most[0].heading, n.genres.most[0].line]).toEqual([
      "Fantasy in 2026",
      "4 books · average 3.0 stars",
    ]);
    expect(bookNumbers(books, all).genres.most[0].heading).toBe("Fantasy, all time");
    expect(bookNumbers([book({ rating: null })], year).genres.most[0].line).toBe("1 book");
  });
});

describe("authors", () => {
  const books = [
    book({ rating: 8 }),
    book({ rating: 10 }),
    book({ authors: ["Ursula K. Le Guin"], rating: null }),
    book({ authors: ["URSULA K LE GUIN", "Somebody Else"], rating: 6 }),
    book({ authors: ["Becky Chambers"], rating: 10 }),
    book({ authors: ["Tana French"], rating: 9, finishedOn: "2025-02-01" }),
    book({ authors: ["Tana French"], rating: 9 }),
    book({ authors: ["Old Favorite"], finishedOn: null }),
    book({ authors: ["Old Favorite"] }),
  ];
  const n = bookNumbers(books, year);

  it("counts a name once however it is spelled, and a book for each of its authors", () => {
    expect(n.authors.most.map((a) => [a.label, a.books])).toEqual([
      ["Ursula K. Le Guin", 4],
      ["Becky Chambers", 1],
      ["Tana French", 1],
      ["Old Favorite", 1],
      ["Somebody Else", 1],
    ]);
    expect(n.authors.count).toBe(5);
  });

  it("ranks highest rated among authors with two rated books", () => {
    expect(n.authors.best.map((a) => [a.label, a.average])).toEqual([["Ursula K. Le Guin", 4]]);
  });

  it("counts authors with nothing finished before the year as new", () => {
    // Tana French was read last year, and Old Favorite sometime (no day): neither is new.
    expect(n.authors.fresh?.books).toBe(3);
    expect(bookNumbers(books, all).authors.fresh).toBeNull();
  });
});

describe("decades", () => {
  const books = [
    book({ publishedYear: 1818, title: "Frankenstein" }),
    book({ publishedYear: 1969, rating: 10 }),
    book({ publishedYear: 1974, rating: 10 }),
    book({ publishedYear: 1972, rating: 9 }),
    book({ publishedYear: 2019, rating: 6 }),
    book({ publishedYear: 2026, title: "The Lantern Keeper", rating: 6 }),
    book({ publishedYear: null }),
  ];
  const n = bookNumbers(books, year);

  it("shows the last seven decades, and one bar for everything before", () => {
    expect(n.decades.bars.map((d) => [d.label, d.books])).toEqual([
      ["Earlier", 1],
      ["1960s", 1],
      ["1970s", 2],
      ["1980s", 0],
      ["1990s", 0],
      ["2000s", 0],
      ["2010s", 1],
      ["2020s", 1],
    ]);
    expect(n.decades.bars[0].heading).toBe("Books from before 1960 in 2026");
    expect(n.decades.bars[2].heading).toBe("Books from the 1970s in 2026");
  });

  it("starts at the first decade read when that is later", () => {
    expect(
      bookNumbers([book({ publishedYear: 2011 }), book({ publishedYear: 2024 })], year).decades.bars.map(
        (d) => d.label,
      ),
    ).toEqual(["2010s", "2020s"]);
    expect(bookNumbers([book({ publishedYear: null })], year).decades.bars).toEqual([]);
  });

  it("names the best rated decade only with three rated books", () => {
    expect(n.decades.best).toBeNull();
    const more = bookNumbers([...books, book({ publishedYear: 1979, rating: 8 })], year);
    expect([more.decades.best?.label, more.decades.best?.average]).toEqual(["1970s", 4.5]);
  });

  it("names the oldest and the newest book", () => {
    expect(n.decades.oldest).toMatchObject({ title: "Frankenstein", detail: "1818" });
    expect(n.decades.newest).toMatchObject({ title: "The Lantern Keeper", detail: "2026" });
  });
});

describe("length", () => {
  const n = bookNumbers(
    [
      book({ pages: 120 }),
      book({ pages: 199, format: "ebook" }),
      book({ pages: 200 }),
      book({ pages: 599, format: "audiobook" }),
      book({ pages: 782, title: "Jonathan Strange & Mr Norrell" }),
      book({ pages: null, format: null }),
    ],
    year,
  );

  it("sorts books into four lengths", () => {
    expect(n.length.bars.map((l) => [l.label, l.books])).toEqual([
      ["Under 200 pages", 2],
      ["200 to 399", 1],
      ["400 to 599", 1],
      ["600 and over", 1],
    ]);
    expect(n.length.bars[1].heading).toBe("200 to 399 pages in 2026");
  });

  it("gives the average and the longest among books whose length is known", () => {
    expect(n.length.averagePages).toBe(380);
    expect(n.length.longest).toMatchObject({ title: "Jonathan Strange & Mr Norrell", detail: "782 pages" });
  });

  it("says how they were read", () => {
    expect(formatsLine(n)).toBe("3 paper · 1 ebook · 1 audiobook");
  });
});

describe("the books behind a number", () => {
  const first = book({ title: "B", rating: 6, finishedOn: "2026-05-01" });
  const second = book({ title: "A", rating: 10, finishedOn: "2026-01-01" });
  const third = book({ title: "C", rating: null, finishedOn: "2026-09-01", genre: "mystery" });
  const n = bookNumbers([first, second, third], year);

  it("finds the group a tap opened", () => {
    expect(numbersGroup(n, "genre", "fantasy")?.books).toBe(2);
    expect(numbersGroup(n, "rating", "10")?.ids).toEqual([second.id]);
    expect(numbersGroup(n, "rating", "unrated")?.ids).toEqual([third.id]);
    expect(numbersGroup(n, "all", "")?.books).toBe(3);
    expect(numbersGroup(n, "genre", "romance")).toBeNull();
  });

  it("lists them best rated first, or as asked", () => {
    expect(groupBooks(n, n.all).map((b) => b.title)).toEqual(["A", "B", "C"]);
    expect(groupBooks(n, n.all, "finished").map((b) => b.title)).toEqual(["C", "B", "A"]);
    expect(orderedBooks([first, second, third], "title").map((b) => b.title)).toEqual(["A", "B", "C"]);
  });

  it("gives the iPhone app the other orders as lists of ids, so it sorts by them", () => {
    const title = (id: string) => n.library[id].title;
    expect(bookOrders(n).finished.map(title)).toEqual(["C", "B", "A"]);
    expect(bookOrders(n).title.map(title)).toEqual(["A", "B", "C"]);
  });

  it("orders titles the way the Library does, past a leading The", () => {
    const titled = (title: string) => ({ ...first, id: title, title });
    expect(orderedBooks([titled("The Ninth Lantern"), titled("Salt and Ember"), titled("Glass Harbor")], "title").map((b) => b.title)).toEqual([
      "Glass Harbor",
      "The Ninth Lantern",
      "Salt and Ember",
    ]);
  });
});

describe("the few lines before the page is opened", () => {
  it("names the most read genres and author, and the average", () => {
    const n = bookNumbers([book(), book(), book({ genre: "mystery", authors: ["Tana French"], rating: 10 })], year);
    expect(numbersTeaser(n)).toEqual({
      scope: year,
      books: 3,
      genres: [
        { slug: "fantasy", label: "Fantasy", books: 2 },
        { slug: "mystery", label: "Mystery", books: 1 },
      ],
      author: { name: "Ursula K. Le Guin", books: 2 },
      average: 4.3,
    });
  });

  it("names no most read author when every author was read once", () => {
    expect(numbersTeaser(bookNumbers([book(), book({ authors: ["Tana French"] })], year))?.author).toBeNull();
  });

  it("is nothing with nothing finished", () => {
    expect(numbersTeaser(bookNumbers([], year))).toBeNull();
  });
});

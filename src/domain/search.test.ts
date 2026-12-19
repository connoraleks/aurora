import { describe, expect, it } from "vitest";
import { matchClubs, matchLibrary, matchScore, rememberSearch, searchScope, searchWords } from "./search";

const book = (title: string, authors: string[] = [], series_name: string | null = null) => ({ book: { title, authors, series_name } });

describe("searchWords", () => {
  it("drops accents, apostrophes and punctuation", () => {
    expect(searchWords("Don't Panic!")).toEqual(["dont", "panic"]);
    expect(searchWords("Éowyn's Song")).toEqual(["eowyns", "song"]);
    expect(searchWords("  ")).toEqual([]);
  });
});

describe("matchScore", () => {
  it("ranks exact, starts-with, title words, then anywhere", () => {
    expect(matchScore("doctor sleep", "Doctor Sleep")).toBe(4);
    expect(matchScore("doctor sl", "Doctor Sleep")).toBe(3);
    expect(matchScore("sleep doc", "Doctor Sleep")).toBe(2);
    expect(matchScore("king", "Doctor Sleep", ["Stephen King"])).toBe(1);
    expect(matchScore("doc king", "Doctor Sleep", ["Stephen King"])).toBe(1);
  });

  it("needs every word to start a word", () => {
    expect(matchScore("ing", "Doctor Sleep", ["Stephen King"])).toBe(0);
    expect(matchScore("doctor who", "Doctor Sleep")).toBe(0);
    expect(matchScore("", "Doctor Sleep")).toBe(0);
  });

  it("ignores accents and apostrophes", () => {
    expect(matchScore("eowyn", "Éowyn")).toBe(4);
    expect(matchScore("dont", "Don't Look Up")).toBe(3);
  });
});

describe("matchLibrary", () => {
  const shelf = [
    book("The Shining", ["Stephen King"]),
    book("Doctor Sleep", ["Stephen King"]),
    book("Piranesi", ["Susanna Clarke"]),
    book("The Way of Kings", ["Brandon Sanderson"], "The Stormlight Archive"),
  ];

  it("puts title matches before author matches", () => {
    expect(matchLibrary("king", shelf).map((e) => e.book.title)).toEqual(["The Way of Kings", "The Shining", "Doctor Sleep"]);
  });

  it("finds a book by its series", () => {
    expect(matchLibrary("stormlight", shelf).map((e) => e.book.title)).toEqual(["The Way of Kings"]);
  });

  it("keeps the limit", () => {
    expect(matchLibrary("stephen", shelf, 1)).toHaveLength(1);
  });
});

describe("matchClubs", () => {
  it("matches a club by name or description", () => {
    const clubs = [
      { name: "Book Worms", description: "Sci-fi and fantasy" },
      { name: "Office Reads", description: null },
    ];
    expect(matchClubs("worm", clubs).map((c) => c.name)).toEqual(["Book Worms"]);
    expect(matchClubs("fantasy", clubs).map((c) => c.name)).toEqual(["Book Worms"]);
    expect(matchClubs("zzz", clubs)).toEqual([]);
  });
});

describe("rememberSearch", () => {
  it("puts the newest first without repeats and keeps eight", () => {
    const list = ["dune", "piranesi"];
    expect(rememberSearch(list, " Piranesi ")).toEqual(["Piranesi", "dune"]);
    expect(rememberSearch(list, "a")).toBe(list);
    const many = Array.from({ length: 8 }, (_, i) => `book ${i}`);
    expect(rememberSearch(many, "new")).toHaveLength(8);
  });
});

describe("searchScope", () => {
  it("falls back to all", () => {
    expect(searchScope("people")).toBe("people");
    expect(searchScope("movies")).toBe("all");
    expect(searchScope(undefined)).toBe("all");
  });
});

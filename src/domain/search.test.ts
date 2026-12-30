import { describe, expect, it } from "vitest";
import { bookKey, byHandHref, matchClubs, matchLibrary, matchPlaces, matchScore, rememberSearch, SEARCH_PLACES, searchSays, searchScope, searchWords, withoutShown } from "./search";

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

  it("counts two words written together as the same", () => {
    expect(matchScore("spiderman", "Spider-Man")).toBe(4);
    expect(matchScore("spiderman blue", "Spider-Man: Blue")).toBe(4);
    expect(matchScore("spiderman", "The Amazing Spider-Man")).toBe(2);
    expect(matchScore("spider man", "Spiderman")).toBe(4);
    expect(matchScore("spiderman", "Origins", ["Spider-Man"])).toBe(1);
    expect(matchScore("theme", "The Mexican")).toBe(0);
  });

  it("doesn't need the title's leading The or A", () => {
    expect(matchScore("hobbit", "The Hobbit")).toBe(4);
    expect(matchScore("game of th", "A Game of Thrones")).toBe(3);
    expect(matchScore("the hob", "The Hobbit")).toBe(3);
    expect(matchScore("the", "The")).toBe(4);
    expect(matchScore("hobbit", "In the Hobbit")).toBe(2);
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

describe("searchSays", () => {
  it("says it's looking only while there's nothing to show", () => {
    expect(searchSays("idle", { found: 0 })).toBe("Searching…");
    expect(searchSays("loading", { found: 0 })).toBe("Searching…");
    // Your own books are there already; the catalog's aren't.
    expect(searchSays("loading", { found: 0, listed: 3 })).toBe("Searching…");
    expect(searchSays("loading", { found: 2 })).toBe("");
  });
  it("says nothing fits only when nothing at all is listed", () => {
    expect(searchSays("done", { found: 0 })).toBe("No books match. Try fewer words.");
    expect(searchSays("done", { found: 0, listed: 1 })).toBe("");
    expect(searchSays("done", { found: 4 })).toBe("");
  });
  it("says a search failed, with or without books showing", () => {
    expect(searchSays("error", { found: 0 })).toBe("Book search isn't responding. Try again in a moment.");
    expect(searchSays("error", { found: 5 })).toBe("Book search isn't responding. Try again in a moment.");
  });
  it("adds the other way to get the book", () => {
    expect(searchSays("done", { found: 0, orElse: "add it by hand below" })).toBe("No books match. Try fewer words, or add it by hand below.");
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

describe("withoutShown", () => {
  const results = [
    { title: "Dracula", authors: ["Bram Stoker"], shelf: "reading" },
    { title: "Dracula", authors: ["Bram Stoker"], shelf: null },
    { title: "Dracula's Guest", authors: ["Bram Stoker"], shelf: "finished" },
  ];
  it("leaves out a shelved result already listed under In your library", () => {
    const shown = [bookKey("DRACULA", "bram stoker")];
    expect(withoutShown(results, shown).map((r) => `${r.title}/${r.shelf}`)).toEqual(["Dracula/null", "Dracula's Guest/finished"]);
  });
  it("keeps everything when nothing is listed above", () => {
    expect(withoutShown(results, [])).toHaveLength(3);
  });
  it("matches whatever the spelling of accents and punctuation", () => {
    expect(bookKey("Jane Eyre", "Charlotte Brontë")).toBe(bookKey("jane eyre!", "Charlotte Bronte"));
    expect(bookKey("Dracula")).toBe("dracula|");
  });
});

describe("matchPlaces", () => {
  const titles = (q: string) => matchPlaces(q, SEARCH_PLACES).map((p) => p.title);

  it("finds a page of the app by its name or by a word it answers to", () => {
    expect(titles("import")).toEqual(["Import from Goodreads and more"]);
    expect(titles("goodr")).toEqual(["Import from Goodreads and more"]);
    expect(titles("goal")).toEqual(["Goals", "Club goal"]);
    expect(titles("sett")).toEqual(["Settings"]);
    expect(titles("streak")).toEqual(["Reading stats"]);
    expect(titles("theme")).toEqual(["Theme and colors"]);
    expect(titles("dark mode")).toEqual(["Theme and colors"]);
    expect(titles("background")).toEqual(["Theme and colors"]);
    expect(titles("award")).toEqual(["Book awards"]);
    expect(titles("pulitzer")).toEqual(["Book awards"]);
  });

  it("puts the page named that way before one that only answers to the word", () => {
    expect(titles("stat")[0]).toBe("Reading stats");
    expect(titles("club")).toEqual(["Club goal", "Start a club"]);
  });

  it("stays out of the way of ordinary searches", () => {
    expect(titles("doctor sleep")).toEqual([]);
    expect(titles("king")).toEqual([]);
  });

  it("knows the Authors and Series views", () => {
    expect(searchScope("authors")).toBe("authors");
    expect(searchScope("series")).toBe("series");
  });
});

describe("byHandHref", () => {
  it("carries what was typed to the by-hand form, and says it came from Search", () => {
    expect(byHandHref("  The Lost Diary  ")).toBe("/books/add?from=search&title=The%20Lost%20Diary");
    expect(byHandHref("")).toBe("/books/add?from=search");
  });
});

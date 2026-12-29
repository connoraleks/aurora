import { describe, expect, it } from "vitest";
import {
  authorHref,
  authorKey,
  authorLine,
  authorMatch,
  authorPortraitUrl,
  authorYears,
  booksByAuthor,
  libraryAuthors,
  mergeAuthors,
  parseOpenLibraryAuthors,
  type Author,
} from "./author-search";

const entry = (title: string, ...authors: string[]) => ({ book: { title, authors } });

describe("authorKey", () => {
  it("reads the same however the name is punctuated or accented", () => {
    expect(authorKey("J.R.R. Tolkien")).toBe(authorKey("j r r tolkien"));
    expect(authorKey("Gabriel García Márquez")).toBe("gabriel garcia marquez");
    expect(authorKey("Flann O'Brien")).toBe("flann obrien");
  });
});

describe("authorHref", () => {
  it("puts the name in the path and the catalog id beside it when known", () => {
    expect(authorHref("Ursula K. Le Guin")).toBe("/authors/Ursula%20K.%20Le%20Guin");
    expect(authorHref("Ursula K. Le Guin", "OL31353A")).toBe("/authors/Ursula%20K.%20Le%20Guin?key=OL31353A");
    expect(authorHref("AC/DC", "not-a-key")).toBe("/authors/AC%2FDC");
  });
});

describe("authorMatch", () => {
  it("follows Search's rule: every typed word starts a word of the name", () => {
    expect(authorMatch("king", "Stephen King")).toBeGreaterThan(0);
    expect(authorMatch("ste ki", "Stephen King")).toBeGreaterThan(0);
    expect(authorMatch("ing", "Stephen King")).toBe(0);
  });
  it("finds initials typed together", () => {
    expect(authorMatch("jk rowling", "J. K. Rowling")).toBeGreaterThan(0);
    expect(authorMatch("jrr", "J.R.R. Tolkien")).toBeGreaterThan(0);
  });
});

describe("authorYears", () => {
  it("takes the years out of Open Library's free-text dates", () => {
    expect(authorYears("21 September 1947", null)).toBe("1947–");
    expect(authorYears("November 30, 1835", "April 21, 1910")).toBe("1835–1910");
    expect(authorYears(undefined, "1910")).toBeNull();
    expect(authorYears("unknown", null)).toBeNull();
  });
});

describe("parseOpenLibraryAuthors", () => {
  const json = {
    docs: [
      { key: "OL2A", name: "Stephen King", work_count: 12, top_work: "A small press book" },
      { key: "OL19981A", name: "Stephen King", work_count: 950, top_work: "It", birth_date: "21 September 1947", readinglog_count: 50000 },
      { key: "OL3A", name: "Stephen Kingsley", work_count: 4 },
      { key: "OL4A", name: "Laurie R. King", work_count: 80, top_work: "The Beekeeper's Apprentice", readinglog_count: 900 },
      { key: "OL7A", name: "King Publishing Staff", work_count: 5000, readinglog_count: 3 },
      { key: "/authors/OL5A", name: "Stephen Kingston", work_count: 2 },
      { key: "OL6A", name: "Stephen Kinga", work_count: 0 },
      { key: "bad", name: "Stephen Kingbad", work_count: 3 },
      { name: "No Key King", work_count: 3 },
    ],
  };

  it("keeps the fullest record of one person and puts the best fit first", () => {
    const found = parseOpenLibraryAuthors(json, "stephen king");
    expect(found[0]).toEqual({
      name: "Stephen King",
      openLibraryKey: "OL19981A",
      years: "1947–",
      topWork: "It",
      photoUrl: "https://covers.openlibrary.org/a/olid/OL19981A-M.jpg?default=false",
      reads: 50000,
    });
    expect(found.map((a) => a.name)).toEqual(["Stephen King", "Stephen Kingsley", "Stephen Kingston"]);
  });

  it("leaves out names that don't fit, records with no books and odd ids", () => {
    // Whoever is read most, then whoever has more books.
    expect(parseOpenLibraryAuthors(json, "king").map((a) => a.openLibraryKey)).toEqual(["OL19981A", "OL4A", "OL7A", "OL3A", "OL5A"]);
    // The exact name wins over a better-read near miss.
    expect(parseOpenLibraryAuthors(json, "stephen kingsley")[0].openLibraryKey).toBe("OL3A");
    expect(parseOpenLibraryAuthors(json, "laurie").map((a) => a.openLibraryKey)).toEqual(["OL4A"]);
    expect(parseOpenLibraryAuthors(null, "king")).toEqual([]);
    expect(parseOpenLibraryAuthors({ docs: "no" }, "king")).toEqual([]);
  });
});

describe("libraryAuthors", () => {
  const shelf = [
    entry("It", "Stephen King"),
    entry("The Shining", "Stephen King"),
    entry("The Talisman", "Stephen King", "Peter Straub"),
    entry("The Beekeeper's Apprentice", "Laurie R. King"),
    entry("Piranesi", "Susanna Clarke"),
    entry("No author"),
  ];

  it("counts your books by each first author that fits", () => {
    expect(libraryAuthors("king", shelf).map((a) => [a.name, a.libraryCount])).toEqual([
      ["Stephen King", 3],
      ["Laurie R. King", 1],
    ]);
  });

  it("doesn't list a co-author who is never first, or anyone when nothing fits", () => {
    expect(libraryAuthors("straub", shelf)).toEqual([]);
    expect(libraryAuthors("zz", shelf)).toEqual([]);
  });
});

describe("mergeAuthors", () => {
  const catalog: Author[] = [
    { name: "Stephen King", openLibraryKey: "OL19981A", years: "1947–", topWork: "It", photoUrl: "p" },
    { name: "Stephen Kingsley", openLibraryKey: "OL3A", years: null, topWork: null, photoUrl: "q" },
  ];
  const mine = libraryAuthors("stephen", [entry("It", "stephen king")]);

  it("lists your authors first, filled in from the catalog, then the rest once", () => {
    const merged = mergeAuthors(mine, catalog, 10);
    expect(merged.map((a) => a.name)).toEqual(["stephen king", "Stephen Kingsley"]);
    expect(merged[0]).toMatchObject({ openLibraryKey: "OL19981A", years: "1947–", libraryCount: 1 });
    expect(merged[1].libraryCount).toBe(0);
    expect(mergeAuthors(mine, catalog, 1)).toHaveLength(1);
  });
});

describe("authorLine", () => {
  it("says how many you have, or what they wrote", () => {
    expect(authorLine({ years: "1947–", topWork: "It", libraryCount: 3 })).toBe("1947– · 3 books in your library");
    expect(authorLine({ years: null, topWork: "It", libraryCount: 1 })).toBe("1 book in your library");
    expect(authorLine({ years: "1835–1910", topWork: "Tom Sawyer", libraryCount: 0 })).toBe("1835–1910 · Wrote Tom Sawyer");
    expect(authorLine({ years: null, topWork: null, libraryCount: 0 })).toBe("");
  });
});

describe("booksByAuthor", () => {
  it("finds your books where they are any of the authors", () => {
    const shelf = [entry("It", "Stephen King"), entry("The Talisman", "Stephen King", "Peter Straub"), entry("Piranesi", "Susanna Clarke")];
    expect(booksByAuthor(shelf, "peter straub").map((e) => e.book.title)).toEqual(["The Talisman"]);
    expect(booksByAuthor(shelf, "STEPHEN KING")).toHaveLength(2);
    expect(booksByAuthor(shelf, "  ")).toEqual([]);
  });
});

describe("authorPortraitUrl", () => {
  it("is the first photo still up in the author's record", () => {
    expect(authorPortraitUrl({ photos: [8137363, 14631002] })).toBe("https://covers.openlibrary.org/a/id/8137363-L.jpg");
    expect(authorPortraitUrl({ photos: [-1, 14631002] })).toBe("https://covers.openlibrary.org/a/id/14631002-L.jpg");
    for (const none of [null, {}, { photos: [] }, { photos: [-1] }, { photos: ["8137363"] }]) expect(authorPortraitUrl(none)).toBeNull();
  });
});

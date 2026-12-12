import { describe, expect, it } from "vitest";
import {
  bayesianScore,
  bookTitleKey,
  filterSuggestions,
  friendsReason,
  keysFor,
  matchKey,
  mutedAuthors,
  parseGoogleRating,
  parseOpenLibraryWorks,
  stars,
  type Suggestion,
} from "./discovery";
import { genresFromSubjects } from "./genres";

describe("bookTitleKey", () => {
  it("matches app.book_title_key", () => {
    expect(bookTitleKey("The Name of the Wind: Kingkiller Chronicle, Book 1", ["Patrick Rothfuss"])).toBe(
      "nameofthewind|rothfuss",
    );
    expect(bookTitleKey("The Hobbit (Middle-earth #0)", ["Tolkien, J. R. R."])).toBe("hobbit|tolkien");
    expect(bookTitleKey("A Wizard of Earthsea", [])).toBe("wizardofearthsea|");
  });

  it("keys on the work when there is one", () => {
    expect(matchKey("OL45804W", "Dune", ["Frank Herbert"])).toBe("ol:OL45804W");
    expect(matchKey("OL123M", "Dune", ["Frank Herbert"])).toBe("tx:dune|herbert");
    expect(keysFor("OL45804W", "Dune", ["Frank Herbert"])).toEqual(["ol:OL45804W", "tx:dune|herbert"]);
  });
});

describe("genresFromSubjects", () => {
  it("maps Open Library subjects to a few genres, most mentioned first", () => {
    const subjects = [
      "Fiction, fantasy, epic",
      "Dragons",
      "Magic",
      "nyt:hardcover-fiction=2019-05-12",
      "Fiction, general",
      "Adventure stories",
      "Nineteenth century",
    ];
    expect(genresFromSubjects(subjects)).toEqual(["fantasy", "adventure"]);
  });

  it("ignores junk", () => {
    expect(genresFromSubjects(null)).toEqual([]);
    expect(genresFromSubjects(["Large type books", "Accessible book", 3])).toEqual([]);
  });
});

describe("parseOpenLibraryWorks", () => {
  const doc = {
    key: "/works/OL20893680W",
    title: "Piranesi",
    author_name: ["Susanna Clarke"],
    cover_i: 10520611,
    number_of_pages_median: 272,
    ratings_average: 4.217,
    ratings_count: 120,
    want_to_read_count: 3000,
  };

  it("reads search results and trending lists", () => {
    const [w] = parseOpenLibraryWorks({ docs: [doc] });
    expect(w.candidate.openLibraryId).toBe("OL20893680W");
    expect(w.rating).toEqual({ average: 4.2, count: 120, source: "Open Library" });
    expect(w.wantToRead).toBe(3000);
    expect(parseOpenLibraryWorks({ works: [doc] })).toHaveLength(1);
  });

  it("leaves the rating off with too few votes", () => {
    const [w] = parseOpenLibraryWorks({ docs: [{ ...doc, ratings_count: 3 }] });
    expect(w.rating).toBeNull();
  });

  it("skips entries without a work id", () => {
    expect(parseOpenLibraryWorks({ docs: [{ ...doc, key: "/books/OL1M" }] })).toEqual([]);
    expect(parseOpenLibraryWorks("nope")).toEqual([]);
  });
});

describe("parseGoogleRating", () => {
  it("takes the first rated volume and its link", () => {
    const json = {
      items: [
        { volumeInfo: { title: "x" } },
        { volumeInfo: { averageRating: 4.5, ratingsCount: 87, infoLink: "http://books.google.com/books?id=abc" } },
      ],
    };
    expect(parseGoogleRating(json)).toEqual({
      average: 4.5,
      count: 87,
      source: "Google Books",
      url: "https://books.google.com/books?id=abc",
    });
    expect(parseGoogleRating({})).toBeNull();
  });
});

describe("wording", () => {
  it("names friends", () => {
    expect(stars(9)).toBe("4.5★");
    expect(stars(8)).toBe("4★");
    expect(friendsReason([{ displayName: "Maya Lin", rating: 9 }])).toBe("Maya rated it 4.5★");
    expect(
      friendsReason([
        { displayName: "Maya", rating: 9 },
        { displayName: "Sam", rating: 8 },
      ]),
    ).toBe("Maya and Sam loved this");
    expect(
      friendsReason([
        { displayName: "Maya", rating: 9 },
        { displayName: "Sam", rating: 8 },
        { displayName: "Ana", rating: 8 },
      ]),
    ).toBe("Maya, Sam and 1 other loved this");
  });
});

describe("filterSuggestions", () => {
  const s = (title: string, author: string, ol: string | null = null): Suggestion => ({
    key: matchKey(ol, title, [author]),
    bookId: null,
    candidate: {
      title,
      subtitle: null,
      authors: [author],
      coverUrl: null,
      publishedYear: null,
      pageCount: null,
      isbn13: null,
      openLibraryId: ol,
      googleBooksId: null,
    },
    reason: "",
    people: [],
    rating: null,
    pages: null,
    moods: [],
  });

  it("drops books I have (any edition), repeats, and muted authors", () => {
    const known = new Set(["tx:hobbit|tolkien"]);
    const muted = mutedAuthors([{ authors: ["Bad Author"] }, { authors: ["Bad Author"] }, { authors: ["Once Only"] }]);
    expect([...muted]).toEqual(["bad author"]);
    const seen = new Set<string>();
    const first = filterSuggestions(
      [s("The Hobbit", "J. R. R. Tolkien", "OL262758W"), s("Dune", "Frank Herbert", "OL893415W")],
      known,
      muted,
      seen,
    );
    expect(first.map((x) => x.candidate.title)).toEqual(["Dune"]);
    const second = filterSuggestions(
      [s("Dune", "Frank Herbert"), s("Bad Book", "Bad Author"), s("Once", "Once Only")],
      known,
      muted,
      seen,
    );
    expect(second.map((x) => x.candidate.title)).toEqual(["Once"]);
  });
});

describe("bayesianScore", () => {
  it("doesn't let a few perfect votes win", () => {
    const few = bayesianScore({ average: 5, count: 11, source: "Open Library" });
    const many = bayesianScore({ average: 4.4, count: 2000, source: "Open Library" });
    expect(many).toBeGreaterThan(few);
  });
});

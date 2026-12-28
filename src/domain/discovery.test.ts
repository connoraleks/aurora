import { describe, expect, it } from "vitest";
import {
  authorsOwnWorks,
  isGradedReader,
  isOddEdition,
  bayesianScore,
  bookTitleKey,
  capPerAuthor,
  dailyMix,
  dismissedNote,
  filterSuggestions,
  friendsReason,
  keysFor,
  learnedLimits,
  matchesFilters,
  matchKey,
  mutedAuthors,
  parseGoogleRating,
  parseOpenLibraryWorks,
  seriesHint,
  seriesKey,
  skipsAhead,
  socialLine,
  stars,
  withinTaste,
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
    for (const title of ["The 7½ Deaths of Evelyn Hardcastle", "The 7 ½ Deaths of Evelyn Hardcastle", "The 7 1/2 deaths of Evelyn Hardcastle"]) {
      expect(bookTitleKey(title, ["Stuart Turton"])).toBe("712deathsofevelynhardcastle|turton");
    }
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

  // Matt Dinniman's list as Open Library had it on 2026-12-27.
  const dinniman = (key: string, title: string, edition?: { title?: string; cover_i?: number; language?: string[] }) => ({
    ...doc, key: `/works/${key}`, title, author_name: ["Matt Dinniman"], cover_i: 15260319, editions: { docs: edition ? [{ key: "/books/OL1M", ...edition }] : [] },
  });

  it("leaves out translations filed as books of their own", () => {
    const works = parseOpenLibraryWorks({
      docs: [
        dinniman("OL1W", "Dungeon Crawler Carl", { title: "Dungeon Crawler Carl", language: ["eng"] }),
        dinniman("OL46085792W", "Carl el Mazmorrero", { title: "Carl el Mazmorrero" }),
        dinniman("OL3W", "Der gefräßige Grinder", { title: "Der gefräßige Grinder" }),
        dinniman("OL4W", "Carl", { title: "Carl", language: ["spa"] }),
        dinniman("OL5W", "__None__"),
        dinniman("OL6W", "The Grinding"),
        dinniman("OL7W", "Kaiju: Battlefield Surgeon", { title: "Kaiju: Battlefield Surgeon" }),
      ],
    });
    expect(works.map((w) => w.candidate.title)).toEqual(["Dungeon Crawler Carl", "The Grinding", "Kaiju: Battlefield Surgeon"]);
  });

  it("shows a work by its edition in the reader's language, not by its first cover", () => {
    const docs = [dinniman("OL44660264W", "Operation Bounce House", { title: "Operation Bounce House", cover_i: 15154427, language: ["eng"] })];
    expect(parseOpenLibraryWorks({ docs })[0].candidate.coverUrl).toContain("15154427");
  });

  it("names a work in the reader's language, and keeps English books for everybody", () => {
    const torre = dinniman("OL8W", "A Torre Negra", { title: "The Waste Lands", language: ["eng"] });
    expect(parseOpenLibraryWorks({ docs: [torre] })[0].candidate.title).toBe("The Waste Lands");
    const prince = dinniman("OL10263W", "Le petit prince", { title: "El Principito / The Little Prince", language: ["spa", "eng"] });
    expect(parseOpenLibraryWorks({ docs: [prince] })[0].candidate.title).toBe("Le petit prince");
    expect(parseOpenLibraryWorks({ docs: [dinniman("OL9W", "The Grinding", { title: "The Grinding", language: ["eng"] })] }, "spa")).toHaveLength(1);
    expect(parseOpenLibraryWorks({ docs: [dinniman("OL46085792W", "Carl el Mazmorrero", { title: "Carl el Mazmorrero" })] }, "spa")).toHaveLength(1);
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
    genres: [],
    social: null,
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

const card = (title: string, author: string, extra: Partial<Suggestion> = {}): Suggestion => ({
  key: matchKey(null, title, [author]),
  bookId: null,
  candidate: {
    title,
    subtitle: null,
    authors: [author],
    coverUrl: null,
    publishedYear: null,
    pageCount: null,
    isbn13: null,
    openLibraryId: null,
    googleBooksId: null,
  },
  reason: "",
  people: [],
  rating: null,
  pages: null,
  moods: [],
  genres: [],
  social: null,
  ...extra,
});

describe("seriesHint", () => {
  it("reads the common ways titles name a series", () => {
    expect(seriesHint("Words of Radiance (The Stormlight Archive, #2)")).toEqual({
      name: "The Stormlight Archive",
      position: 2,
    });
    expect(seriesHint("The Shadow Rising", "The Wheel of Time, Book 4")).toEqual({
      name: "The Wheel of Time",
      position: 4,
    });
    expect(seriesHint("The Great Hunt: Book Two of the Wheel of Time")).toEqual({ name: "Wheel of Time", position: 2 });
    expect(seriesHint("Mistborn #3")).toEqual({ name: "Mistborn", position: 3 });
    expect(seriesHint("The Hobbit")).toBeNull();
  });

  it("matches series names loosely", () => {
    expect(seriesKey("The Stormlight Archive")).toBe(seriesKey("Stormlight Archive Series"));
  });
});

describe("skipsAhead", () => {
  const progress = new Map([[seriesKey("Wheel of Time"), 2]]);
  it("allows first books and the next one, blocks later ones", () => {
    expect(skipsAhead({ name: "Mistborn", position: 1 }, progress)).toBe(false);
    expect(skipsAhead({ name: "The Wheel of Time", position: 3 }, progress)).toBe(false);
    expect(skipsAhead({ name: "The Wheel of Time", position: 5 }, progress)).toBe(true);
    expect(skipsAhead({ name: "Mistborn", position: 2 }, progress)).toBe(true);
    expect(skipsAhead(null, progress)).toBe(false);
  });
});

describe("variety", () => {
  it("keeps at most two books per author", () => {
    const row = [card("A", "X"), card("B", "X"), card("C", "Y"), card("D", "x")];
    expect(capPerAuthor(row).map((s) => s.candidate.title)).toEqual(["A", "B", "C"]);
  });

  it("mixes the same way for the same seed and keeps the best near the front", () => {
    const list = Array.from({ length: 20 }, (_, i) => i);
    const a = dailyMix(list, "me:2026-12-12");
    expect(dailyMix(list, "me:2026-12-12")).toEqual(a);
    expect([...a].sort((x, y) => x - y)).toEqual(list);
    a.forEach((v, i) => expect(Math.abs(v - i)).toBeLessThanOrEqual(6));
  });
});

describe("filters and taste", () => {
  const short = card("Short", "A", { genres: ["fantasy"], pages: 200 });
  const long = card("Long", "B", {
    genres: ["romance"],
    candidate: { ...card("Long", "B").candidate, pageCount: 600 },
  });
  const unknown = card("Unknown", "C");

  it("filters by genre and length", () => {
    expect(matchesFilters(short, { genre: "fantasy" })).toBe(true);
    expect(matchesFilters(long, { genre: "fantasy" })).toBe(false);
    expect(matchesFilters(long, { length: "long" })).toBe(true);
    expect(matchesFilters(unknown, { length: "short" })).toBe(false);
    expect(matchesFilters(unknown, {})).toBe(true);
  });

  it("drops avoided genres and books over the length cap", () => {
    expect(withinTaste(long, ["romance"], null)).toBe(false);
    expect(withinTaste(long, [], 500)).toBe(false);
    expect(withinTaste(short, [], 500)).toBe(true);
    expect(withinTaste(unknown, ["romance"], 300)).toBe(true);
  });
});

describe("socialLine", () => {
  it("names friends who want or loved a book", () => {
    expect(socialLine([{ display_name: "Sam Lee" }], [])).toBe("Sam wants to read it");
    expect(socialLine([], [{ display_name: "Maya", rating: 8 }])).toBe("Maya rated it 4★");
    expect(
      socialLine(
        [{ display_name: "Sam" }, { display_name: "Ava" }, { display_name: "Kim" }],
        [{ display_name: "Maya" }, { display_name: "Jo" }],
      ),
    ).toBe("Maya and Jo loved it · Sam, Ava and 1 more want to read it");
    expect(socialLine([], [])).toBeNull();
  });
});

describe("learnedLimits", () => {
  const e = (status: string, rating: number | null, genres: string[]) => ({ status, rating, genres });

  it("avoids a genre after two strikes that outweigh the likes", () => {
    const shelf = [
      e("did_not_finish", null, ["horror"]),
      e("finished", 3, ["horror", "thriller"]),
      e("finished", 9, ["thriller"]),
    ];
    expect(learnedLimits(shelf, [], []).avoid).toEqual(["horror"]);
  });

  it("forgives a genre the reader also loves, or picked themselves", () => {
    const shelf = [
      e("did_not_finish", null, ["fantasy"]),
      e("finished", 4, ["fantasy"]),
      e("finished", 10, ["fantasy"]),
    ];
    expect(learnedLimits(shelf, [], []).avoid).toEqual([]);
    const hated = [e("did_not_finish", null, ["romance"]), e("finished", 2, ["romance"])];
    expect(learnedLimits(hated, [], ["romance"]).avoid).toEqual([]);
  });

  it("counts unrated finished books as mild likes", () => {
    const shelf = [
      e("did_not_finish", null, ["mystery"]),
      e("did_not_finish", null, ["mystery"]),
      e("finished", null, ["mystery"]),
      e("finished", null, ["mystery"]),
    ];
    expect(learnedLimits(shelf, [], []).avoid).toEqual([]);
  });

  it("learns from Not for me reasons", () => {
    const limits = learnedLimits(
      [e("finished", 4, ["horror"])],
      [
        { reason: "genre", genres: ["horror"] },
        { reason: "length", pages: 720 },
        { reason: "length", pages: 540 },
        { reason: null, genres: ["romance"] },
      ],
      [],
    );
    expect(limits).toEqual({ avoid: ["horror"], maxPages: 539 });
  });
});

describe("isGradedReader", () => {
  it("catches graded readers and adaptations", () => {
    expect(isGradedReader("Oxford Bookworms Library The Canterville Ghost")).toBe(true);
    expect(isGradedReader("1984 (adaptation)")).toBe(true);
    expect(isGradedReader("A Scandal in Bohemia [adaptation]")).toBe(true);
    expect(isGradedReader("Dracula", "Penguin Readers Level 3")).toBe(true);
    expect(isGradedReader("Oxford Progressive English Readers")).toBe(true);
    expect(isOddEdition("1984 (adaptation)", null, ["graphic-novels"])).toBe(true);
  });
  it("leaves real books alone", () => {
    expect(isGradedReader("Dracula")).toBe(false);
    expect(isGradedReader("Anno Dracula")).toBe(false);
    expect(isGradedReader("The Scarlet Pimpernel")).toBe(false);
    expect(isGradedReader("Adaptation", "A Novel")).toBe(false);
  });
});

describe("authorsOwnWorks", () => {
  const work = (title: string, authors: string[], coverUrl: string | null = "c") => ({ candidate: { title, authors, coverUrl } });
  it("drops anthologies where the author is one of many", () => {
    const anthology = work("Mystery Stories of the Nineteenth Century", [
      "Robert Etty", "Wilkie Collins", "Elizabeth Gaskell", "Arthur Conan Doyle", "Bram Stoker",
    ]);
    const own = work("The Jewel of Seven Stars", ["Bram Stoker"]);
    expect(authorsOwnWorks([anthology, own], "Bram Stoker").map((w) => w.candidate.title)).toEqual(["The Jewel of Seven Stars"]);
  });
  it("keeps co-written books and puts books with a cover first", () => {
    const bare = work("Lair of the White Worm", ["Bram Stoker"], null);
    const cowritten = work("Dracula's Guest", ["bram stoker", "Someone Else"]);
    expect(authorsOwnWorks([bare, cowritten], "Bram Stoker").map((w) => w.candidate.title)).toEqual([
      "Dracula's Guest",
      "Lair of the White Worm",
    ]);
  });
});

describe("dismissedNote", () => {
  it("says what Discover does about it", () => {
    const by = { author: "Bram Stoker", pages: 480 };
    expect(dismissedNote({ later: true, reason: null, ...by })).toBe("Hidden for a month.");
    expect(dismissedNote({ later: false, reason: null, ...by })).toBe("It won't be suggested again.");
    expect(dismissedNote({ later: false, reason: "genre", ...by })).toBe("Fewer books like this from now on.");
    expect(dismissedNote({ later: false, reason: "length", ...by })).toBe("Under 480 pages from now on.");
    expect(dismissedNote({ later: false, reason: "author", ...by })).toBe("Nothing more by Bram Stoker.");
  });
});

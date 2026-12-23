import { describe, expect, it } from "vitest";
import { formatInviteCode, isWellFormedInviteCode, normalizeInviteCode } from "./invites";
import { containsProfanity, displayText, maskProfanity } from "./moderation";
import {
  addHardcoverReaders,
  cleanSearchResults,
  correctedQuery,
  dedupeCandidates,
  knownLabel,
  openLibraryPopularity,
  parseGoogleBooks,
  parseHardcoverSearch,
  parseOpenLibrary,
  prefixQuery,
  interleaveCandidates,
  searchCacheKey,
  tagKnownBooks,
  indexQueryKey,
  parseTitleIndexRows,
  titleIndexRows,
  toIsbn13,
  wholeWordMatch,
} from "./book-search";
import {
  clampPercent,
  defaultMode,
  describeProgress,
  formatDuration,
  parseDuration,
  parseProgressEntry,
  toClock,
  toPercent,
} from "./progress";
import { canSeeAnchor, effectivePosition, lockedMessage, replyAnchor } from "./spoilers";
import { usernameSchema } from "./usernames";

describe("progress", () => {
  it("converts pages, time and percent", () => {
    expect(toPercent({ kind: "page", page: 136, totalPages: 272 })).toBe(50);
    expect(toPercent({ kind: "time", positionSeconds: 9000, totalSeconds: 36000 })).toBe(25);
    expect(toPercent({ kind: "percent", percent: 33.333 })).toBe(33.33);
    expect(toPercent({ kind: "page", page: 400, totalPages: 272 })).toBe(100);
    expect(() => toPercent({ kind: "page", page: 1, totalPages: 0 })).toThrow();
  });

  it("clamps junk", () => {
    expect(clampPercent(Number.NaN)).toBe(0);
    expect(clampPercent(-5)).toBe(0);
  });

  it("parses and formats durations", () => {
    expect(parseDuration("1:02:03")).toBe(3723);
    expect(parseDuration("4:30")).toBe(16200);
    expect(parseDuration("45m")).toBe(2700);
    expect(parseDuration("3h 20m")).toBe(12000);
    expect(parseDuration("12:75")).toBeNull();
    expect(parseDuration("soon")).toBeNull();
    expect(formatDuration(12000)).toBe("3h 20m");
  });

  it("describes progress per format", () => {
    expect(describeProgress("audiobook", 42.7)).toBe("42% listened");
    expect(describeProgress("physical", 100)).toBe("Finished");
    expect(describeProgress(null, 0)).toBe("Not started");
  });
});

describe("spoilers", () => {
  it("mirrors the database gate", () => {
    expect(effectivePosition(null)).toBe(0);
    expect(canSeeAnchor(0, null)).toBe(true);
    expect(canSeeAnchor(60, { percent: 25, finished: false, spoilerShield: true })).toBe(false);
    expect(canSeeAnchor(60, { percent: 25, finished: false, spoilerShield: false })).toBe(true);
    expect(canSeeAnchor(60, { percent: 25, finished: true, spoilerShield: true })).toBe(true);
    expect(replyAnchor(0, 60)).toBe(60);
  });

  it("explains what's locked", () => {
    expect(lockedMessage(0, null)).toBeNull();
    expect(lockedMessage(3, 59.2)).toBe("3 comments further ahead, the next at 60%. Keep reading to unlock.");
  });
});

describe("moderation", () => {
  it("masks whole words only", () => {
    expect(maskProfanity("What the shit")).toBe("What the s•••");
    expect(maskProfanity("Scunthorpe and Dickens")).toBe("Scunthorpe and Dickens");
    // Capitalized, these are titles and authors; in lower case they are still masked.
    expect(maskProfanity("Moby-Dick by Melville, then Philip K. Dick")).toBe("Moby-Dick by Melville, then Philip K. Dick");
    expect(maskProfanity("The Gentleman Bastard books")).toBe("The Gentleman Bastard books");
    expect(maskProfanity("don't be a dick, you bastard")).toBe("don't be a d•••, you b••••••");
    expect(containsProfanity("I loved Moby-Dick")).toBe(false);
    expect(containsProfanity("bastard!")).toBe(true);
    expect(containsProfanity("lovely")).toBe(false);
    expect(displayText("shit", false)).toBe("shit");
  });
});

describe("invites and usernames", () => {
  it("normalises codes", () => {
    expect(normalizeInviteCode(" abcde-fgh23 ")).toBe("ABCDEFGH23");
    expect(isWellFormedInviteCode("abcde-fgh23")).toBe(true);
    expect(isWellFormedInviteCode("ABCDEFGHI0")).toBe(false);
    expect(formatInviteCode("ABCDEFGH23")).toBe("ABCDE-FGH23");
  });

  it("validates usernames", () => {
    expect(usernameSchema.parse(" Connor_A ")).toBe("connor_a");
    expect(usernameSchema.safeParse("no").success).toBe(false);
    expect(usernameSchema.safeParse("has space").success).toBe(false);
  });
});

describe("progress entry", () => {
  it("parses pages, time and percent", () => {
    expect(parseProgressEntry("page", "136", "272")).toMatchObject({ percent: 50, page: 136, totalPages: 272 });
    expect(parseProgressEntry("time", "2:30", "10h")).toMatchObject({ percent: 25, positionSeconds: 9000, totalSeconds: 36000 });
    expect(parseProgressEntry("percent", "42%", null)).toMatchObject({ percent: 42, page: null });
    expect(parseProgressEntry("left", "7h 30m", "10h")).toMatchObject({ percent: 25, positionSeconds: 9000, totalSeconds: 36000 });
  });

  it("explains bad input", () => {
    expect(parseProgressEntry("page", "300", "272")).toHaveProperty("error");
    expect(parseProgressEntry("page", "12", "")).toHaveProperty("error");
    expect(parseProgressEntry("time", "soon", "10:00")).toHaveProperty("error");
    expect(parseProgressEntry("left", "11h", "10h")).toHaveProperty("error");
    expect(parseProgressEntry("percent", "140", null)).toHaveProperty("error");
  });

  it("picks a mode per format and formats clocks", () => {
    expect(defaultMode("audiobook")).toBe("left");
    expect(defaultMode("ebook")).toBe("percent");
    expect(defaultMode(null)).toBe("page");
    expect(toClock(3725)).toBe("1:02");
  });
});

describe("book search", () => {
  it("validates and converts ISBNs", () => {
    expect(toIsbn13("0-306-40615-2")).toBe("9780306406157");
    expect(toIsbn13("978-0-306-40615-7")).toBe("9780306406157");
    expect(toIsbn13("9780306406158")).toBeNull();
    expect(toIsbn13("123")).toBeNull();
  });

  it("normalises Open Library results", () => {
    const [book] = parseOpenLibrary({
      docs: [
        {
          key: "/works/OL20048417W",
          title: "Piranesi",
          author_name: ["Susanna Clarke"],
          first_publish_year: 2020,
          cover_i: 10450129,
          number_of_pages_median: 272,
          isbn: ["0306406152", "9781635575637"],
        },
        { key: "/works/x" },
      ],
    });
    expect(book).toEqual({
      title: "Piranesi",
      subtitle: null,
      authors: ["Susanna Clarke"],
      coverUrl: "https://covers.openlibrary.org/b/id/10450129-L.jpg",
      publishedYear: 2020,
      pageCount: 272,
      isbn13: "9781635575637",
      openLibraryId: "OL20048417W",
      googleBooksId: null,
    });
    expect(parseOpenLibrary({ nope: true })).toEqual([]);
    // Discs of an audiobook, volumes of a set: not pages.
    const pagesOf = (n: number) => parseOpenLibrary({ docs: [{ key: "/works/OL1W", title: "The 7 ½ Deaths", number_of_pages_median: n }] })[0].pageCount;
    expect([1, 7, 8, 480].map(pagesOf)).toEqual([null, null, 8, 480]);
  });

  it("normalises Google Books results and upgrades covers to https", () => {
    const [book] = parseGoogleBooks({
      items: [
        {
          id: "abc123",
          volumeInfo: {
            title: "Piranesi",
            authors: ["Susanna Clarke"],
            publishedDate: "2020-09-15",
            pageCount: 245,
            industryIdentifiers: [{ type: "ISBN_10", identifier: "0306406152" }],
            imageLinks: { thumbnail: "http://books.google.com/x.jpg" },
          },
        },
      ],
    });
    expect(book).toMatchObject({ googleBooksId: "abc123", publishedYear: 2020, isbn13: "9780306406157", coverUrl: "https://books.google.com/x.jpg" });
  });

  it("drops duplicates", () => {
    const base = parseOpenLibrary({ docs: [{ key: "/works/a", title: "Piranesi", author_name: ["Susanna Clarke"] }] })[0];
    expect(dedupeCandidates([base, { ...base, openLibraryId: "b" }])).toHaveLength(1);
  });

  describe("cleaning up results", () => {
    const doc = (key: string, title: string, author: string | null, readers: number, cover = 1) => ({
      key: `/works/${key}`,
      title,
      ...(author ? { author_name: [author] } : {}),
      ...(cover ? { cover_i: cover } : {}),
      readinglog_count: readers,
      edition_count: 1,
    });
    const search = (query: string, docs: object[], limit = 12) => {
      const json = { docs };
      return cleanSearchResults(query, parseOpenLibrary(json), { popularity: openLibraryPopularity(json), limit }).map(
        (c) => `${c.title} / ${c.authors[0] ?? "-"}`,
      );
    };

    it("shows a book once, keeping the copy readers know", () => {
      const found = search("fourth wing", [
        doc("a", "Fourth Wing", null, 1, 0),
        doc("b", "Fourth Wing", "Rebecca Yarros", 3626),
        doc("c", "Fourth Wing", "Entangled Publishing", 0),
        doc("d", "Fourth Wing (Special Edition)", "Rebecca Yarros", 4),
        doc("e", "Fourth Wing: A Novel", "Rebecca Yarros", 2),
        doc("f", "Onyx Storm", "Rebecca Yarros", 1123),
      ]);
      expect(found).toEqual(["Fourth Wing / Rebecca Yarros", "Onyx Storm / Rebecca Yarros"]);
    });

    it("keeps another book with the same title, and an obscure one when its author was typed", () => {
      const docs = [
        doc("a", "The Hobbit", "J.R.R. Tolkien", 5549),
        doc("b", "The Hobbit", "Charles Dixon", 150),
        doc("c", "The Hobbit", "Jude Fisher", 13),
      ];
      expect(search("the hobbit", docs)).toEqual(["The Hobbit / J.R.R. Tolkien", "The Hobbit / Charles Dixon"]);
      expect(search("the hobbit jude fisher", docs)).toContain("The Hobbit / Jude Fisher");
    });

    it("leaves out summaries and study guides unless asked for", () => {
      const docs = [
        doc("a", "Summary of Andy Weir's Project Hail Mary", "Irb Media", 1),
        doc("b", "Study Guide: Project Hail Mary", "SuperSummary", 60),
        doc("c", "Project Hail Mary", "Andy Weir", 1608),
        doc("d", "WorkBook For Project Hail Mary", "Anis Idi", 1),
      ];
      expect(search("project hail mary", docs)).toEqual(["Project Hail Mary / Andy Weir"]);
      expect(search("project hail mary study guide", docs)[0]).toBe("Study Guide: Project Hail Mary / SuperSummary");
    });

    it("puts the best-known match first, sets after single books, and drops loose hits", () => {
      const found = search("dune", [
        doc("a", "Dune Messiah", "Frank Herbert", 951),
        doc("b", "Go Ask Alice", "Beatrice Sparks", 917),
        doc("c", "The Great Dune Trilogy", "Frank Herbert", 2000),
        doc("d", "Dune", "Frank Herbert", 4699),
      ]);
      expect(found.map((t) => t.split(" / ")[0])).toEqual(["Dune", "Dune Messiah", "The Great Dune Trilogy"]);
    });

    it("keeps a matching author's other books, and everything when nothing matches (a typo)", () => {
      const docs = [doc("a", "Fourth Wing", "Rebecca Yarros", 3626), doc("b", "Onyx Storm", "Rebecca Yarros", 1123), doc("c", "Macbeth", "William Shakespeare", 1560)];
      expect(search("fourth wing", docs)).toEqual(["Fourth Wing / Rebecca Yarros", "Onyx Storm / Rebecca Yarros"]);
      expect(search("forth wing", docs)).toHaveLength(3);
    });

    it("drops coverless rows nobody shelved when there are real matches", () => {
      const docs = [
        doc("a", "Red Rising", "Pierce Brown", 900),
        doc("b", "Golden Son", "Pierce Brown", 500),
        doc("c", "Morning Star", "Pierce Brown", 400),
        doc("d", "Red Rising Sampler", "Pierce Brown", 0, 0),
      ];
      expect(search("pierce brown", docs)).toHaveLength(3);
      expect(search("pierce brown", [doc("e", "Red Rising Sampler", "Pierce Brown", 0, 0)])).toHaveLength(1);
    });

    it("matches on the work's own title and ignores small words", () => {
      const json = {
        docs: [
          { ...doc("a", "1984 (adaptation)", "Michael Dean", 505) },
          { ...doc("b", "1984", "George Orwell", 9392), editions: { docs: [{ title: "Nineteen Eighty-Four", language: ["eng"] }] } },
          doc("c", "Pride & Prejudice", "Jane Austen", 8528),
          doc("d", "Pride and Prejudice", "Jane Austen", 438),
        ],
      };
      const run = (q: string) => cleanSearchResults(q, parseOpenLibrary(json), { popularity: openLibraryPopularity(json) }).map((c) => c.title);
      expect(run("1984")[0]).toBe("Nineteen Eighty-Four");
      expect(run("pride and prejudice")).toEqual(["Pride & Prejudice"]);
    });

    it("keeps the copy already in Book Worms and tags it", () => {
      const json = { docs: [doc("a", "Fourth Wing", "Rebecca Yarros", 3626), doc("b", "Fourth Wing", "Rebecca Yarros", 4), doc("c", "Onyx Storm", "Rebecca Yarros", 1123)] };
      const found = cleanSearchResults("fourth wing", parseOpenLibrary(json), {
        popularity: openLibraryPopularity(json),
        known: new Map([["ol:b", { shelf: null, readers: 2 }], ["ol:c", { shelf: "reading", readers: 0 }]]),
      });
      expect(found.map((c) => [c.openLibraryId, c.shelf ?? null, c.knownReaders ?? null])).toEqual([
        ["b", null, 2],
        ["c", "reading", 0],
      ]);
    });

    it("words the tag for a book already in Book Worms", () => {
      expect(knownLabel({ shelf: "reading", knownReaders: 3 })).toBe("In your Library");
      expect(knownLabel({ shelf: null, knownReaders: 1 })).toBe("1 person you know has this");
      expect(knownLabel({ knownReaders: 4 })).toBe("4 people you know have this");
      expect(knownLabel({})).toBeNull();
    });

    it("reads Hardcover's search answer in any of its shapes", () => {
      const document = { title: "Project Hail Mary", author_names: ["Andy Weir"], isbns: ["9780593135204", "bad"], users_count: 30000 };
      const hit = { title: "Project Hail Mary", authors: ["Andy Weir"], isbns: ["9780593135204"], readers: 30000 };
      expect(parseHardcoverSearch({ hits: [{ document }] })).toEqual([hit]);
      expect(parseHardcoverSearch(JSON.stringify([document]))).toEqual([hit]);
      expect(parseHardcoverSearch("not json")).toEqual([]);
      expect(parseHardcoverSearch(null)).toEqual([]);
    });

    it("lifts the book Hardcover's readers know above a lookalike", () => {
      const json = { docs: [doc("a", "The Martian", "George du Maurier", 40), doc("b", "The Martian", "Andy Weir", 30)] };
      const candidates = parseOpenLibrary(json);
      const popularity = openLibraryPopularity(json);
      addHardcoverReaders(candidates, popularity, [{ title: "The Martian", authors: ["Andy Weir"], isbns: [], readers: 50000 }]);
      expect(popularity.get("b")?.hardcover).toBe(50000);
      expect(popularity.get("a")?.hardcover).toBeUndefined();
      expect(cleanSearchResults("the martian", candidates, { popularity })[0].authors[0]).toBe("Andy Weir");
    });

    it("suggests what was meant only when nothing matched", () => {
      const json = { docs: [doc("a", "Daily Planner 2022", "Justo M", 0)] };
      const hits = [{ title: "Harry Potter and the Sorcerer's Stone", authors: ["J.K. Rowling"], isbns: [], readers: 90000 }];
      const run = (q: string, h = hits, j = json) => correctedQuery(q, parseOpenLibrary(j), openLibraryPopularity(j), h);
      expect(run("hary poter")).toBe("Harry Potter and the Sorcerer's Stone J.K. Rowling");
      expect(run("daily planner")).toBeNull();
      expect(run("hary poter", [{ ...hits[0], readers: 3 }])).toBeNull();
      expect(run("9781635575637")).toBeNull();
      expect(run("hary poter", [])).toBeNull();
    });

    it("matches a title with an apostrophe when it was typed without one", () => {
      // Sean's search, 2026-12-19: Robin Hobb's book was dropped as a loose hit.
      const docs = [
        doc("a", "Assassin's Apprentice", "Robin Hobb", 436),
        doc("b", "Assassin's apprentice", "Susan Vaught", 8),
        doc("c", "Assassins' Apprentice", "Scott Baron", 0),
        doc("d", "Grimalkin, the witch assassin", "Joseph Delaney", 26),
      ];
      expect(search("assassins apprentice", docs)[0]).toBe("Assassin's Apprentice / Robin Hobb");
      expect(search("assassin's apprentice", docs)[0]).toBe("Assassin's Apprentice / Robin Hobb");
      expect(search("assassins apprentice", docs)).not.toContain("Grimalkin, the witch assassin / Joseph Delaney");
      expect(search("enders game", [doc("e", "Ender’s Game", "Orson Scott Card", 3000)])).toEqual(["Ender’s Game / Orson Scott Card"]);
    });

    it("counts the last word as found only when a result has it as a whole word", () => {
      const json = { docs: [doc("a", "Tim O'Brien's Roadside Pics & Picks", "Tim O'Brien", 0)] };
      const loose = parseOpenLibrary(json);
      const popularity = openLibraryPopularity(json);
      // "pic" only starts "pics": wait for the as-you-type search (Roadside Picnic).
      expect(wholeWordMatch("roadside pic", loose, popularity)).toBe(false);
      expect(wholeWordMatch("roadside pics", loose, popularity)).toBe(true);
      const picnic = parseOpenLibrary({ docs: [doc("b", "Roadside Picnic", "Arkady Strugatsky", 341)] });
      expect(wholeWordMatch("roadside picnic", picnic)).toBe(true);
      expect(wholeWordMatch("assassins apprentice", parseOpenLibrary({ docs: [doc("c", "Assassin's Apprentice", "Robin Hobb", 436)] }))).toBe(true);
      expect(wholeWordMatch("the", loose)).toBe(false);
    });

    it("searches for a half-typed last word as the start of a word", () => {
      expect(prefixQuery("Doctor slee")).toBe("title:(doctor slee*)");
      expect(prefixQuery("docto")).toBe("title:(docto*)");
      expect(prefixQuery("carl's doom")).toBe("title:(carl s doom*)");
      // Only letters and digits reach the catalog's query syntax.
      expect(prefixQuery('dune) OR "xyz')).toBe("title:(dune or xyz*)");
      expect(prefixQuery("doctor sl")).toBe("doctor");
      expect(prefixQuery("do")).toBeNull();
      expect(prefixQuery("doctor sleep ")).toBeNull();
      expect(prefixQuery("9781635575637")).toBeNull();
      expect(prefixQuery("1984")).toBeNull();
    });

    it("merges the exact and as-you-type results without repeats", () => {
      const [a, b, c] = parseOpenLibrary({ docs: [doc("a", "A", "X", 1), doc("b", "B", "X", 1), doc("c", "C", "X", 1)] });
      expect(interleaveCandidates([a, b], [b, c]).map((x) => x.title)).toEqual(["A", "B", "C"]);
      expect(interleaveCandidates([], [c]).map((x) => x.title)).toEqual(["C"]);
    });

    it("leaves an ISBN search alone", () => {
      const found = search("9781635575637", [doc("a", "Summary of Piranesi", "Someone", 0, 0)]);
      expect(found).toEqual(["Summary of Piranesi / Someone"]);
    });
  });
});

describe("saved book searches", () => {
  it("keys a search by what was typed, tidied, per language", () => {
    expect(searchCacheKey("  Doctor   Sleep", "eng")).toBe("eng|doctor sleep");
    // A trailing space means the last word is finished, which searches differently.
    expect(searchCacheKey("doctor ", "eng")).toBe("eng|doctor ");
    expect(searchCacheKey("doctor", "fre")).toBe("fre|doctor");
    expect(searchCacheKey(" d ", "eng")).toBeNull();
  });

  it("tags a saved answer with what this reader has, without changing the saved copy", () => {
    const saved = [
      { title: "Doctor Sleep", subtitle: null, authors: ["Stephen King"], coverUrl: null, publishedYear: 2013, pageCount: 531, isbn13: null, openLibraryId: "OL1W", googleBooksId: null },
      { title: "The Shining", subtitle: null, authors: ["Stephen King"], coverUrl: null, publishedYear: 1977, pageCount: 447, isbn13: null, openLibraryId: "OL2W", googleBooksId: null },
    ];
    const tagged = tagKnownBooks(saved, new Map([["ol:OL1W", { shelf: "reading", readers: 2 }]]));
    expect(tagged[0]).toMatchObject({ shelf: "reading", knownReaders: 2 });
    expect(tagged[1]).toBe(saved[1]);
    expect(saved[0]).not.toHaveProperty("shelf");
  });
});

describe("our own title index", () => {
  const book = (title: string, author: string, id: string, extra: object = {}) => ({
    title, subtitle: null, authors: author ? [author] : [], coverUrl: "https://covers.openlibrary.org/b/id/1-L.jpg",
    publishedYear: 2013, pageCount: 531, isbn13: null, openLibraryId: id, googleBooksId: null, ...extra,
  });

  it("reduces what was typed to plain words, and skips ISBNs and single letters", () => {
    expect(indexQueryKey("  Doctor   Slee")).toBe("doctor slee");
    expect(indexQueryKey("Les Misérables")).toBe("les miserables");
    expect(indexQueryKey("d")).toBeNull();
    expect(indexQueryKey("9781635575637")).toBeNull();
    expect(indexQueryKey("it")).toBe("it");
  });

  it("indexes the books people read from a search answer, and nothing else", () => {
    const popularity = new Map([
      ["OL1W", { readers: 4000, editions: 30, title: "Doctor Sleep", hardcover: 900 }],
      ["OL2W", { readers: 2, editions: 1, title: "Doctor Sleep" }],
      ["OL3W", { readers: 500, editions: 3, title: "Summary of Doctor Sleep" }],
      ["OL4W", { readers: 500, editions: 3, title: "Nobody" }],
    ]);
    const rows = titleIndexRows(
      [
        book("Doctor Sleep", "Stephen King", "OL1W"),
        book("Doctor Sleep", "Somebody Else", "OL2W"),
        book("Summary of Doctor Sleep", "Quick Reads", "OL3W"),
        book("Nobody", "", "OL4W"),
        book("From Google", "Some Author", null as unknown as string),
      ],
      popularity,
      "eng",
    );
    expect(rows).toHaveLength(1);
    expect(rows[0]).toMatchObject({ key: "eng|ol:OL1W", lang: "eng", readers: 4900, search_key: "doctor sleep stephen king", open_library_id: "OL1W" });
  });

  it("turns index rows back into results, one per title and author", () => {
    const rows = [
      { key: "eng|ol:OL1W", title: "Doctor Sleep", subtitle: null, authors: ["Stephen King"], cover_url: "https://x/a.jpg", published_year: 2013, page_count: 531, isbn13: "9781451698855", open_library_id: "OL1W", google_books_id: null, readers: 4900 },
      { key: "eng|ol:OL5W", title: "Doctor Sleep: A Novel", subtitle: null, authors: ["Stephen King"], cover_url: null, published_year: null, page_count: null, isbn13: null, open_library_id: "OL5W", google_books_id: null, readers: 10 },
      { key: "eng|ol:OL6W", title: "", authors: [] },
    ];
    const results = parseTitleIndexRows(rows);
    expect(results).toHaveLength(1);
    expect(results[0]).toMatchObject({ title: "Doctor Sleep", authors: ["Stephen King"], coverUrl: "https://x/a.jpg", openLibraryId: "OL1W", isbn13: "9781451698855", publishedYear: 2013 });
    expect(parseTitleIndexRows(null)).toEqual([]);
  });
});

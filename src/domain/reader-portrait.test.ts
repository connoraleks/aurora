import { describe, expect, it } from "vitest";
import {
  PORTRAIT_MIN_BOOKS,
  formatShares,
  hasPortrait,
  leadingDayPart,
  leadingGenre,
  parsePortrait,
  portraitFacts,
  portraitHeadline,
  portraitLines,
  portraitNumbers,
  type ReaderPortrait,
} from "./reader-portrait";
import { portraitCardData, portraitCardLine } from "./share-card";

/** What reader_portrait() sends for a well-read night owl. The iPhone tests read the same numbers. */
const RAW = {
  books: 133,
  genres: [
    { slug: "fantasy", books: 48 },
    { slug: "mystery", books: 21 },
    { slug: "romance", books: 12 },
  ],
  genre_books: 120,
  formats: { physical: 71, ebook: 19, audiobook: 39 },
  length: { median_pages: 352, books: 118 },
  series: { started: 14, continued: 9, completed: 4, books: 61 },
  pace: { median_days: 9, dated_books: 80, last_year: 27 },
  hours: { morning: 12, afternoon: 20, evening: 60, night: 140, days: 190, weekend_days: 70 },
  dates_hidden: false,
};

const portrait = (over: Partial<ReaderPortrait> = {}): ReaderPortrait => ({ ...parsePortrait(RAW)!, ...over });
const fact = (p: ReaderPortrait, key: string) => portraitFacts(p).find((f) => f.key === key)?.value ?? null;

describe("reader portrait", () => {
  it("reads what the database sends, and nothing from junk", () => {
    const p = parsePortrait(RAW)!;
    expect(p.books).toBe(133);
    expect(p.genres.map((g) => g.slug)).toEqual(["fantasy", "mystery", "romance"]);
    expect(p.length).toEqual({ medianPages: 352, books: 118 });
    expect(p.pace).toEqual({ medianDays: 9, datedBooks: 80, lastYear: 27 });
    expect(p.hours?.night).toBe(140);
    expect(parsePortrait(null)).toBeNull();
    expect(parsePortrait("portrait")).toBeNull();
    const odd = parsePortrait({ books: "many", genres: [{ slug: "knitting", books: 4 }, { slug: "poetry", books: -1 }, 7], formats: null, pace: null, hours: null })!;
    expect(odd).toMatchObject({ books: 0, genres: [], formats: { physical: 0, ebook: 0, audiobook: 0 }, length: null, pace: null, hours: null, datesHidden: false });
  });

  it("needs three finished books", () => {
    expect(PORTRAIT_MIN_BOOKS).toBe(3);
    expect(hasPortrait(null)).toBe(false);
    expect(hasPortrait(portrait({ books: 2 }))).toBe(false);
    expect(hasPortrait(portrait({ books: 3 }))).toBe(true);
  });

  it("sets a few numbers big, and leaves the lines what they don't say", () => {
    expect(portraitNumbers(portrait())).toEqual([
      { value: "27", label: "in the last year" },
      { value: "350", label: "pages a book" },
      { value: "9", label: "days a book" },
      { value: "4", label: "series finished" },
    ]);
    expect(portraitLines(portrait()).map((f) => f.key)).toEqual(["genres", "when"]);
    const quiet = portrait({ length: { medianPages: 352, books: 2 }, pace: { medianDays: 1, datedBooks: 3, lastYear: 0 }, series: { started: 4, continued: 3, completed: 0, books: 9 } });
    expect(portraitNumbers(quiet)).toEqual([{ value: "1", label: "day a book" }]);
    expect(portraitLines(quiet).map((f) => f.key)).toContain("series");
    expect(portraitNumbers(portrait({ length: null, pace: null, series: { started: 0, continued: 0, completed: 0, books: 0 } }))).toEqual([]);
  });

  it("writes the whole card for a well-read night owl", () => {
    const p = portrait();
    expect(portraitHeadline(p)).toBe("Night-owl fantasy reader");
    expect(portraitFacts(p)).toEqual([
      { key: "genres", label: "Top genres", value: "Fantasy, Mystery, Romance" },
      { key: "formats", label: "Format", value: "Paper 55% · Audiobook 30% · Ebook 14%" },
      { key: "when", label: "When", value: "Mostly late at night" },
      { key: "pace", label: "Pace", value: "About 9 days a book · 27 books in the last year" },
      { key: "length", label: "Length", value: "Around 350 pages a book" },
      { key: "series", label: "Series", value: "Series finisher: 4 read start to finish" },
    ]);
  });

  it("names a genre only when the reader leans to it", () => {
    expect(leadingGenre(portrait())).toBe("fantasy");
    // One book of a kind isn't a lean, and neither is under three in ten.
    expect(leadingGenre(portrait({ genres: [{ slug: "poetry", books: 1 }], genreBooks: 1 }))).toBeNull();
    expect(leadingGenre(portrait({ genres: [{ slug: "poetry", books: 5 }], genreBooks: 20 }))).toBeNull();
    expect(leadingGenre(portrait({ genres: [{ slug: "poetry", books: 6 }], genreBooks: 20 }))).toBe("poetry");
    expect(portraitHeadline(portrait({ genres: [], genreBooks: 0 }))).toBe("Night-owl reader");
    expect(portraitHeadline(portrait({ hours: null }))).toBe("Fantasy reader");
    expect(portraitHeadline(portrait({ hours: null, genres: [], genreBooks: 0 }))).toBe("Wide-ranging reader");
    expect(portraitHeadline(portrait({ genres: [{ slug: "science-fiction", books: 9 }], genreBooks: 10, hours: { morning: 9, afternoon: 0, evening: 0, night: 0, days: 9, weekendDays: 1 } }))).toBe(
      "Early-bird science fiction reader",
    );
  });

  it("says when they read only with enough days behind it", () => {
    const hours = (morning: number, afternoon: number, evening: number, night: number, days: number, weekendDays: number) => ({ morning, afternoon, evening, night, days, weekendDays });
    expect(leadingDayPart(portrait({ hours: hours(1, 1, 1, 1, 4, 0) }))).toBeNull();
    expect(leadingDayPart(portrait({ hours: hours(2, 2, 2, 2, 8, 0) }))).toBeNull();
    expect(leadingDayPart(portrait({ hours: hours(0, 1, 4, 0, 5, 0) }))).toBe("evening");
    expect(fact(portrait({ hours: hours(2, 2, 2, 2, 8, 0) }), "when")).toBe("At all hours");
    expect(fact(portrait({ hours: hours(2, 2, 2, 2, 8, 4) }), "when")).toBe("Weekends most of all");
    expect(fact(portrait({ hours: hours(0, 9, 1, 0, 10, 5) }), "when")).toBe("Mostly in the afternoon, weekends most of all");
    expect(fact(portrait({ hours: hours(8, 0, 0, 0, 8, 1) }), "when")).toBe("Mostly in the morning");
    expect(fact(portrait({ hours: hours(1, 0, 1, 0, 2, 2) }), "when")).toBeNull();
    expect(fact(portrait({ hours: null }), "when")).toBeNull();
  });

  it("shows how they read as whole percents, rounded down, biggest first", () => {
    expect(formatShares(portrait()).map((s) => [s.label, s.percent])).toEqual([
      ["Paper", 55],
      ["Audiobook", 30],
      ["Ebook", 14],
    ]);
    expect(fact(portrait({ formats: { physical: 0, ebook: 0, audiobook: 7 } }), "formats")).toBe("Audiobook 100%");
    expect(formatShares(portrait({ formats: { physical: 1, ebook: 1, audiobook: 0 } }))).toEqual([]);
  });

  it("counts what was followed with the audiobook as audiobook", () => {
    // Three ebooks, one of them read with the audiobook all the way through, one for half of it.
    const p = parsePortrait({ ...RAW, formats: { physical: 0, ebook: 3, audiobook: 0 }, format_parts: { physical: 0, ebook: 1500, audiobook: 1500 } })!;
    expect(formatShares(p).map((s) => [s.label, s.percent])).toEqual([
      ["Ebook", 50],
      ["Audiobook", 50],
    ]);
    // Still three whole books' worth before it says anything.
    expect(formatShares({ ...p, formatParts: { physical: 0, ebook: 1500, audiobook: 1499 } })).toEqual([]);
  });

  it("describes pace, length and series from what's known", () => {
    expect(fact(portrait({ pace: { medianDays: 1, datedBooks: 5, lastYear: 1 } }), "pace")).toBe("A book in a day · 1 book in the last year");
    expect(fact(portrait({ pace: { medianDays: 12, datedBooks: 2, lastYear: 0 } }), "pace")).toBeNull();
    expect(fact(portrait({ pace: { medianDays: null, datedBooks: 0, lastYear: 1204 } }), "pace")).toBe("1,204 books in the last year");
    expect(fact(portrait({ pace: null }), "pace")).toBeNull();

    expect(fact(portrait({ length: { medianPages: 184, books: 9 } }), "length")).toBe("Quick reads, around 180 pages");
    expect(fact(portrait({ length: { medianPages: 612, books: 9 } }), "length")).toBe("Long reads, around 610 pages");
    expect(fact(portrait({ length: { medianPages: 300, books: 2 } }), "length")).toBeNull();
    expect(fact(portrait({ length: null }), "length")).toBeNull();

    expect(fact(portrait({ series: { started: 5, continued: 3, completed: 0, books: 12 } }), "series")).toBe("Sticks with a series: past book one in 3 of 5");
    expect(fact(portrait({ series: { started: 6, continued: 1, completed: 0, books: 7 } }), "series")).toBe("Series sampler: 6 started");
    expect(fact(portrait({ books: 40, series: { started: 1, continued: 0, completed: 0, books: 1 } }), "series")).toBe("Mostly standalones");
    expect(fact(portrait({ books: 4, series: { started: 0, continued: 0, completed: 0, books: 0 } }), "series")).toBeNull();
  });

  it("gives the share picture the same words, and nothing before three books", () => {
    const card = portraitCardData(portrait())!;
    expect(card.headline).toBe("Night-owl fantasy reader");
    expect(card.facts).toHaveLength(6);
    expect(card.facts[0]).toEqual({ label: "Top genres", value: "Fantasy, Mystery, Romance" });
    expect(portraitCardLine(card)).toBe("From 133 books read");
    expect(portraitCardData(portrait({ books: 2 }))).toBeNull();
    expect(portraitCardData(null)).toBeNull();
  });
});

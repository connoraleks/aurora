import { formatShares, hasPortrait, parsePortrait, portraitHeadline, portraitLines, portraitNumbers } from "./reader-portrait";
import { ask, type SharedCases } from "./shared-cases-ask";

// The card the app writes about a reader (shared-cases.ts says what these are for).

const READER = {
  books: 133,
  genres: [
    { slug: "fantasy", books: 48 },
    { slug: "mystery", books: 21 },
    { slug: "romance", books: 12 },
  ],
  genre_books: 120,
  formats: { physical: 71, ebook: 19, audiobook: 39 },
  format_parts: null,
  length: { median_pages: 352, books: 118 },
  series: { started: 14, continued: 9, completed: 4, books: 61 },
  pace: { median_days: 9, dated_books: 80, last_year: 27 },
  hours: { morning: 12, afternoon: 20, evening: 60, night: 140, days: 190, weekend_days: 70 },
  dates_hidden: false,
};

const hours = (morning: number, afternoon: number, evening: number, night: number, days: number, weekend_days: number) => ({ hours: { morning, afternoon, evening, night, days, weekend_days } });
const series = (started: number, continued: number, completed: number, books: number) => ({ series: { started, continued, completed, books } });
const length = (median_pages: number, books: number) => ({ length: { median_pages, books } });
const pace = (median_days: number | null, dated_books: number, last_year: number) => ({ pace: { median_days, dated_books, last_year } });
const genres = (genre_books: number, ...read: [string, number][]) => ({ genre_books, genres: read.map(([slug, books]) => ({ slug, books })) });

const CHANGES: Record<string, unknown>[] = [
  {},
  { books: 2 },
  { books: 3 },
  { dates_hidden: true },
  // The genre they lean to: two books and three in ten.
  genres(20, ["science-fiction", 6]),
  genres(21, ["science-fiction", 6]),
  genres(1, ["poetry", 1]),
  genres(0),
  // Only the database's own genres, and three of them.
  genres(40, ["knitting", 30], ["children", 9], ["history", 8], ["nature", 7], ["travel", 6]),
  // When they read: four in ten, from five days.
  hours(2, 1, 1, 0, 4, 0),
  hours(2, 1, 1, 1, 5, 1),
  hours(2, 2, 1, 0, 5, 1),
  hours(3, 3, 2, 2, 10, 5),
  hours(1, 5, 1, 1, 8, 4),
  hours(1, 1, 5, 1, 8, 2),
  hours(5, 1, 1, 1, 6, 6),
  hours(0, 0, 0, 0, 4, 1),
  hours(0, 0, 0, 0, 7, 4),
  { hours: null },
  { hours: null, ...genres(9, ["horror", 1]) },
  // How they read.
  { formats: { physical: 1, ebook: 1, audiobook: 0 } },
  { formats: { physical: 0, ebook: 3, audiobook: 0 } },
  { formats: { physical: 5, ebook: 5, audiobook: 5 } },
  { format_parts: { physical: 71000, ebook: 18500, audiobook: 39500 } },
  { format_parts: { physical: 0, ebook: 1500, audiobook: 1499 } },
  { format_parts: { physical: 0, ebook: 1500, audiobook: 1500 } },
  // How fast and how long.
  pace(1, 3, 1),
  pace(1, 2, 1),
  pace(null, 80, 0),
  pace(1234, 80, 1234),
  { pace: null },
  length(4, 3),
  length(244, 3),
  length(245, 3),
  length(449, 3),
  length(1255, 3),
  length(352, 2),
  length(0, 40),
  { length: null },
  // Their series.
  series(2, 1, 0, 3),
  series(2, 0, 0, 40),
  series(3, 1, 0, 40),
  series(0, 0, 0, 33),
  series(0, 0, 0, 34),
  { ...series(0, 0, 0, 0), books: 4 },
  { ...series(0, 0, 0, 1), books: 5 },
  series(0, 0, 1, 1),
];

export const PORTRAIT_CASES: Record<string, SharedCases> = {
  portrait: ask(
    "src/domain/reader-portrait.ts",
    [
      null,
      "portrait",
      [],
      {},
      // Nothing in here is what it should be.
      { books: "many", genres: [{ slug: "knitting", books: 4 }, { slug: "poetry", books: -1 }, 7, { slug: "poetry" }], formats: null, length: 352, series: [], pace: 9, hours: "late", dates_hidden: "yes" },
      { books: 7.9, genres: "poetry", formats: { physical: 4.7, ebook: -2, audiobook: null }, length: { median_pages: "long", books: 9 }, pace: {}, hours: {} },
      ...CHANGES.map((change) => ({ ...READER, ...change })),
    ],
    (raw) => {
      const p = parsePortrait(raw);
      return (
        p && {
          ready: hasPortrait(p),
          headline: portraitHeadline(p),
          formats: formatShares(p),
          numbers: portraitNumbers(p),
          lines: portraitLines(p).map(({ label, value }) => ({ label, value })),
          datesHidden: p.datesHidden,
        }
      );
    },
  ),
};

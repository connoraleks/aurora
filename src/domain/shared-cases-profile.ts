import { headerNumbers } from "./favorite-books";
import { PUBLIC_PAGE_LABEL, publicPageHint } from "./public-page";
import { parseProfileBookcase, pinSections, profileArrangement } from "./profile-bookcase";
import { READING_MATCH_SHARE } from "./reading-match";
import { ask, type SharedCases } from "./shared-cases-ask";

// Somebody else's page: how their bookcase stands, the numbers under their name, and the words of
// a reading match (shared-cases.ts says what these are for).

const many = Array.from({ length: 14 }, (_, i) => `series-${i}`);

interface Bookcase {
  arrange?: string;
  stack_series?: boolean;
  show_dates?: boolean;
  pinned?: string[];
}

const BOOKCASES: (Bookcase | null)[] = [
  null,
  {},
  ...["status", "year", "series", "author", "genre", "shelves"].flatMap((arrange) => [{ arrange }, { arrange, stack_series: true, show_dates: false }]),
  { arrange: "by-mood", stack_series: true },
  { arrange: "author", pinned: ["author-b", "", "author-b", "x".repeat(200), "y".repeat(201), "author-a"] },
  { arrange: "series", pinned: many },
];

const SECTIONS = ["reading", "series-dune", "series-emma", "author-le guin", "want_to_read"];

const shelf = (reading: number) => [...Array.from({ length: reading }, () => ({ status: "reading" })), { status: "finished" }, { status: "want_to_read" }];

export const PROFILE_CASES: Record<string, SharedCases> = {
  "profile-bookcase": ask("src/domain/profile-bookcase.ts", BOOKCASES, (row) => {
    const bookcase = parseProfileBookcase(row);
    return { ...profileArrangement(bookcase), showDates: bookcase.showDates, pinned: bookcase.pinned };
  }),
  "profile-pins": ask(
    "src/domain/profile-bookcase.ts",
    [[], ["series-emma"], ["author-le guin", "series-dune"], ["series-gone", "series-emma"], ["shelf-1"]].map((pinned) => ({ sections: SECTIONS, pinned })),
    ({ sections, pinned }) => pinSections(sections.map((key) => ({ key })), pinned).map((s) => s.key),
  ),
  "profile-numbers": ask(
    "src/domain/favorite-books.ts",
    [
      { read: 57, year: 22, reading: 3, trophies: 12, dates: true },
      { read: 57, year: 22, reading: 3, trophies: 12, dates: false },
      { read: 1, year: 1, reading: 1, trophies: 1, dates: true },
      { read: 4, year: 0, reading: 0, trophies: 2, dates: true },
      { read: 0, year: 0, reading: 2, trophies: 0, dates: true },
      { read: 0, year: 0, reading: 0, trophies: 0, dates: true },
    ],
    ({ read, year, reading, trophies, dates }) => headerNumbers({ books_all_time: read, books_this_year: year }, shelf(reading), trophies, dates),
  ),
  "public-page-words": ask("src/domain/public-page.ts", ["everyone", "friends_and_clubs", "friends", "only_me"], (sees) => ({ label: PUBLIC_PAGE_LABEL, hint: publicPageHint(sees) })),
  "match-words": ask("src/domain/reading-match.ts", [false, true], (named) => ({
    label: READING_MATCH_SHARE.label,
    note: named ? READING_MATCH_SHARE.noteNamed : READING_MATCH_SHARE.note,
    alt: READING_MATCH_SHARE.alt,
    names: READING_MATCH_SHARE.names,
  })),
};

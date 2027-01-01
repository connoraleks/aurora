import { CHECKOUT_CARD } from "./checkout-card";
import { defaultWrapMonth, defaultWrapPicks, canToggleWrapStat, toggleWrapStat, WRAP_STATS, WRAP_STATS_MAX, type WrapStat } from "./month-wrap";
import { QUOTE_CARD_SHAPES, QUOTE_CARD_THEMES } from "./quote-card";
import { READING_PICTURES, readingPicturesFor, type ReadingPicture } from "./reading-pictures";
import { CLUB_FINISH } from "./club-finish";
import { shareCardFileName } from "./share-card-files";
import { PROFILE_LINK_LABEL, PROFILE_LINK_PROMPT, libraryCardLinkPath, libraryCardNote, type ShareCardKind } from "./share-card";
import { ask, type SharedCases } from "./shared-cases-ask";
import type { DayActivity } from "./stats";
import { YEAR_COLOR, yearColorTitle, yearColorYears } from "./year-color";

// Your reading as pictures to share, and the month you pick numbers for (shared-cases.ts says what
// these are for).

const day = (counted: Partial<DayActivity>): DayActivity => ({ date: "2026-12-24", pages: 0, seconds: 0, listenedPages: 0, percent: 0, ...counted });
const counted = (activeDays: number, booksFinished: number) => ({ activeDays, booksFinished });
const all = [...WRAP_STATS];

export const PICTURE_CASES: Record<string, SharedCases> = {
  "share-looks": ask("src/domain/quote-card.ts", ["shapes", "looks"] as const, (what) => (what === "shapes" ? [...QUOTE_CARD_SHAPES] : [...QUOTE_CARD_THEMES])),
  "share-words": ask("src/domain/reading-pictures.ts", Object.keys(READING_PICTURES) as ReadingPicture[], (picture) => READING_PICTURES[picture]),
  "share-color-words": ask("src/domain/year-color.ts", [2026, 2027], (year) => ({ label: yearColorTitle(year), ...YEAR_COLOR })),
  "share-reading-pictures": ask(
    "src/domain/reading-pictures.ts",
    [
      { finished: 0 },
      { finished: 2 },
      { finished: 3 },
      { today: day({}), finished: 0 },
      { today: day({ pages: 4 }), finished: 0 },
      { today: day({ seconds: 59 }), finished: 1 },
      { today: day({ seconds: 60 }), finished: 1 },
      { today: day({ listenedPages: 2, seconds: 30 }), finished: 1 },
      { today: day({ percent: 0.9 }), finished: 0 },
      { today: day({ percent: 1 }), finished: 0 },
      { today: day({ minutes: 1 }), finished: 12 },
    ] satisfies { today?: DayActivity; finished: number }[],
    ({ today, finished }) => readingPicturesFor({ today, finished }),
  ),
  "share-years-in-color": ask(
    "src/domain/year-color.ts",
    [
      { today: "2026-12-24", year: counted(29, 4), allTime: counted(400, 90) },
      { today: "2026-12-24", year: counted(30, 0), allTime: counted(30, 0) },
      { today: "2026-12-24", year: counted(0, 5), allTime: counted(0, 5) },
      { today: "2027-01-02", year: counted(2, 0), allTime: counted(400, 90) },
      { today: "2027-01-31", year: counted(31, 0), allTime: counted(31, 0) },
      { today: "2027-01-02", year: counted(2, 1), allTime: counted(12, 4) },
    ],
    yearColorYears,
  ),
  "share-files": ask(
    "src/domain/share-card-files.ts",
    [
      ["finished", "Piranesi"],
      ["finished", "Les Misérables: Édition intégrale"],
      ["finished", "The Handmaid's Tale"],
      ["finished", "  1984 -- a_novel  "],
      ["finished", "ノルウェイの森"],
      ["finished", "The Hundred-Year-Old Man Who Climbed Out of the Window and Disappeared"],
      ["finished", "Of a title that is cut right at the hyphen, here"],
      ["finished", ""],
      ["streak", ""],
      ["year", 2026],
      ["year_color", 2026],
      ["month", "November 2026"],
      ["bookmark", ""],
      ["stack", ""],
      ["top_shelf", ""],
      ["reading_match", ""],
      ["portrait", ""],
      ["library_card", ""],
      ["checkout_card", ""],
      ["club_pick", "The Night Owls"],
      ["club_pick", "!!!"],
      ["club_finish", "The Night Owls"],
      ["club_finish", "百"],
      ["club_card", "The Night Owls"],
      ["club_showing", "The Night Owls"],
      ["club_showing", "百"],
    ] satisfies [ShareCardKind, string | number][],
    ([kind, name]) => shareCardFileName(kind, name),
  ),
  "club-finish-words": ask("src/domain/club-finish.ts", ["Tidewater"], () => CLUB_FINISH),
  "library-card-words": ask("src/domain/share-card.ts", (["front", "back"] as const).flatMap((side) => [true, false].map((named) => ({ side, named }))), ({ side, named }) => ({
    sides: CHECKOUT_CARD.sides,
    side: CHECKOUT_CARD[side],
    note: side === "front" ? libraryCardNote(named) : named ? CHECKOUT_CARD.note : CHECKOUT_CARD.noteNameless,
    link: `https://bookworms.live${libraryCardLinkPath("sam", named)}`,
    prompt: PROFILE_LINK_PROMPT,
    only: PROFILE_LINK_LABEL,
  })),
  "wrap-first-month": ask(
    "src/domain/month-wrap.ts",
    [
      { months: ["2026-12", "2026-11"], today: "2026-12-07" },
      { months: ["2026-12", "2026-11"], today: "2026-12-08" },
      { months: ["2026-12", "2026-10"], today: "2026-12-02" },
      { months: ["2027-01", "2026-12"], today: "2027-01-03" },
      { months: ["2026-08"], today: "2026-12-24" },
      { months: [], today: "2026-12-24" },
    ],
    ({ months, today }) => defaultWrapMonth(months, today),
  ),
  "wrap-picks": ask("src/domain/month-wrap.ts", [all, ["days", "top_rated"], []] satisfies WrapStat[][], (available) => ({ most: WRAP_STATS_MAX, picks: defaultWrapPicks(available) })),
  "wrap-toggle": ask(
    "src/domain/month-wrap.ts",
    [
      { picked: ["books", "pages"], stat: "books" },
      { picked: ["books"], stat: "books" },
      { picked: ["days", "top_rated"], stat: "pages" },
      { picked: ["books", "pages", "hours", "days"], stat: "streak" },
      { picked: ["books", "pages", "hours", "days"], stat: "hours" },
    ] satisfies { picked: WrapStat[]; stat: WrapStat }[],
    ({ picked, stat }) => ({ can: canToggleWrapStat(picked, stat), picked: toggleWrapStat(picked, stat) }),
  ),
};

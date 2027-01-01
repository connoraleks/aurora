import { chapterRangeLabel, currentWeekIndex, datesLine, splitIntoWeeks, weekCount, weekStatus, type BuddyWeek } from "./buddy-schedule";
import { addDays } from "./days";
import { buddyStandings, buddySummary, buddyWeekLine, type BuddyRead } from "./friend-notes";
import { ask, type SharedCases } from "./shared-cases-ask";

/** Reading a book together: its weeks, and the words about it. */

const START = "2027-01-05";

const SPANS = [0, 1, 6, 7, 27, 180, 363, 364, 366, 500]
  .map((days) => ({ starts: START, ends: addDays(START, days) }))
  .concat([
    { starts: "2027-12-20", ends: "2028-03-02" },
    { starts: START, ends: "2027-01-04" },
    { starts: START, ends: "2026-01-05" },
  ]);

const LONG = "The Chapter in Which a Great Many Things Happen to Nearly Everyone, All at Once";
const RANGES = [
  ["Chapter 4", "Chapter 4"],
  ["ONE", "Chapter Three"],
  ["12. The Storm", "XIV"],
  ["Chapter XII", "Chapter XIV"],
  ["Prologue", "Chapter 3"],
  ["Chapter 9", "Epilogue"],
  ["  Prologue  ", "  Prologue  "],
  [" Part One ", " Part Two "],
  [LONG, LONG],
  [LONG, "Epilogue"],
  ["Epilogue", LONG],
  ["x".repeat(80), "x".repeat(80)],
  ["x".repeat(81), "x".repeat(81)],
  [`${"x".repeat(78)} yz`, `${"x".repeat(78)} yz`],
].map(([first, last]) => ({ first, last }));

const numbered = (count: number) => Array.from({ length: count }, (_, i) => ({ title: `Chapter ${i + 1}`, endPercent: ((i + 1) / count) * 100 }));
const named = [
  { title: "Prologue", endPercent: 5 },
  { title: "Chapter 1", endPercent: 50 },
  { title: "Chapter 2", endPercent: 95 },
  { title: "Epilogue", endPercent: 100 },
];
/** One chapter that's most of the book, and ends that go back or leave it. */
const uneven = [2, 3, 88, 87, 90, 140, 100].map((endPercent, i) => ({ title: `Chapter ${i + 1}`, endPercent }));
const MONTH = { starts: START, ends: "2027-02-01" };
const FORTNIGHT = { starts: START, ends: "2027-01-18" };

const SPLITS = [
  ...[0, 1, 3, 4, 5, 19, 60].map((count) => ({ ...MONTH, chapters: numbered(count), pages: null })),
  ...[named, uneven].flatMap((chapters) => [MONTH, FORTNIGHT].map((span) => ({ ...span, chapters, pages: 300 }))),
  ...[0, 1, 3, 4, 5, 7, 300, 1037].map((pages) => ({ ...MONTH, chapters: [], pages })),
  { ...MONTH, chapters: numbered(2), pages: 300 },
  ...[3, 6, 10, 20, 69].map((days) => ({ starts: START, ends: addDays(START, days), chapters: [], pages: null })),
  { starts: START, ends: addDays(START, 366), chapters: [], pages: 52 },
  { starts: START, ends: addDays(START, 366), chapters: [], pages: 100 },
  { starts: START, ends: "2027-01-04", chapters: numbered(9), pages: 300 },
];

const WEEKS = splitIntoWeeks({ startsOn: START, endsOn: "2027-01-18", chapters: numbered(19) });
const TODAYS = ["2026-12-31", "2027-01-04", START, "2027-01-11", "2027-01-12", "2027-01-18", "2027-01-19"];

const DATES = [null, START].flatMap((starts) => [null, "2027-02-01", "2028-02-01"].map((ends) => ({ starts, ends })));

const STANDINGS = WEEKS.flatMap((week) => [null, 0, 52.62, 52.63, 60, 99.99, 100].flatMap((mine) => TODAYS.slice(2).map((today) => ({ week, mine, today }))));

const NAMES = ["Sam Rivers", "Ana Reyes", "Leo", "Priya Nair", "  Ines  Duarte ", "Tom"];
const SUMMARIES = [
  ...NAMES.map((_, others) => ({ joined: true, invited_by: null, names: NAMES.slice(1, others + 1) })),
  { joined: false, invited_by: "Ana Reyes", names: ["Ana Reyes"] },
  { joined: false, invited_by: null, names: ["Ana Reyes"] },
];

const LINES = [
  { weeks: WEEKS, starts_on: START, ends_on: "2027-01-18" },
  { weeks: [], starts_on: START, ends_on: "2027-01-18" },
  { weeks: [], starts_on: START, ends_on: null },
  { weeks: [], starts_on: null, ends_on: "2027-01-18" },
  { weeks: [], starts_on: null, ends_on: null },
].flatMap((read) => TODAYS.map((today) => ({ ...read, today })));

const reader = (name: string, percent: number | null, status: "invited" | "joined" = "joined") => ({ name, status, percent });
const ORDERS = [
  [reader("Sam", null), reader("Ana", 40), reader("Leo", 62.5), reader("Ines", null, "invited"), reader("Tom", 40)],
  [reader("zoe", 0), reader("Émile", 0), reader("Eva", 0), reader("adam", null)],
  [reader("Sam", null, "invited"), reader("Ana", null, "invited"), reader("Leo", 100), reader("Kim", 100)],
];

const member = (name: string) => ({ id: name, username: name, display_name: name, avatar_url: null, role: "reader" as const, rated: false, rating: null, status: "joined" as const, percent: null });
const read = (over: Partial<BuddyRead>): BuddyRead => ({
  id: "r", created_at: "", ended: false, starts_on: null, ends_on: null, my_status: "joined", my_role: "host", invited_by: null,
  book: { id: "b", title: "", authors: [], cover_url: null }, weeks: [], members: [], ...over,
});

const SCHEDULE = "src/domain/buddy-schedule.ts";
const WORDS = "src/domain/friend-notes.ts";

export const BUDDY_READS_CASES: Record<string, SharedCases> = {
  "buddy-weeks": ask(SCHEDULE, SPANS, ({ starts, ends }) => weekCount(starts, ends)),
  "buddy-ranges": ask(SCHEDULE, RANGES, ({ first, last }) => chapterRangeLabel(first, last)),
  "buddy-splits": ask(SCHEDULE, SPLITS, ({ starts, ends, chapters, pages }) => splitIntoWeeks({ startsOn: starts, endsOn: ends, chapters, pageCount: pages })),
  "buddy-this-week": ask(SCHEDULE, TODAYS, (today) => currentWeekIndex(WEEKS, today)),
  "buddy-dates": ask(SCHEDULE, DATES, ({ starts, ends }) => datesLine(starts, ends)),
  "buddy-week-standings": ask(SCHEDULE, STANDINGS as { week: BuddyWeek; mine: number | null; today: string }[], ({ week, mine, today }) => weekStatus(week, mine, today)),
  "buddy-summaries": ask(WORDS, SUMMARIES, ({ joined, invited_by, names }) => buddySummary(read({ my_status: joined ? "joined" : "invited", invited_by, members: ["Me", ...names].map(member) }), "Me")),
  "buddy-week-lines": ask(WORDS, LINES, ({ today, ...one }) => buddyWeekLine(one, today)),
  "buddy-standings": ask(WORDS, ORDERS, (members) => buddyStandings(read({ members: members.map(({ name, status, percent }) => ({ ...member(name), status, percent })) })).map((one) => one.display_name)),
};

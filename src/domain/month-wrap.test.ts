import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  WRAP_COVERS,
  WRAP_FIRST_WEEK,
  WRAP_STATS,
  WRAP_STATS_MAX,
  WRAP_STAT_NAMES,
  canToggleWrapStat,
  defaultWrapMonth,
  defaultWrapPicks,
  isWrapMonth,
  monthWrapData,
  monthWrapSummary,
  pickWrapStats,
  toggleWrapStat,
  wrapAvailable,
  wrapMonthEnd,
  wrapMonthTitle,
  wrapMonths,
  wrapTile,
  type MonthWrapData,
} from "./month-wrap";
import { type YearShelfRow } from "./share-card";
import { shareCardFileName } from "./share-card-files";
import type { DayActivity } from "./stats";

const row = (over: Partial<YearShelfRow>): YearShelfRow => ({
  title: "A book",
  coverUrl: "https://covers.openlibrary.org/b/id/1-L.jpg",
  status: "finished",
  format: "physical",
  finishedOn: "2026-11-10",
  rating: null,
  pages: 300,
  seconds: null,
  isIssue: false,
  ...over,
});

const day = (date: string, over: Partial<DayActivity> = {}): [string, DayActivity] => [date, { date, pages: 20, seconds: 0, listenedPages: 0, percent: 5, ...over }];

const november: MonthWrapData = {
  month: "2026-11",
  books: 4,
  issues: 0,
  pages: 1240,
  seconds: 22_500,
  days: 21,
  streak: 9,
  bestDay: { date: "2026-11-12", pages: 148 },
  topRated: { title: "Piranesi", rating: 9 },
  covers: [],
};

describe("months", () => {
  it("names a month and knows its last day", () => {
    expect(wrapMonthTitle("2026-11")).toBe("November 2026");
    expect(wrapMonthEnd("2026-11")).toBe("2026-11-30");
    expect(wrapMonthEnd("2028-02")).toBe("2028-02-29");
    expect(wrapMonthEnd("2026-12")).toBe("2026-12-31");
  });

  it("offers this month and the eleven before it, newest first", () => {
    const months = wrapMonths("2026-02-17");
    expect(months).toHaveLength(12);
    expect(months.slice(0, 3)).toEqual(["2026-02", "2026-01", "2025-12"]);
    expect(months.at(-1)).toBe("2025-03");
  });

  it("only takes a real month", () => {
    expect(isWrapMonth("2026-11")).toBe(true);
    for (const bad of ["2026-13", "2026-00", "2026-1", "26-11", "2026-11-01", 202611, null]) expect(isWrapMonth(bad), String(bad)).toBe(false);
  });
});

describe("a month's numbers", () => {
  const rows = [
    row({ title: "Early", finishedOn: "2026-11-02", rating: 8, coverUrl: "https://covers.openlibrary.org/b/id/early-L.jpg" }),
    row({ title: "Middle", finishedOn: "2026-11-15", rating: 9 }),
    row({ title: "Late", finishedOn: "2026-11-30", rating: 9, coverUrl: null }),
    row({ title: "Issue", finishedOn: "2026-11-20", isIssue: true, rating: 10 }),
    row({ title: "October", finishedOn: "2026-10-31", rating: 10 }),
    row({ title: "December", finishedOn: "2026-12-01", rating: 10 }),
    row({ title: "Stopped", status: "did_not_finish", finishedOn: "2026-11-11", rating: 10 }),
  ];
  const days = new Map([
    day("2026-10-31", { pages: 500 }),
    day("2026-11-01"),
    day("2026-11-02", { pages: 35.4 }),
    day("2026-11-03", { pages: 0, listenedPages: 60.2, seconds: 5400 }),
    day("2026-11-10", { pages: 0, listenedPages: 0.2, seconds: 30 }),
    day("2026-11-29"),
    day("2026-11-30"),
    day("2026-12-01", { pages: 500 }),
  ]);

  it("counts books by finish date and reading by the day it was logged", () => {
    const d = monthWrapData(rows, days, "2026-11")!;
    expect(d.books).toBe(3);
    expect(d.issues).toBe(1);
    // 20 + 35.4 + 60.2 + 0.2 + 20 + 20, the neighbors' 500s left out.
    expect(d.pages).toBe(156);
    expect(d.seconds).toBe(5430);
    expect(d.days).toBe(6);
    expect(d.streak).toBe(3);
    expect(d.bestDay).toEqual({ date: "2026-11-03", pages: 60 });
    // The later of two equal ratings; a comic issue isn't the month's top book.
    expect(d.topRated).toEqual({ title: "Late", rating: 9 });
    // Newest first, books only, and only the ones with a cover.
    expect(d.covers).toHaveLength(2);
    expect(d.covers.at(-1)?.url).toContain("early-L");
  });

  it("has a month with only an import, and one with only reading", () => {
    const imported = monthWrapData([row({ finishedOn: "2026-06-05" })], new Map(), "2026-06")!;
    expect(wrapAvailable(imported)).toEqual(["books"]);
    const reading = monthWrapData([], new Map([day("2026-06-05")]), "2026-06")!;
    expect(wrapAvailable(reading)).toEqual(["pages", "days", "best_day"]);
  });

  it("is empty for a month with nothing finished or logged", () => {
    expect(monthWrapData(rows, days, "2026-09")).toBeNull();
  });
});

describe("what a number says", () => {
  it("writes each one the way the picture shows it", () => {
    expect(WRAP_STATS.map((s) => wrapTile(november, s))).toEqual([
      { stat: "books", value: "4", label: "books finished" },
      { stat: "pages", value: "1,240", label: "pages read" },
      { stat: "hours", value: "6h 15m", label: "listened" },
      { stat: "days", value: "21", label: "days read" },
      { stat: "streak", value: "9", label: "days in a row" },
      { stat: "best_day", value: "148", label: "pages on Nov 12" },
      { stat: "top_rated", value: "Piranesi", label: "top rated" },
    ]);
  });

  it("uses the singular, and leaves out what the month doesn't have", () => {
    const quiet: MonthWrapData = { ...november, books: 1, pages: 1, seconds: 59, days: 1, streak: 1, bestDay: { date: "2026-11-05", pages: 1 }, topRated: null };
    expect(wrapTile(quiet, "books")?.label).toBe("book finished");
    expect(wrapTile(quiet, "pages")?.label).toBe("page read");
    expect(wrapTile(quiet, "days")?.label).toBe("day read");
    expect(wrapTile(quiet, "best_day")?.label).toBe("page on Nov 5");
    expect(wrapTile(quiet, "hours")).toBeNull();
    expect(wrapTile(quiet, "streak")).toBeNull();
    expect(wrapTile(quiet, "top_rated")).toBeNull();
    expect(wrapAvailable(quiet)).toEqual(["books", "pages", "days", "best_day"]);
  });

  it("clips a very long title", () => {
    const long = wrapTile({ ...november, topRated: { title: "The Long and Winding Title of a Book That Never Seems to End", rating: 8 } }, "top_rated")!;
    expect(long.value.length).toBeLessThanOrEqual(44);
    expect(long.value.endsWith("…")).toBe(true);
  });

  it("has a name for every number", () => {
    for (const stat of WRAP_STATS) expect(WRAP_STAT_NAMES[stat]).toBeTruthy();
  });
});

describe("picking the numbers", () => {
  it("draws what was asked for, in the usual order, up to four", () => {
    expect(pickWrapStats(november, ["top_rated", "books"])).toEqual(["books", "top_rated"]);
    expect(pickWrapStats(november, [...WRAP_STATS].reverse())).toEqual(WRAP_STATS.slice(0, WRAP_STATS_MAX));
    expect(pickWrapStats(november, ["streak", "streak"])).toEqual(["streak"]);
  });

  it("falls back to the first four the month has", () => {
    expect(pickWrapStats(november, [])).toEqual(["books", "pages", "hours", "days"]);
    expect(pickWrapStats(november, null)).toEqual(["books", "pages", "hours", "days"]);
    expect(pickWrapStats(november, ["nonsense", 4])).toEqual(["books", "pages", "hours", "days"]);
    // Asked only for what the month doesn't have.
    expect(pickWrapStats({ ...november, seconds: 0 }, ["hours"])).toEqual(["books", "pages", "days", "streak"]);
  });
});

describe("the picker", () => {
  it("opens on last month during a month's first week, when last month has anything", () => {
    const months = ["2026-12", "2026-11", "2026-09"];
    expect(defaultWrapMonth(months, "2026-12-03")).toBe("2026-11");
    expect(defaultWrapMonth(months, "2026-12-07")).toBe("2026-11");
    expect(defaultWrapMonth(months, "2026-12-08")).toBe("2026-12");
    expect(defaultWrapMonth(["2026-12", "2026-10"], "2026-12-02")).toBe("2026-12");
    expect(defaultWrapMonth(["2026-12"], "2027-01-02")).toBe("2026-12");
    expect(defaultWrapMonth(["2026-10"], "2026-12-20")).toBe("2026-10");
    expect(defaultWrapMonth([], "2026-12-20")).toBeNull();
  });

  it("starts with the first four numbers the month has", () => {
    expect(defaultWrapPicks(["books", "pages", "hours", "days", "streak"])).toEqual(["books", "pages", "hours", "days"]);
    expect(defaultWrapPicks(["pages", "days"])).toEqual(["pages", "days"]);
  });

  it("ticks numbers on and off in the usual order, between one and four", () => {
    expect(toggleWrapStat(["books", "days"], "pages")).toEqual(["books", "pages", "days"]);
    expect(toggleWrapStat(["books", "days"], "days")).toEqual(["books"]);
    // The last one stays, and a full picture takes no more.
    expect(toggleWrapStat(["books"], "books")).toEqual(["books"]);
    expect(toggleWrapStat(["books", "pages", "hours", "days"], "streak")).toEqual(["books", "pages", "hours", "days"]);
    expect(canToggleWrapStat(["books"], "books")).toBe(false);
    expect(canToggleWrapStat(["books"], "pages")).toBe(true);
    expect(canToggleWrapStat(["books", "pages", "hours", "days"], "streak")).toBe(false);
    expect(canToggleWrapStat(["books", "pages", "hours", "days"], "days")).toBe(true);
  });
});

describe("the list the reader picks from", () => {
  it("says what each number would read", () => {
    const summary = monthWrapSummary(november);
    expect(summary.title).toBe("November 2026");
    expect(summary.hasCovers).toBe(false);
    expect(summary.stats.map((s) => s.text)).toEqual(["4 books finished", "1,240 pages read", "6h 15m listened", "21 days read", "9 days in a row", "148 pages on Nov 12", "Top rated: Piranesi"]);
    expect(summary.stats[6].name).toBe("Top rated book");
  });
});

describe("the picture's file", () => {
  it("is named after the month", () => {
    expect(shareCardFileName("month", "November 2026")).toBe("november-2026-in-books.png");
  });
});

describe("the iPhone app", () => {
  const swift = readFileSync(join(process.cwd(), "ios/Aurora/Domain/MonthWrap.swift"), "utf8");

  it("offers the same numbers, in the same order, with the same names", () => {
    const cases = [...swift.matchAll(/case (\w+)(?: = "(\w+)")?\n/g)].map((m) => m[2] ?? m[1]);
    expect(cases.slice(0, WRAP_STATS.length)).toEqual([...WRAP_STATS]);
    for (const stat of WRAP_STATS) expect(swift, stat).toContain(`"${WRAP_STAT_NAMES[stat]}"`);
  });

  it("holds as many numbers and opens on last month for as long", () => {
    expect(swift).toContain(`static let max = ${WRAP_STATS_MAX}`);
    expect(swift).toContain(`static let firstWeek = ${WRAP_FIRST_WEEK}`);
  });
});

describe("covers", () => {
  it("fit the picture's width", () => {
    expect(WRAP_COVERS.square).toBeGreaterThan(WRAP_COVERS.tall);
  });
});

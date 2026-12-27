import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { contrast, parseHex } from "./color";
import type { SpinePalette } from "./spines";
import type { DayActivity } from "./stats";
import { YEAR_COLOR, YEAR_COLOR_MIN_BOOKS, YEAR_COLOR_MIN_DAYS, squareColor, yearColorBooks, yearColorData, yearColorDays, yearColorYears, type ColorCopy } from "./year-color";

const palette = (base: string, accent = "#c9a45c"): SpinePalette => ({ base, accent, ink: "#f4ebdd" });
const [red, blue, green] = [palette("#c03030"), palette("#3050c0"), palette("#308050")];
const read = (date: string, over: Partial<DayActivity> = {}): [string, DayActivity] => [date, { date, pages: 20, seconds: 0, listenedPages: 0, percent: 5, minutes: 0, ...over }];
const copy = (title: string, colors: SpinePalette, over: Partial<ColorCopy> = {}): ColorCopy => ({ title, palette: colors, hidden: false, days: new Map(), startedOn: null, finishedOn: null, ...over });
const year = (copies: ColorCopy[], today = "2026-12-24", books = 0) => yearColorData({ year: 2026, today, copies, books });

describe("a year in color", () => {
  it("paints a day with the book most was read of", () => {
    const data = year([
      copy("Dune", red, { days: new Map([read("2026-12-01"), read("2026-12-02", { pages: 4 })]) }),
      copy("Emma", blue, { days: new Map([read("2026-12-02"), read("2026-12-03", { pages: 0, percent: 0, minutes: 25 })]) }),
    ])!;
    expect([...data.days]).toEqual([["2026-12-01", red], ["2026-12-02", blue], ["2026-12-03", blue]]);
    expect(data.until).toBe("2026-12-24");
  });

  it("gives a book brought in the days from its start to its finish, or its finish day alone", () => {
    const data = year([
      copy("Dune", red, { startedOn: "2025-12-30", finishedOn: "2026-01-02" }),
      copy("Emma", blue, { finishedOn: "2026-02-10" }),
      // Two years of dates say nothing about any one day.
      copy("Ulysses", green, { startedOn: "2024-01-01", finishedOn: "2026-03-01" }),
      // Still being read, or never dated.
      copy("It", green, { startedOn: "2026-04-01" }),
    ])!;
    expect([...data.days.keys()]).toEqual(["2026-01-01", "2026-01-02", "2026-02-10", "2026-03-01"]);
  });

  it("believes the log over dates, and the shorter of two books read at once", () => {
    const data = year([
      copy("Long", red, { startedOn: "2026-05-01", finishedOn: "2026-05-20" }),
      copy("Short", blue, { startedOn: "2026-05-04", finishedOn: "2026-05-05" }),
      copy("Logged", green, { days: new Map([read("2026-05-05")]), startedOn: "2026-05-01", finishedOn: "2026-05-05" }),
    ])!;
    expect(data.days.size).toBe(20);
    expect(["2026-05-03", "2026-05-04", "2026-05-05"].map((d) => data.days.get(d))).toEqual([red, blue, green]);
  });

  it("counts a private book's days, plain, and never names it", () => {
    const secret = copy("Secret", red, { hidden: true, days: new Map([read("2026-06-01", { pages: 300 }), read("2026-06-02"), read("2026-06-03"), read("2026-06-04")]) });
    const data = year([secret, copy("Emma", blue, { days: new Map([read("2026-06-01", { pages: 1 })]) })])!;
    expect([...data.days.values()]).toEqual([blue, null, null, null]);
    expect(data.most).toBeNull();
    expect(JSON.stringify([...data.days, data.most])).not.toContain("Secret");
  });

  it("stops at today, and has nothing for an empty year or one still to come", () => {
    const dune = copy("Dune", red, { startedOn: "2026-12-20", finishedOn: "2026-12-30" });
    expect(year([dune])!.days.size).toBe(5);
    expect(year([dune], "2027-01-05")).toMatchObject({ until: "2026-12-31" });
    expect(year([dune], "2027-01-05")!.days.size).toBe(11);
    expect(year([dune], "2025-06-01")).toBeNull();
    expect(year([copy("It", red)])).toBeNull();
  });

  it("names the book with the most days only when it stands out", () => {
    const dune = copy("Dune", red, { startedOn: "2026-03-01", finishedOn: "2026-03-04" });
    expect(year([dune])!.most).toEqual({ title: "Dune", palette: red, days: 4 });
    expect(year([dune, copy("Emma", blue, { startedOn: "2026-04-01", finishedOn: "2026-04-04" })])!.most).toBeNull();
    expect(year([copy("Emma", blue, { finishedOn: "2026-04-04" })])!.most).toBeNull();
  });

  it("uses the livelier of a cover's colors and keeps it clear of the ground", () => {
    expect(squareColor(palette("#101010", "#d02020"), "#f5f0e8")).toBe("#d02020");
    for (const ground of ["#f5f0e8", "#14110f"]) {
      for (const base of ["#ffffff", "#000000", "#d9cdb4", "#1f2429"]) {
        expect(contrast(parseHex(squareColor(palette(base, base), ground))!, parseHex(ground)!), `${base} on ${ground}`).toBeGreaterThanOrEqual(1.69);
      }
    }
  });

  it("counts in words", () => {
    const one = year([copy("Emma", blue, { finishedOn: "2026-04-04" })], "2026-12-24", 1)!;
    expect(yearColorDays(one)).toEqual({ amount: "1", label: "day with a book" });
    expect(yearColorBooks(one)).toEqual({ amount: "1", label: "book finished" });
    expect(yearColorBooks({ books: 0 })).toBeNull();
  });

  it("is offered once a year has enough in it, and in January for the year before", () => {
    const none = { activeDays: 0, booksFinished: 0 };
    const asked = (today: string, thisYear: Partial<typeof none>, allTime: Partial<typeof none> = thisYear) => yearColorYears({ today, year: { ...none, ...thisYear }, allTime: { ...none, ...allTime } });
    expect(asked("2026-12-24", { activeDays: 16, booksFinished: 2 })).toEqual([]);
    expect(asked("2026-12-24", { activeDays: 30 })).toEqual([2026]);
    expect(asked("2026-12-24", { booksFinished: 5 })).toEqual([2026]);
    expect(asked("2027-01-03", { activeDays: 3 }, { activeDays: 80 })).toEqual([2026]);
    expect(asked("2027-02-03", { activeDays: 31 }, { activeDays: 80 })).toEqual([2027]);
  });

  it("is worded and offered the same in the iPhone app", () => {
    const swift = readFileSync(join(__dirname, "../../ios/Aurora/Domain/YearColor.swift"), "utf8");
    for (const line of Object.values(YEAR_COLOR)) expect(swift).toContain(`"${line}"`);
    expect(swift).toContain('"My \\(year) in color"');
    expect(swift).toContain(`minDays = ${YEAR_COLOR_MIN_DAYS}\n`);
    expect(swift).toContain(`minBooks = ${YEAR_COLOR_MIN_BOOKS}\n`);
  });
});

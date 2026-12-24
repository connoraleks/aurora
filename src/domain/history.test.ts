import { describe, expect, it } from "vitest";
import { addMonths, amountText, dayToShow, historyMonth, lastDayOf, monthGrid, monthToShow, type LogRow } from "./history";

let nextId = 1;
function row(day: string, book: string, over: Partial<LogRow> = {}): LogRow {
  const id = nextId++;
  return {
    id,
    created_at: `${day}T${String(8 + (id % 12)).padStart(2, "0")}:00:00Z`,
    day,
    user_book_id: `copy-${book}`,
    book_id: `book-${book}`,
    title: book,
    cover_url: null,
    format: "physical",
    percent: 10,
    page: 20,
    position_seconds: null,
    chapter_label: null,
    note: null,
    minutes: null,
    previous_page: null,
    counted_pages: 0,
    counted_seconds: 0,
    counted_listened_pages: 0,
    counted_percent: 0,
    counted_minutes: 0,
    ...over,
  };
}

const none = new Set<string>();

describe("months", () => {
  it("steps a month either way, across a year", () => {
    expect(addMonths("2026-12", 1)).toBe("2027-01");
    expect(addMonths("2026-01", -1)).toBe("2025-12");
    expect(lastDayOf("2026-02")).toBe("2026-02-28");
    expect(lastDayOf("2028-02")).toBe("2028-02-29");
    expect(lastDayOf("2026-12")).toBe("2026-12-31");
  });

  it("shows the month asked for, a day's month, or this month, and never a later one", () => {
    expect(monthToShow("2026-10", "2026-12-24")).toBe("2026-10");
    expect(monthToShow("2026-10-03", "2026-12-24")).toBe("2026-10");
    expect(monthToShow(undefined, "2026-12-24")).toBe("2026-12");
    expect(monthToShow("2027-03", "2026-12-24")).toBe("2026-12");
    for (const typo of ["december", "2026-13", "2026-1", "2026-10-3x", 202610, null]) expect(monthToShow(typo, "2026-12-24")).toBe("2026-12");
  });

  // The same weeks the iPhone app lays out (ReadingHistoryTests): Monday first, blanks around the month.
  it("lays a month out in weeks, Monday first", () => {
    const december = monthGrid("2026-12");
    expect(december.length).toBe(5);
    expect(december[0]).toEqual([null, "2026-12-01", "2026-12-02", "2026-12-03", "2026-12-04", "2026-12-05", "2026-12-06"]);
    expect(december[4]).toEqual(["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", null, null, null]);
    // February 2027 starts on a Monday and fills four weeks exactly.
    expect(monthGrid("2027-02").length).toBe(4);
    expect(monthGrid("2027-02")[0][0]).toBe("2027-02-01");
    // August 2026 starts on a Saturday and needs six.
    expect(monthGrid("2026-08").length).toBe(6);
    expect(monthGrid("2026-08")[0]).toEqual([null, null, null, null, null, "2026-08-01", "2026-08-02"]);
    expect(monthGrid("2026-08")[5][0]).toBe("2026-08-31");
  });
});

describe("amountText", () => {
  it("says pages, listening and time read, in that order", () => {
    expect(amountText({ pages: 42.4, seconds: 0, readMinutes: 0, percent: 10 })).toBe("42 pages");
    expect(amountText({ pages: 1, seconds: 3900, readMinutes: 35, percent: 10 })).toBe("1 page · 1h 5m listened · 35m read");
    expect(amountText({ pages: 1234, seconds: 0, readMinutes: 0, percent: 0 })).toBe("1,234 pages");
  });

  it("falls back to a share of the book when its length isn't known, and to nothing", () => {
    expect(amountText({ pages: 0, seconds: 0, readMinutes: 0, percent: 4.6 })).toBe("5% of the book");
    expect(amountText({ pages: 0, seconds: 0, readMinutes: 0, percent: 0.2 })).toBe("1% of the book");
    expect(amountText({ pages: 0, seconds: 0, readMinutes: 20, percent: 0 })).toBe("20m read");
    expect(amountText({ pages: 0, seconds: 0, readMinutes: 0, percent: 0 })).toBe("");
  });
});

describe("historyMonth", () => {
  const rows = [
    // Newest first, as the database sends them.
    row("2026-12-03", "Dune", { page: 161, previous_page: 139, counted_pages: 22, counted_percent: 5.5, minutes: 35, counted_minutes: 35 }),
    row("2026-12-03", "Hail Mary", { format: "audiobook", page: null, position_seconds: 11_520, counted_seconds: 3900, counted_listened_pages: 30, counted_percent: 6, counted_minutes: 65 }),
    row("2026-12-03", "Dune", { page: 139, previous_page: 119, counted_pages: 20.4, counted_percent: 5.1 }),
    row("2026-12-01", "Dune", { page: 119, previous_page: 150, counted_pages: 0 }),
    row("2026-11-30", "Dune", { page: 150, counted_pages: 60 }),
  ];
  const history = historyMonth(rows, { month: "2026-12", today: "2026-12-24", fixedDays: new Set(["2026-12-02", "2026-12-03", "2026-11-29"]), firstDay: "2026-03-14" });

  it("keeps to the month, oldest day first", () => {
    expect(history.days.map((d) => d.date)).toEqual(["2026-12-01", "2026-12-02", "2026-12-03"]);
    expect(history.month).toBe("2026-12");
    expect(history.firstMonth).toBe("2026-03");
  });

  it("groups a day by book, the latest read first, each with what it counted", () => {
    const day = history.days[2];
    expect(day.summary).toBe("42 pages · 1h 5m listened · 35m read");
    expect(day.books.map((b) => [b.title, b.summary, b.entries.length])).toEqual([
      ["Dune", "42 pages · 35m read", 2],
      ["Hail Mary", "1h 5m listened", 1],
    ]);
    expect(day.books[0].entries.map((e) => [e.page, e.previous_page])).toEqual([[161, 139], [139, 119]]);
    // 42 pages and 30 pages listened: the darkest shade, as on Stats.
    expect(day.level).toBe(4);
    // A day with reading on it isn't drawn as a fixed one, whatever the list says.
    expect(day.fixed).toBe(false);
  });

  it("lists an entry that counted nothing, and a day only marked as read", () => {
    expect(history.days[0]).toMatchObject({ level: 0, fixed: false, summary: "Nothing new counted" });
    expect(history.days[0].books[0]).toMatchObject({ title: "Dune", summary: "" });
    expect(history.days[1]).toMatchObject({ level: 0, fixed: true, summary: "Marked as read to keep your streak", books: [] });
  });

  it("sums the month from its days", () => {
    expect([history.readingDays, history.summary]).toEqual(["1 reading day", "42 pages · 1h 5m listened · 35m read"]);
    expect(historyMonth([], { month: "2026-10", today: "2026-12-24", fixedDays: none, firstDay: "2026-11-30" })).toMatchObject({
      readingDays: "Nothing logged this month",
      summary: "",
      days: [],
      // A month before the first entry has nothing before it either.
      firstMonth: "2026-10",
    });
    expect(historyMonth([], { month: "2026-12", today: "2026-12-24", fixedDays: none, firstDay: null }).firstMonth).toBe("2026-12");
  });

  it("counts a timed sitting that didn't move the place, read or listened", () => {
    const timed = historyMonth(
      [
        row("2026-12-05", "Dune", { minutes: 20, counted_minutes: 20 }),
        row("2026-12-06", "Hail Mary", { format: "audiobook", minutes: 30, counted_minutes: 30 }),
      ],
      { month: "2026-12", today: "2026-12-24", fixedDays: none, firstDay: null },
    );
    expect(timed.days.map((d) => [d.level, d.summary])).toEqual([[1, "20m read"], [1, "30m listened"]]);
    expect([timed.readingDays, timed.summary]).toEqual(["2 reading days", "30m listened · 20m read"]);
  });

  it("says how many books when their lengths aren't known", () => {
    const unknown = historyMonth(
      [row("2026-12-05", "A", { counted_percent: 4 }), row("2026-12-05", "B", { counted_percent: 6 }), row("2026-12-06", "A", { counted_percent: 3 })],
      { month: "2026-12", today: "2026-12-24", fixedDays: none, firstDay: null },
    );
    expect(unknown.days.map((d) => d.summary)).toEqual(["Read from 2 books", "3% of the book"]);
    expect(unknown.days[0].books.map((b) => b.summary)).toEqual(["4% of the book", "6% of the book"]);
  });
});

describe("dayToShow", () => {
  const december = historyMonth([row("2026-12-03", "Dune", { counted_pages: 5 })], { month: "2026-12", today: "2026-12-24", fixedDays: none, firstDay: null });
  const november = historyMonth([row("2026-11-12", "Dune", { counted_pages: 5 }), row("2026-11-02", "Dune", { counted_pages: 5 })], {
    month: "2026-11",
    today: "2026-12-24",
    fixedDays: none,
    firstDay: null,
  });

  it("opens on the day asked for when it is in the month and has come", () => {
    expect(dayToShow(december, "2026-12-03")).toBe("2026-12-03");
    expect(dayToShow(december, "2026-12-25")).toBe("2026-12-24");
    expect(dayToShow(december, "2026-11-03")).toBe("2026-12-24");
    expect(dayToShow(december, "2026-12-99")).toBe("2026-12-24");
  });

  it("else on today, or the last day of an earlier month with anything on it", () => {
    expect(dayToShow(december)).toBe("2026-12-24");
    expect(dayToShow(november)).toBe("2026-11-12");
    expect(dayToShow(historyMonth([], { month: "2026-10", today: "2026-12-24", fixedDays: none, firstDay: null }))).toBe("2026-10-01");
  });
});

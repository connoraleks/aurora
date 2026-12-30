import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  READING_PICTURES,
  STACK_BOOKS,
  bookInches,
  bookmarkCardData,
  bookmarkOthers,
  bookmarkProgress,
  dayHeadline,
  readingPicturesFor,
  stackCardData,
  stackEyebrow,
  stackHeadline,
  stackLine,
  topShelfCardData,
  topShelfLine,
  topShelfRows,
  type CopyDay,
  type FinishedCopy,
} from "./reading-pictures";
import { SHARE_CARD_EMPTY, SHARE_CARD_KINDS } from "./share-card";
import { shareCardFileName } from "./share-card-files";
import { fallbackPalette, spinePaint } from "./spines";
import type { DayActivity } from "./stats";

const day = (over: Partial<DayActivity> = {}): DayActivity => ({ date: "2026-12-24", pages: 0, seconds: 0, listenedPages: 0, percent: 0, minutes: 0, ...over });

describe("the bookmark", () => {
  it("counts pages read and heard, like the Today ring", () => {
    expect(dayHeadline(day({ pages: 42 }))).toEqual({ amount: "42", label: "pages today" });
    expect(dayHeadline(day({ pages: 1 }))).toEqual({ amount: "1", label: "page today" });
    expect(dayHeadline(day({ pages: 1_200, listenedPages: 40, seconds: 4_000 }))).toEqual({ amount: "1,240", label: "pages today" });
  });

  it("gives a day of only listening its time", () => {
    expect(dayHeadline(day({ listenedPages: 40, seconds: 4_800 }))).toEqual({ amount: "1h 20m", label: "listened today" });
    // An audiobook with no length: the pages it counts as.
    expect(dayHeadline(day({ listenedPages: 30 }))).toEqual({ amount: "30", label: "pages today" });
  });

  it("falls back to percent, then time, and has nothing for a day without reading", () => {
    // A day's share of a book is an amount: to the nearest, as the Today ring says it.
    expect(dayHeadline(day({ percent: 5.9 }))).toEqual({ amount: "6%", label: "read today" });
    expect(dayHeadline(day({ minutes: 25 }))).toEqual({ amount: "25m", label: "read today" });
    expect(dayHeadline(day())).toBeNull();
    expect(dayHeadline(undefined)).toBeNull();
    expect(bookmarkCardData(undefined, [])).toBeNull();
  });

  const copy = (title: string, pages: number, percent: number, to: number, hidden = false): CopyDay => ({ title, coverUrl: null, hidden, day: day({ pages, percent }), to });

  it("shows the book most of the day went to, with where it started and got to", () => {
    const card = bookmarkCardData(day({ pages: 50, percent: 20 }), [copy("Dune", 8, 2, 40), copy("Piranesi", 42, 15.2, 76.9)])!;
    expect(card.book).toEqual({ title: "Piranesi", coverUrl: null, from: 61, to: 76 });
    expect(card.others).toBe(1);
    expect(bookmarkProgress(card.book!)).toBe("61% to 76%");
  });

  it("never names a private book, but still counts its pages", () => {
    const card = bookmarkCardData(day({ pages: 60 }), [copy("Secret", 50, 10, 30, true), copy("Dune", 10, 2, 40)])!;
    expect(card.amount).toBe("60");
    expect(card.book!.title).toBe("Dune");
    expect(card.others).toBe(0);
    expect(bookmarkCardData(day({ pages: 50 }), [copy("Secret", 50, 10, 30, true)])).toEqual({ amount: "50", label: "pages today", book: null, others: 0 });
  });

  it("words the line under the bar", () => {
    const at = (from: number, to: number) => bookmarkProgress({ title: "Dune", coverUrl: null, from, to });
    expect([at(88, 100), at(40, 40), at(0, 12)]).toEqual(["Finished today", "40% read", "0% to 12%"]);
    expect([bookmarkOthers(0), bookmarkOthers(1), bookmarkOthers(3)]).toEqual([null, "and 1 more book", "and 3 more books"]);
  });
});

const finish = (title: string, over: Partial<FinishedCopy> = {}): FinishedCopy => ({
  bookId: title,
  title,
  author: "Frank Herbert",
  genre: "science-fiction",
  coverUrl: null,
  status: "finished",
  format: "physical",
  finishedOn: "2026-12-01",
  rating: null,
  pages: 444,
  seconds: null,
  isIssue: false,
  ...over,
});

describe("the stack", () => {
  it("adds up real thicknesses, the latest finish first", () => {
    const card = stackCardData([finish("Dune", { finishedOn: "2026-11-02" }), finish("Hyperion", { finishedOn: "2026-12-20", pages: 888 })])!;
    expect(card.books.map((b) => b.title)).toEqual(["Hyperion", "Dune"]);
    expect(card.inches).toBeCloseTo(bookInches(888) + bookInches(444));
    expect(card.pages).toBe(1332);
    expect(card.books[0]).toMatchObject({ author: "Herbert", style: "tech", palette: fallbackPalette("Hyperion") });
    expect(stackLine(card)).toBe("1,332 pages, November to December");
  });

  it("takes seven, without private books, comic issues or books with no finish date", () => {
    const rows = Array.from({ length: 9 }, (_, i) => finish(`Book ${i}`, { finishedOn: `2026-12-0${i + 1}` }));
    expect(stackCardData(rows)!.books.map((b) => b.title)).toEqual([8, 7, 6, 5, 4, 3, 2].map((i) => `Book ${i}`));
    expect(stackCardData(rows)!.books).toHaveLength(STACK_BOOKS);
    expect(stackCardData([finish("Secret", { hidden: true }), finish("Saga #1", { isIssue: true }), finish("Dune", { finishedOn: null })])).toBeNull();
  });

  it("wears each cover's own colors, toned as on the bookcase, when they're known", () => {
    const palette = { base: "#112233", accent: "#ffffff", ink: "#f4ebdd" };
    const [known, other] = stackCardData([finish("Dune", { coverUrl: "https://covers/a.jpg" }), finish("It", { coverUrl: "https://covers/b.jpg" })], { "https://covers/a.jpg": palette })!.books;
    expect(known.palette).toEqual(spinePaint(palette));
    expect(other.palette).toEqual(spinePaint(fallbackPalette("It")));
  });

  it("words its lines", () => {
    expect([stackEyebrow(1), stackEyebrow(2), stackEyebrow(7)]).toEqual(["My latest finish", "My last two finishes", "My last seven finishes"]);
    expect([stackHeadline(6.27)[0], stackHeadline(1.01)[0], stackHeadline(0.72)[0]]).toEqual(["6.3 inches", "1 inch", "0.7 inches"]);
    expect(stackLine({ pages: 300, from: "2026-12", to: "2026-12" })).toBe("300 pages, December");
    expect(stackLine({ pages: 300, from: "2025-11", to: "2026-01" })).toBe("300 pages, November 2025 to January 2026");
  });
});

describe("the top shelf", () => {
  it("ranks by stars, then by the latest finish", () => {
    const card = topShelfCardData([finish("Eight", { rating: 8 }), finish("Older ten", { rating: 10, finishedOn: "2026-01-01" }), finish("Undated ten", { rating: 10, finishedOn: null }), finish("Newer ten", { rating: 10 })], 40)!;
    expect(card.books.map((b) => b.title)).toEqual(["Newer ten", "Older ten", "Undated ten", "Eight"]);
    expect(topShelfLine(card.outOf)).toBe("The best of 40 books");
  });

  it("needs three it can show", () => {
    const rated = [finish("A", { rating: 9 }), finish("B", { rating: 7 })];
    expect(topShelfCardData(rated, 12)).toBeNull();
    expect(topShelfCardData([...rated, finish("Secret", { rating: 10, hidden: true }), finish("Unrated"), finish("Issue", { rating: 10, isIssue: true })], 12)).toBeNull();
  });

  it("stands one, then two, then four", () => {
    expect(topShelfRows([1, 2, 3, 4, 5, 6, 7])).toEqual([[1], [2, 3], [4, 5, 6, 7]]);
    expect(topShelfRows([1, 2, 3])).toEqual([[1], [2, 3]]);
  });
});

describe("where they're offered", () => {
  it("offers each once there's something on it", () => {
    expect(readingPicturesFor({ today: undefined, finished: 0 })).toEqual([]);
    expect(readingPicturesFor({ today: day({ pages: 3 }), finished: 1 })).toEqual(["bookmark", "stack"]);
    expect(readingPicturesFor({ today: day(), finished: 3 })).toEqual(["stack", "top_shelf"]);
  });

  it("has a file name and an empty message for each", () => {
    for (const kind of Object.keys(READING_PICTURES) as (keyof typeof READING_PICTURES)[]) {
      expect(SHARE_CARD_KINDS).toContain(kind);
      expect(SHARE_CARD_EMPTY[kind]).toBeTruthy();
      expect(shareCardFileName(kind)).toMatch(/^[a-z-]+\.png$/);
    }
  });

  it("is worded the same in the iPhone app", () => {
    const swift = readFileSync(join(__dirname, "../../ios/Aurora/Domain/ReadingPictures.swift"), "utf8");
    for (const { label, note, alt } of Object.values(READING_PICTURES)) for (const line of [label, note, alt]) expect(swift).toContain(`"${line}"`);
  });
});

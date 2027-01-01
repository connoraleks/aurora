import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { CLUB_TABS, CLUB_TAB_WORDS, booksRow, clubBanner, clubTab, leaderLine, readingTogetherSince, readingWaits, sinceStat } from "./club-tabs";
import { BANNER_MAX } from "./favorite-books";

const book = (id: string, title = `Book ${id}`, cover: string | null = `https://x/${id}.jpg`) => ({ id, title, authors: [], cover_url: cover });
const many = (from: string, n: number) => Array.from({ length: n }, (_, i) => book(`${from}${i}`));

describe("a club's tabs", () => {
  it("opens on Reading, unless the address says another", () => {
    expect(clubTab(null)).toBe("reading");
    expect(clubTab("nonsense")).toBe("reading");
    expect(clubTab("shelf")).toBe("shelf");
    expect(clubTab("members")).toBe("members");
  });

  it("counts what waits on Reading", () => {
    expect(readingWaits({ chat: 0, yourVote: false, comments: 0, reports: 0 })).toBe(0);
    expect(readingWaits({ chat: 2, yourVote: true, comments: 3, reports: 1 })).toBe(7);
  });

  it("leads to what's up next, or to the club's books", () => {
    expect(booksRow("Emma", 3)).toEqual({ title: "Up next", status: "Emma" });
    expect(booksRow(null, 3)).toEqual({ title: "Books", status: "3 finished" });
    expect(booksRow(null, 0)).toEqual({ title: "Books", status: "Up next and past books" });
  });
});

it("says who leads the week", () => {
  const nameOf = (id: string) => (id === "me" ? "You" : "Ana");
  expect(leaderLine([{ user_id: "a", days_this_week: 5 }, { user_id: "me", days_this_week: 2 }], nameOf)).toBe("Ana read on 5 days this week");
  expect(leaderLine([{ user_id: "me", days_this_week: 1 }], nameOf)).toBe("You read on 1 day this week");
  for (const board of [[], [{ user_id: "a", days_this_week: 0 }]]) expect(leaderLine(board, nameOf)).toBe("Nobody has read yet this week");
});

describe("the covers across a club's header", () => {
  const none = { finished: [], current: null, upNext: [], shared: [] };

  it("starts with what the club read together, and fills up with books in common", () => {
    const shown = clubBanner({ finished: many("f", 2), current: book("now"), upNext: [book("next")], shared: many("s", 3) });
    expect(shown.map((b) => b.id)).toEqual(["f0", "f1", "now", "next", "s0", "s1", "s2"]);
    expect(clubBanner({ ...none, finished: many("f", 9), shared: many("s", 9) })).toHaveLength(BANNER_MAX);
  });

  it("stays plain with less than a row", () => {
    expect(clubBanner(none)).toEqual([]);
    expect(clubBanner({ ...none, finished: many("f", 4) })).toEqual([]);
    expect(clubBanner({ ...none, finished: many("f", 5) })).toHaveLength(5);
  });

  it("leaves out a book without a cover, and one already there in any edition", () => {
    const shown = clubBanner({ finished: [...many("f", 4), book("bare", "Bare", null)], current: book("f1"), upNext: [book("other", "BOOK f0!")], shared: many("s", 1) });
    expect(shown.map((b) => b.id)).toEqual(["f0", "f1", "f2", "f3", "s0"]);
  });
});

describe("since when a club reads together", () => {
  const made = "2026-12-10";

  it("is the first book it read before it came here", () => {
    expect(readingTogetherSince([{ year: 2026, month: 12 }, { year: 2024, month: 9 }, { year: 2024, month: 3 }, { year: null, month: null }], made)).toEqual({ year: 2024, month: 3 });
    expect(readingTogetherSince([{ year: 2026, month: 11 }], made)).toEqual({ year: 2026, month: 11 });
    // Somebody wasn't sure: it may have been before March.
    expect(readingTogetherSince([{ year: 2024, month: 3 }, { year: 2024, month: null }], made)).toEqual({ year: 2024, month: null });
  });

  it("says nothing new for a club that started here", () => {
    for (const books of [[], [{ year: null, month: null }], [{ year: 2026, month: 12 }], [{ year: 2026, month: null }], [{ year: 2027, month: 1 }]]) expect(readingTogetherSince(books, made)).toBeNull();
  });

  it("reads as a number of its own", () => {
    expect(sinceStat({ year: 2024, month: 3 })).toEqual({ value: "2024", label: "since March" });
    expect(sinceStat({ year: 2024, month: null })).toEqual({ value: "2024", label: "first book" });
  });
});

it("says the same on iPhone", () => {
  const swift = readFileSync(join(process.cwd(), "ios/Aurora/Domain/ClubTabs.swift"), "utf8");
  for (const word of [...Object.values(CLUB_TAB_WORDS), ...CLUB_TABS.map((t) => t.label), "first book", "since "]) expect(swift).toContain(`"${word}`);
});

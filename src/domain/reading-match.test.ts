import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { MATCH_COVERS, READING_MATCH_SHARE, matchNames, matchPercent, matchedBooks, readingMatchData, type RatedCopy } from "./reading-match";

const copy = (title: string, rating: number, more: Partial<RatedCopy> = {}): RatedCopy => ({
  bookId: title,
  openLibraryId: null,
  title,
  authors: ["Ann Author"],
  coverUrl: null,
  rating,
  isIssue: false,
  hidden: false,
  ...more,
});
const people = { me: "Sam Whitlock", friend: "Maya Okafor" };

describe("a reading match", () => {
  it("scores how close two readers' ratings are, rounded down", () => {
    expect(matchPercent([{ mine: 10, theirs: 10 }, { mine: 2, theirs: 2 }])).toBe(100);
    // A star apart keeps two thirds of a book; three stars apart, or more, keeps nothing.
    expect(matchPercent([{ mine: 10, theirs: 8 }])).toBe(66);
    expect(matchPercent([{ mine: 10, theirs: 4 }])).toBe(0);
    expect(matchPercent([{ mine: 10, theirs: 1 }, { mine: 7, theirs: 7 }])).toBe(50);
  });

  it("pairs the books both rated, in any edition, once each", () => {
    const mine = [copy("Emma", 6, { coverUrl: "my-emma" }), copy("The Shining", 10, { bookId: "a", openLibraryId: "OL1W" }), copy("Only Mine", 9)];
    const theirs = [copy("Emma: A Novel", 8, { bookId: "b", coverUrl: "their-emma" }), copy("El resplandor", 4, { bookId: "c", openLibraryId: "OL1W" }), copy("Only Theirs", 9)];
    expect(matchedBooks(mine, theirs)).toEqual([
      { title: "Emma", coverUrl: "my-emma", mine: 6, theirs: 8 },
      { title: "The Shining", coverUrl: null, mine: 10, theirs: 4 },
    ]);
    // Two editions on one shelf can't both pair with the other's one copy.
    expect(matchedBooks([copy("Emma", 6), copy("Emma", 7, { bookId: "second" })], [copy("Emma", 8)])).toHaveLength(1);
  });

  it("leaves out private books and single comic issues", () => {
    expect(matchedBooks([copy("Secret", 9, { hidden: true }), copy("Saga #1", 9, { isIssue: true })], [copy("Secret", 9), copy("Saga #1", 9)])).toEqual([]);
  });

  it("waits for three books", () => {
    const two = [{ title: "A", coverUrl: null, mine: 8, theirs: 8 }, { title: "B", coverUrl: null, mine: 8, theirs: 8 }];
    expect(readingMatchData(people, two)).toBeNull();
    expect(readingMatchData(people, [...two, { title: "C", coverUrl: null, mine: 4, theirs: 4 }])).toMatchObject({ percent: 100, books: 3, argument: null });
  });

  it("finds what both loved and the biggest argument", () => {
    const book = (title: string, mine: number, theirs: number) => ({ title, coverUrl: null, mine, theirs });
    const match = readingMatchData(people, [book("Hyperion", 10, 10), book("Emma", 9, 8), book("The Shining", 9, 4), book("It", 6, 9)])!;
    expect(match.loved).toEqual({ title: "We both gave five stars to", books: [{ title: "Hyperion", coverUrl: null }] });
    expect(match.argument?.title).toBe("The Shining");
    // No fives in common: the ones both gave four or more.
    expect(readingMatchData(people, [book("Emma", 9, 8), book("It", 6, 7), book("Dune", 3, 3)])).toMatchObject({ loved: { title: "We both loved" }, argument: null });
    expect(readingMatchData(people, [book("It", 6, 7), book("Dune", 3, 3), book("Kim", 2, 9)])!.loved).toBeNull();
    expect(readingMatchData(people, Array.from({ length: 9 }, (_, i) => book(`Book ${i}`, 10, 10)))!.loved!.books).toHaveLength(MATCH_COVERS);
  });

  it("names nobody unless asked", () => {
    expect(matchNames(people, false)).toEqual({ me: "Me", friend: "A friend" });
    expect(matchNames(people, true)).toEqual({ me: "Sam", friend: "Maya" });
  });

  it("is worded the same in the iPhone app", () => {
    const swift = readFileSync(join(__dirname, "../../ios/Aurora/Domain/ReadingMatch.swift"), "utf8");
    for (const line of Object.values(READING_MATCH_SHARE)) expect(swift).toContain(JSON.stringify(line));
  });
});

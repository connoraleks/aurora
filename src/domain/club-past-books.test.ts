import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";
import { MONTHS, PAST_AT_ONCE, PAST_IDEAS, PAST_WORDS, pastBookIdeas, pastMonths, pastYears, readByLine, readWhen } from "./club-past-books";

const shared = (id: string, title = id, ...authors: string[]) => ({ id, title, authors, cover_url: null, readers: ["a", "b"] });

describe("when a club read a book", () => {
  it("is as much as anyone remembers", () => {
    expect(readWhen({ year: 2024, month: 3 })).toBe("Mar 2024");
    expect(readWhen({ year: 2024, month: 3 }, true)).toBe("March 2024");
    expect(readWhen({ year: 2024, month: null })).toBe("2024");
    expect(readWhen({ year: null, month: null })).toBeNull();
  });

  it("is never a month that hasn't come", () => {
    expect(pastYears("2027-01-01").slice(0, 2)).toEqual([2027, 2026]);
    expect(pastMonths(2027, "2027-02-10")).toEqual([1, 2]);
    expect(pastMonths(2026, "2027-02-10")).toHaveLength(12);
  });
});

describe("books the club may have read together", () => {
  it("are ones several members finished that it doesn't have, in any edition", () => {
    expect(pastBookIdeas([shared("a"), shared("b", "Dune"), shared("c")], [{ id: "a", title: "Other", authors: [] }, { id: "x", title: "DUNE!", authors: [] }]).map((b) => b.id)).toEqual(["c"]);
    expect(pastBookIdeas(Array.from({ length: 30 }, (_, i) => shared(`b${i}`)), [])).toHaveLength(PAST_IDEAS);
    // Two books that share a title are two books.
    const has = [{ id: "x", title: "Circe", authors: ["Madeline Miller"] }];
    expect(pastBookIdeas([shared("a", "Circe", "Madeline Miller", "A Translator"), shared("b", "Circe", "Lisa Moore")], has).map((b) => b.id)).toEqual(["b"]);
    expect(readByLine(2)).toBe("Two of you have read it");
    expect(readByLine(4)).toBe("4 of you have read it");
  });
});

describe("the iPhone app's copy", () => {
  const swift = readFileSync("ios/Aurora/Domain/ClubPastBooks.swift", "utf8").replace("\\(atOnce)", String(PAST_AT_ONCE));
  it("says the same", () => {
    for (const words of Object.values(PAST_WORDS).filter((w) => typeof w === "string")) expect(swift).toContain(`"${words}"`);
    expect(PAST_WORDS.leave(1)).toBe("Leave without adding this book?");
    expect(PAST_WORDS.leave(2)).toBe("Leave without adding these books?");
    expect(readFileSync("ios/Aurora/Clubs/PastBooksSheet.swift", "utf8")).toContain('"Leave without adding \\(picked.count == 1 ? "this book" : "these books")?"');
    for (const month of MONTHS) expect(swift).toContain(`"${month}"`);
  });
});

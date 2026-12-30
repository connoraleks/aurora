import { describe, expect, it } from "vitest";
import { type ClubCard, bookCardClubLine, clubMenuLinks, clubMenuReading, clubProgressLabel, clubReading, myProgressLabel, newCommentsLabel, roundAction, roundLine } from "./club-cards";

describe("club card words", () => {
  it("counts new comments", () => {
    expect(newCommentsLabel(0)).toBe("No new comments");
    expect(newCommentsLabel(1)).toBe("1 new comment");
    expect(newCommentsLabel(3)).toBe("3 new comments");
  });

  it("says where you and the club are", () => {
    expect(myProgressLabel(null)).toBe("You haven't started");
    expect(myProgressLabel(43.7)).toBe("You 43%");
    expect(myProgressLabel(100)).toBe("You finished");
    expect(clubProgressLabel(50.6, 4)).toBe("Club average 51%");
    expect(clubProgressLabel(null, 0)).toBeNull();
  });

  it("describes an open round", () => {
    expect(roundLine({ id: "r", status: "voting", nominations: 3 })).toBe("Voting is open: 3 nominations");
    expect(roundLine({ id: "r", status: "voting", nominations: 1 })).toBe("Voting is open: 1 nomination");
    expect(roundLine({ id: "r", status: "nominating", nominations: 0 })).toBe("Taking nominations for the next book");
    expect(roundLine({ id: "r", status: "nominating", nominations: 2 })).toBe("Taking nominations: 2 so far");
    expect(roundAction({ id: "r", status: "voting", nominations: 3 })).toBe("Vote");
    expect(roundAction({ id: "r", status: "nominating", nominations: 0 })).toBe("Nominate");
  });
});

describe("the menu behind a club's card", () => {
  const card: ClubCard = {
    clubId: "c",
    clubBookId: "cb",
    bookId: "b",
    bookTitle: "Dune",
    bookAuthors: [],
    coverUrl: null,
    myPercent: 40,
    averagePercent: 30,
    readers: 3,
    newComments: 0,
    meeting: { id: "m", title: "Part one", startsAt: "2026-12-30T00:00:00Z", timeZone: "UTC" },
    round: { id: "r", status: "voting", nominations: 3 },
  };

  it("goes to everything the card shows, the club first", () => {
    expect(clubMenuLinks("c", card)).toEqual([
      { label: "View club", href: "/clubs/c" },
      { label: "View book", href: "/books/b" },
      { label: "Discussion", href: "/clubs/c/books/cb" },
      { label: "Vote", href: "/clubs/c/vote" },
      { label: "Next meeting", href: "/clubs/c/meetings/m" },
    ]);
  });

  it("leaves out what the club doesn't have", () => {
    const between: ClubCard = { ...card, clubBookId: null, bookId: null, bookTitle: null, myPercent: null, meeting: null, round: { id: "r", status: "nominating", nominations: 0 } };
    expect(clubMenuLinks("c", between).map((l) => l.label)).toEqual(["View club", "Nominate"]);
    expect(clubMenuLinks("c", undefined).map((l) => l.label)).toEqual(["View club"]);
  });

  it("offers logging a book you have, starting one you don't, and neither once finished", () => {
    expect(clubMenuReading(card)).toBe("log");
    expect(clubMenuReading({ ...card, myPercent: 0 })).toBe("log");
    expect(clubMenuReading({ ...card, myPercent: null })).toBe("start");
    expect(clubMenuReading({ ...card, myPercent: 100 })).toBeNull();
    expect(clubMenuReading({ ...card, bookId: null, myPercent: null })).toBeNull();
    expect(clubMenuReading(undefined)).toBeNull();
  });
});

// The same cases as testTheClubOnTheBookCard and testTheBookCardsClubLine in ClubCardsDiscussionTests.swift.
describe("the club on the card of the book you're reading", () => {
  const card = (clubId: string, over: Partial<ClubCard> = {}): ClubCard => ({
    clubId,
    clubBookId: `${clubId}-book`,
    bookId: "stoner",
    bookTitle: "Stoner",
    bookAuthors: [],
    coverUrl: null,
    myPercent: 2,
    averagePercent: 20,
    readers: 2,
    newComments: 0,
    meeting: null,
    round: null,
    ...over,
  });
  const meets = (startsAt: string) => ({ meeting: { id: "m", title: "Halfway", startsAt, timeZone: "UTC" } });

  it("is one that reads this book now", () => {
    expect(clubReading("stoner", [])).toBeNull();
    expect(clubReading("stoner", [card("a", { bookId: "dune" }), card("b", { clubBookId: null })])).toBeNull();
    expect(clubReading("stoner", [card("a", { bookId: "dune" }), card("b")])?.clubId).toBe("b");
  });

  it("is the one that meets first, then the one with most readers", () => {
    const soon = card("soon", meets("2027-01-10T19:00:00Z"));
    const later = card("later", { ...meets("2027-01-20T19:00:00Z"), readers: 9 });
    const big = card("big", { readers: 5 });
    expect(clubReading("stoner", [big, later, soon])?.clubId).toBe("soon");
    expect(clubReading("stoner", [card("small"), big])?.clubId).toBe("big");
    expect(clubReading("stoner", [card("b"), card("a")])?.clubId).toBe("a");
  });

  it("says when it meets, or by when it finishes, or who it is", () => {
    const line = (meetingAt: string | null, finishBy: string | null) =>
      bookCardClubLine({ clubName: "The Night Readers", meetingAt, finishBy, today: "2026-12-30", timeZone: "America/New_York" });
    // 1 AM in London on the 11th is still the 10th in New York.
    expect(line("2027-01-11T01:00:00Z", "2027-01-16")).toBe("Your club meets Sun, Jan 10");
    expect(line(null, "2027-01-16")).toBe("Your club finishes by Jan 16");
    expect(line(null, "2026-12-30")).toBe("Your club finishes by Dec 30");
    expect(line(null, "2026-12-29")).toBe("With The Night Readers");
    expect(line(null, null)).toBe("With The Night Readers");
  });
});

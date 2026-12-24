import { describe, expect, it } from "vitest";
import { type ClubCard, clubMenuLinks, clubMenuReading, clubProgressLabel, myProgressLabel, newCommentsLabel, roundAction, roundLine } from "./club-cards";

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

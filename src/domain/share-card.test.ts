import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  LIBRARY_CARD_COVERS,
  LIBRARY_CARD_NAMELESS,
  STREAK_STRIP_DAYS,
  clubPickEyebrow,
  clubPickFacts,
  finishedEyebrow,
  finishedFacts,
  libraryCardAddress,
  libraryCardFacts,
  libraryCardLinkPath,
  libraryCardNote,
  libraryCardShelfLabel,
  libraryCardTitle,
  meetingWhen,
  ratingStars,
  streakCardData,
  streakFacts,
  yearCardData,
  yearFacts,
  type FinishedCardData,
  type LibraryCardData,
  type YearShelfRow,
} from "./share-card";
import { shareCardFileName } from "./share-card-files";
import type { DayActivity } from "./stats";

const finished: FinishedCardData = {
  title: "Piranesi",
  author: "Susanna Clarke",
  coverUrl: null,
  format: "physical",
  startedOn: "2026-12-02",
  finishedOn: "2026-12-16",
  rating: 9,
  pages: 272,
  seconds: null,
  bookOfYear: 23,
  isIssue: false,
};

describe("finished book picture", () => {
  it("says how long it took, how long the book is and which book of the year it was", () => {
    expect(finishedEyebrow(finished)).toBe("Finished Dec 16");
    expect(finishedFacts(finished)).toEqual(["Read in 15 days", "272 pages", "Book 23 of 2026"]);
  });

  it("gives listening time for an audiobook and a day for a one-sitting read", () => {
    expect(finishedFacts({ ...finished, format: "audiobook", seconds: 28_800, startedOn: "2026-12-16" })).toEqual(["Read in a day", "8h listened", "Book 23 of 2026"]);
  });

  it("leaves out what it doesn't know, and a comic issue isn't a book of the year", () => {
    expect(finishedFacts({ ...finished, startedOn: null, pages: null, bookOfYear: null })).toEqual([]);
    expect(finishedFacts({ ...finished, isIssue: true })).toEqual(["Read in 15 days", "272 pages"]);
    expect(finishedEyebrow({ finishedOn: null, isIssue: true })).toBe("Read");
  });

  it("turns a 1-10 rating into half stars", () => {
    expect(ratingStars(9)).toBe(4.5);
    expect(ratingStars(10)).toBe(5);
    expect(ratingStars(1)).toBe(0.5);
    expect(ratingStars(null)).toBe(0);
  });
});

function days(dates: string[]): Map<string, DayActivity> {
  return new Map(dates.map((date) => [date, { date, pages: 10, seconds: 0, listenedPages: 5, percent: 3 }]));
}

describe("streak picture", () => {
  it("counts the streak's pages, listening included, and fills four weeks ending today", () => {
    const d = days(["2026-12-14", "2026-12-15", "2026-12-16", "2026-12-10"]);
    const card = streakCardData(d, { current: 3, longest: 3, atRisk: false }, "2026-12-16")!;
    expect(card.pagesInStreak).toBe(45);
    expect(card.strip).toHaveLength(STREAK_STRIP_DAYS);
    expect(card.strip.at(-1)).toBe(true);
    expect(card.strip.at(-7)).toBe(true); // Dec 10
    expect(card.strip.at(-4)).toBe(false); // Dec 13
    expect(streakFacts(card)).toEqual(["My longest yet", "45 pages along the way"]);
  });

  it("counts back from yesterday while today is still open", () => {
    const card = streakCardData(days(["2026-12-14", "2026-12-15"]), { current: 2, longest: 9, atRisk: true }, "2026-12-16")!;
    expect(card.pagesInStreak).toBe(30);
    expect(card.strip.at(-1)).toBe(false);
    expect(streakFacts(card)[0]).toBe("Longest: 9 days");
  });

  it("has nothing to share without a streak", () => {
    expect(streakCardData(new Map(), { current: 0, longest: 4, atRisk: false }, "2026-12-16")).toBeNull();
  });
});

describe("club pick picture", () => {
  const pick = {
    clubName: "The Night Owls",
    status: "upcoming" as const,
    title: "The Left Hand of Darkness",
    author: "Ursula K. Le Guin",
    coverUrl: null,
    finishBy: "2027-01-30",
    members: 6,
    meeting: { startsAt: "2027-01-09T00:00:00Z", timeZone: "America/New_York" },
  };

  it("shows the meeting in the organizer's zone and never a place", () => {
    expect(clubPickEyebrow("upcoming")).toBe("Our next pick");
    expect(clubPickEyebrow("current")).toBe("Now reading");
    expect(clubPickFacts(pick)).toEqual(["Finish by Jan 30", "Meeting Fri, Jan 8 · 7:00 PM EST", "6 readers in the club"]);
    expect(meetingWhen("2027-01-09T00:00:00Z", "Not/AZone")).toBe("Sat, Jan 9");
  });

  it("drops what isn't set, and a one-person club doesn't count itself", () => {
    expect(clubPickFacts({ ...pick, finishBy: null, meeting: null, members: 1 })).toEqual([]);
  });
});

const row = (over: Partial<YearShelfRow>): YearShelfRow => ({
  title: "A book",
  coverUrl: "https://covers.openlibrary.org/b/id/1-L.jpg",
  status: "finished",
  format: "physical",
  finishedOn: "2026-03-01",
  rating: null,
  pages: 300,
  seconds: null,
  isIssue: false,
  ...over,
});

describe("year in books picture", () => {
  it("counts every book finished that year, imported or logged, newest covers first", () => {
    const card = yearCardData(
      [
        row({ title: "Old import", finishedOn: "2026-01-04", rating: 9, coverUrl: "https://covers.openlibrary.org/b/id/old-L.jpg" }),
        row({ title: "March one", finishedOn: "2026-03-02", rating: 9 }),
        row({ title: "March two", finishedOn: "2026-03-20", format: "audiobook", seconds: 36_000, coverUrl: null }),
        row({ title: "Issue", finishedOn: "2026-04-01", isIssue: true, pages: 24 }),
        row({ title: "Last year", finishedOn: "2025-12-31" }),
        row({ title: "Stopped", status: "did_not_finish", finishedOn: "2026-05-01" }),
      ],
      2026,
    )!;
    expect(card.books).toBe(3);
    expect(card.issues).toBe(1);
    expect(card.pages).toBe(624);
    expect(card.seconds).toBe(36_000);
    expect(card.covers.at(-1)).toEqual({ title: "Old import", url: "https://covers.openlibrary.org/b/id/old-L.jpg" });
    expect(card.covers).toHaveLength(2);
    // The later of two equal ratings.
    expect(card.topRated).toEqual({ title: "March one", rating: 9 });
    expect(card.busiestMonth).toEqual({ month: 2, books: 2 });
    expect(yearFacts(card)).toEqual(["624 pages · 10h listened", "and 1 comic issue", "Most in March: 2 books", "Top rated: March one"]);
  });

  it("is empty for a year with nothing finished", () => {
    expect(yearCardData([row({ finishedOn: "2025-02-01" })], 2026)).toBeNull();
  });
});

describe("file names", () => {
  it("names each picture after what it shows", () => {
    expect(shareCardFileName("finished", "Piranesi")).toBe("piranesi-finished.png");
    expect(shareCardFileName("streak")).toBe("reading-streak.png");
    expect(shareCardFileName("club_pick", "The Night Owls!")).toBe("the-night-owls-pick.png");
    expect(shareCardFileName("club_finish", "The Night Owls!")).toBe("the-night-owls-ratings.png");
    expect(shareCardFileName("year", 2026)).toBe("2026-in-books.png");
    expect(shareCardFileName("portrait")).toBe("reader-portrait.png");
    expect(shareCardFileName("library_card")).toBe("library-card.png");
  });
});

describe("library card", () => {
  const card: LibraryCardData = { name: "Sam Reader", username: "sam_reader", since: 2026, headline: "Night-owl fantasy reader", books: 133, favorites: [] };

  it("names the reader, their handle and their page", () => {
    expect(libraryCardTitle(card, true)).toBe("Sam Reader");
    expect(libraryCardFacts(card, true)).toEqual(["@sam_reader", "Night-owl fantasy reader", "Reader since 2026", "133 books read"]);
    expect(libraryCardAddress(card, true)).toBe("bookworms.live/people/sam_reader");
    expect(libraryCardLinkPath("sam_reader", true)).toBe("/people/sam_reader");
  });

  it("carries nothing that says who it is once the name is off", () => {
    expect(libraryCardTitle(card, false)).toBe("Night-owl fantasy reader");
    expect(libraryCardFacts(card, false)).toEqual(["Reader since 2026", "133 books read"]);
    expect(libraryCardAddress(card, false)).toBe("bookworms.live");
    expect(libraryCardLinkPath("sam_reader", false)).toBe("/");
    const all = [libraryCardTitle(card, false), ...libraryCardFacts(card, false), libraryCardAddress(card, false), libraryCardLinkPath(card.username, false)].join(" ");
    expect(all).not.toContain("Sam");
    expect(all).not.toContain("sam_reader");
  });

  it("still reads well for someone new", () => {
    const fresh = { ...card, headline: null, books: 0 };
    expect(libraryCardTitle(fresh, false)).toBe(LIBRARY_CARD_NAMELESS);
    expect(libraryCardFacts(fresh, true)).toEqual(["@sam_reader", "Reader since 2026"]);
    expect(libraryCardFacts({ ...fresh, books: 1 }, false)).toEqual(["Reader since 2026", "1 book read"]);
  });

  it("calls a full row the Top 8 and fewer favorites", () => {
    expect(libraryCardShelfLabel(LIBRARY_CARD_COVERS)).toBe("Top 8");
    expect(libraryCardShelfLabel(3)).toBe("Favorites");
  });

  it("says under the picture whether it names you", () => {
    expect(libraryCardNote(true)).toContain("your name");
    expect(libraryCardNote(false)).toContain("doesn't name you");
  });

  it("says the same on the iPhone", () => {
    const swift = readFileSync(join(process.cwd(), "ios/Aurora/Domain/ShareCard.swift"), "utf8");
    expect(swift).toContain(`"kind": "library_card"`);
    expect(swift).toContain(`"${shareCardFileName("library_card")}"`);
    expect(swift).toContain(`"${libraryCardNote(true)}"`);
    expect(swift).toContain(`"${libraryCardNote(false)}"`);
  });
});

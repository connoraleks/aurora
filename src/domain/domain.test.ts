import { describe, expect, it } from "vitest";
import { formatInviteCode, isWellFormedInviteCode, normalizeInviteCode } from "./invites";
import { containsProfanity, displayText, maskProfanity } from "./moderation";
import { dedupeCandidates, parseGoogleBooks, parseOpenLibrary, toIsbn13 } from "./book-search";
import {
  clampPercent,
  defaultMode,
  describeProgress,
  formatDuration,
  parseDuration,
  parseProgressEntry,
  toClock,
  toPercent,
} from "./progress";
import { canSeeAnchor, effectivePosition, lockedMessage, replyAnchor } from "./spoilers";
import { usernameSchema } from "./usernames";

describe("progress", () => {
  it("converts pages, time and percent", () => {
    expect(toPercent({ kind: "page", page: 136, totalPages: 272 })).toBe(50);
    expect(toPercent({ kind: "time", positionSeconds: 9000, totalSeconds: 36000 })).toBe(25);
    expect(toPercent({ kind: "percent", percent: 33.333 })).toBe(33.33);
    expect(toPercent({ kind: "page", page: 400, totalPages: 272 })).toBe(100);
    expect(() => toPercent({ kind: "page", page: 1, totalPages: 0 })).toThrow();
  });

  it("clamps junk", () => {
    expect(clampPercent(Number.NaN)).toBe(0);
    expect(clampPercent(-5)).toBe(0);
  });

  it("parses and formats durations", () => {
    expect(parseDuration("1:02:03")).toBe(3723);
    expect(parseDuration("4:30")).toBe(16200);
    expect(parseDuration("45m")).toBe(2700);
    expect(parseDuration("3h 20m")).toBe(12000);
    expect(parseDuration("12:75")).toBeNull();
    expect(parseDuration("soon")).toBeNull();
    expect(formatDuration(12000)).toBe("3h 20m");
  });

  it("describes progress per format", () => {
    expect(describeProgress("audiobook", 42.7)).toBe("42% listened");
    expect(describeProgress("physical", 100)).toBe("Finished");
    expect(describeProgress(null, 0)).toBe("Not started");
  });
});

describe("spoilers", () => {
  it("mirrors the database gate", () => {
    expect(effectivePosition(null)).toBe(0);
    expect(canSeeAnchor(0, null)).toBe(true);
    expect(canSeeAnchor(60, { percent: 25, finished: false, spoilerShield: true })).toBe(false);
    expect(canSeeAnchor(60, { percent: 25, finished: false, spoilerShield: false })).toBe(true);
    expect(canSeeAnchor(60, { percent: 25, finished: true, spoilerShield: true })).toBe(true);
    expect(replyAnchor(0, 60)).toBe(60);
  });

  it("explains what's locked", () => {
    expect(lockedMessage(0, null)).toBeNull();
    expect(lockedMessage(3, 59.2)).toBe("3 comments further ahead, the next at 60%. Keep reading to unlock.");
  });
});

describe("moderation", () => {
  it("masks whole words only", () => {
    expect(maskProfanity("What the shit")).toBe("What the s•••");
    expect(maskProfanity("Scunthorpe and Dickens")).toBe("Scunthorpe and Dickens");
    expect(containsProfanity("bastard!")).toBe(true);
    expect(containsProfanity("lovely")).toBe(false);
    expect(displayText("shit", false)).toBe("shit");
  });
});

describe("invites and usernames", () => {
  it("normalises codes", () => {
    expect(normalizeInviteCode(" abcde-fgh23 ")).toBe("ABCDEFGH23");
    expect(isWellFormedInviteCode("abcde-fgh23")).toBe(true);
    expect(isWellFormedInviteCode("ABCDEFGHI0")).toBe(false);
    expect(formatInviteCode("ABCDEFGH23")).toBe("ABCDE-FGH23");
  });

  it("validates usernames", () => {
    expect(usernameSchema.parse(" Connor_A ")).toBe("connor_a");
    expect(usernameSchema.safeParse("no").success).toBe(false);
    expect(usernameSchema.safeParse("has space").success).toBe(false);
  });
});

describe("progress entry", () => {
  it("parses pages, time and percent", () => {
    expect(parseProgressEntry("page", "136", "272")).toMatchObject({ percent: 50, page: 136, totalPages: 272 });
    expect(parseProgressEntry("time", "2:30", "10h")).toMatchObject({ percent: 25, positionSeconds: 9000, totalSeconds: 36000 });
    expect(parseProgressEntry("percent", "42%", null)).toMatchObject({ percent: 42, page: null });
    expect(parseProgressEntry("left", "7h 30m", "10h")).toMatchObject({ percent: 25, positionSeconds: 9000, totalSeconds: 36000 });
  });

  it("explains bad input", () => {
    expect(parseProgressEntry("page", "300", "272")).toHaveProperty("error");
    expect(parseProgressEntry("page", "12", "")).toHaveProperty("error");
    expect(parseProgressEntry("time", "soon", "10:00")).toHaveProperty("error");
    expect(parseProgressEntry("left", "11h", "10h")).toHaveProperty("error");
    expect(parseProgressEntry("percent", "140", null)).toHaveProperty("error");
  });

  it("picks a mode per format and formats clocks", () => {
    expect(defaultMode("audiobook")).toBe("left");
    expect(defaultMode("ebook")).toBe("percent");
    expect(defaultMode(null)).toBe("page");
    expect(toClock(3725)).toBe("1:02");
  });
});

describe("book search", () => {
  it("validates and converts ISBNs", () => {
    expect(toIsbn13("0-306-40615-2")).toBe("9780306406157");
    expect(toIsbn13("978-0-306-40615-7")).toBe("9780306406157");
    expect(toIsbn13("9780306406158")).toBeNull();
    expect(toIsbn13("123")).toBeNull();
  });

  it("normalises Open Library results", () => {
    const [book] = parseOpenLibrary({
      docs: [
        {
          key: "/works/OL20048417W",
          title: "Piranesi",
          author_name: ["Susanna Clarke"],
          first_publish_year: 2020,
          cover_i: 10450129,
          number_of_pages_median: 272,
          isbn: ["0306406152", "9781635575637"],
        },
        { key: "/works/x" },
      ],
    });
    expect(book).toEqual({
      title: "Piranesi",
      subtitle: null,
      authors: ["Susanna Clarke"],
      coverUrl: "https://covers.openlibrary.org/b/id/10450129-L.jpg",
      publishedYear: 2020,
      pageCount: 272,
      isbn13: "9781635575637",
      openLibraryId: "OL20048417W",
      googleBooksId: null,
    });
    expect(parseOpenLibrary({ nope: true })).toEqual([]);
  });

  it("normalises Google Books results and upgrades covers to https", () => {
    const [book] = parseGoogleBooks({
      items: [
        {
          id: "abc123",
          volumeInfo: {
            title: "Piranesi",
            authors: ["Susanna Clarke"],
            publishedDate: "2020-09-15",
            pageCount: 245,
            industryIdentifiers: [{ type: "ISBN_10", identifier: "0306406152" }],
            imageLinks: { thumbnail: "http://books.google.com/x.jpg" },
          },
        },
      ],
    });
    expect(book).toMatchObject({ googleBooksId: "abc123", publishedYear: 2020, isbn13: "9780306406157", coverUrl: "https://books.google.com/x.jpg" });
  });

  it("drops duplicates", () => {
    const base = parseOpenLibrary({ docs: [{ key: "/works/a", title: "Piranesi", author_name: ["Susanna Clarke"] }] })[0];
    expect(dedupeCandidates([base, { ...base, openLibraryId: "b" }])).toHaveLength(1);
  });
});

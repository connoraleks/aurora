import { describe, expect, it } from "vitest";
import {
  cleanDescription,
  compactCount,
  descriptionSourceUrl,
  headlineRating,
  pagesDelta,
  peopleFoldLine,
  peopleSummary,
  personLine,
  readingSpan,
  sortPeople,
  type BookPerson,
} from "./book-page";

describe("cleanDescription", () => {
  it("reads Open Library's two shapes", () => {
    const text = "A Victorian inventor travels to the year 802,701.";
    expect(cleanDescription(text)).toBe(text);
    expect(cleanDescription({ type: "/type/text", value: text })).toBe(text);
  });

  it("drops source notes, link definitions and trailers", () => {
    const raw = [
      "The Time Traveller builds a machine. ([source][1])",
      "",
      "He meets the [Eloi](https://en.wikipedia.org/wiki/Eloi) and the **Morlocks**.",
      "",
      "----------",
      "Also contained in:",
      "- [Works](https://openlibrary.org/works/OL1W)",
      "",
      "[1]: https://example.com/time-machine",
    ].join("\n");
    expect(cleanDescription(raw)).toBe("The Time Traveller builds a machine.\n\nHe meets the Eloi and the Morlocks.");
  });

  it("strips Google Books HTML and entities", () => {
    expect(cleanDescription("<p><b>A classic</b> of science fiction &amp; adventure.</p><p>Second paragraph here.</p>")).toBe(
      "A classic of science fiction & adventure.\nSecond paragraph here.",
    );
  });

  it("returns null for nothing readable", () => {
    expect(cleanDescription(null)).toBeNull();
    expect(cleanDescription("")).toBeNull();
    expect(cleanDescription("N/A")).toBeNull();
    expect(cleanDescription({ value: 3 })).toBeNull();
  });

  it("cuts very long text at a sentence", () => {
    const long = Array.from({ length: 400 }, (_, i) => `Sentence number ${i} of the blurb.`).join(" ");
    const out = cleanDescription(long)!;
    expect(out.length).toBeLessThanOrEqual(4000);
    expect(out.endsWith(".")).toBe(true);
  });
});

describe("compactCount", () => {
  it("shortens big numbers", () => {
    expect(compactCount(950)).toBe("950");
    expect(compactCount(1000)).toBe("1k");
    expect(compactCount(12_431)).toBe("12.4k");
    expect(compactCount(250_300)).toBe("250k");
    expect(compactCount(1_250_000)).toBe("1.3M");
  });
});

describe("headlineRating", () => {
  it("prefers the outside source with the most ratings", () => {
    expect(
      headlineRating({
        bookWorms: { average: 4.5, ratingsCount: 6 },
        openLibrary: { average: 3.9, count: 12_431 },
        google: { average: 3.8, count: 2104 },
      }),
    ).toEqual({ average: 3.9, count: 12_431, source: "Open Library" });
  });

  it("falls back to Book Worms readers, then nothing", () => {
    expect(headlineRating({ bookWorms: { average: 4.5, ratingsCount: 6 }, openLibrary: { average: 0, count: 0 }, google: null })).toEqual({
      average: 4.5,
      count: 6,
      source: "Book Worms",
    });
    expect(headlineRating({ bookWorms: { average: null, ratingsCount: 1 }, openLibrary: null, google: null })).toBeNull();
  });
});

const person = (over: Partial<BookPerson>): BookPerson => ({
  user_id: "u",
  username: "u",
  display_name: "U",
  avatar_url: null,
  status: "reading",
  progress_percent: 0,
  format: "physical",
  rating: null,
  is_friend: true,
  updated_at: "2026-12-01T00:00:00Z",
  ...over,
});

describe("people", () => {
  it("sorts readers first, furthest along first, then finished, wants, didn't finish", () => {
    const sorted = sortPeople([
      person({ user_id: "want", status: "want_to_read" }),
      person({ user_id: "done", status: "finished", progress_percent: 100 }),
      person({ user_id: "rated", status: "finished", progress_percent: 100, rating: 9 }),
      person({ user_id: "slow", progress_percent: 10 }),
      person({ user_id: "fast", progress_percent: 62 }),
      person({ user_id: "dnf", status: "did_not_finish" }),
    ]);
    expect(sorted.map((p) => p.user_id)).toEqual(["fast", "slow", "rated", "done", "want", "dnf"]);
  });

  it("describes each person", () => {
    expect(personLine({ status: "reading", progress_percent: 62.9 })).toBe("is 62% through");
    expect(personLine({ status: "reading", progress_percent: 0 })).toBe("just started");
    expect(personLine({ status: "finished", progress_percent: 100 })).toBe("finished it");
    expect(personLine({ status: "want_to_read", progress_percent: 0 })).toBe("wants to read it");
  });

  it("counts friends and clubmates", () => {
    expect(peopleSummary([])).toBeNull();
    expect(peopleSummary([{ is_friend: true }])).toBe("1 friend");
    expect(peopleSummary([{ is_friend: true }, { is_friend: true }, { is_friend: false }])).toBe("2 friends and 1 clubmate");
    expect(peopleSummary([{ is_friend: false }, { is_friend: false }])).toBe("2 clubmates");
  });
});

describe("readingSpan", () => {
  it("counts days inclusive and distinct sittings", () => {
    expect(readingSpan("2026-12-03", "2026-12-13", ["2026-12-03", "2026-12-03", "2026-12-08", "2026-12-13"])).toBe("Read in 11 days · 3 sittings");
    expect(readingSpan("2026-12-13", "2026-12-13", ["2026-12-13"])).toBe("Read in a day");
  });

  it("says nothing without dates or entries", () => {
    expect(readingSpan(null, "2026-12-13", [])).toBeNull();
    expect(readingSpan("2026-12-14", "2026-12-13", [])).toBeNull();
  });
});

describe("pagesDelta", () => {
  it("shows pages gained", () => {
    expect(pagesDelta(50, 28)).toBe("+22 pages");
    expect(pagesDelta(12, null)).toBe("+12 pages");
    expect(pagesDelta(29, 28)).toBe("+1 page");
    expect(pagesDelta(20, 28)).toBeNull();
    expect(pagesDelta(null, 28)).toBeNull();
  });
});

describe("descriptionSourceUrl", () => {
  const book = { title: "The Time Machine", authors: ["H. G. Wells"], isbn13: null, openLibraryId: null, googleBooksId: null };

  it("links to the book's own Google Books page", () => {
    expect(descriptionSourceUrl("google_books", { ...book, googleBooksId: "abc_123", isbn13: "9780141439976" })).toBe(
      "https://books.google.com/books?id=abc_123",
    );
    expect(descriptionSourceUrl("google_books", { ...book, isbn13: "9780141439976" })).toBe(
      "https://books.google.com/books?vid=ISBN9780141439976",
    );
    expect(descriptionSourceUrl("google_books", book)).toBe(
      "https://www.google.com/search?tbm=bks&q=The%20Time%20Machine%20H.%20G.%20Wells",
    );
  });

  it("links to the work or edition on Open Library", () => {
    expect(descriptionSourceUrl("open_library", { ...book, openLibraryId: "OL52267W" })).toBe("https://openlibrary.org/works/OL52267W");
    expect(descriptionSourceUrl("open_library", { ...book, openLibraryId: "OL7353617M" })).toBe("https://openlibrary.org/books/OL7353617M");
    expect(descriptionSourceUrl("open_library", { ...book, isbn13: "9780141439976" })).toBe("https://openlibrary.org/isbn/9780141439976");
    expect(descriptionSourceUrl("open_library", book)).toBe("https://openlibrary.org");
  });
});

describe("peopleFoldLine", () => {
  const p = (display_name: string, status: BookPerson["status"]) => ({ display_name, status });

  it("names up to three people by first name", () => {
    expect(peopleFoldLine([])).toBeNull();
    expect(peopleFoldLine([p("Ana Reyes", "reading")])).toBe("Ana is reading it");
    expect(peopleFoldLine([p("Ana Reyes", "reading"), p("Priya Shah", "reading")])).toBe("Ana and Priya are reading it");
    expect(peopleFoldLine([p("Ana Reyes", "reading"), p("Priya Shah", "reading"), p("Leo Martins", "reading")])).toBe("Ana, Priya and Leo are reading it");
    expect(peopleFoldLine([p("Ana", "reading"), p("Priya", "reading"), p("Leo", "reading"), p("Sam", "reading")])).toBe("Ana, Priya and 2 more are reading it");
  });

  it("says what they share, or just that they have it", () => {
    expect(peopleFoldLine([p("Ana", "finished"), p("Leo", "finished")])).toBe("Ana and Leo have read it");
    expect(peopleFoldLine([p("Ana", "want_to_read")])).toBe("Ana wants to read it");
    expect(peopleFoldLine([p("Ana", "finished"), p("Leo", "want_to_read")])).toBe("Ana and Leo have it");
    expect(peopleFoldLine([p("Ana", "did_not_finish")])).toBe("Ana has it");
  });
});

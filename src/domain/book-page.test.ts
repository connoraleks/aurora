import { describe, expect, it } from "vitest";
import {
  cleanDescription,
  compactCount,
  descriptionSourceUrl,
  editionDescription,
  headlineRating,
  isEnglish,
  pagesDelta,
  peopleFoldLine,
  peopleSummary,
  personLine,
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

describe("isEnglish", () => {
  it("knows English, short blurbs and ones full of names included", () => {
    for (const text of [
      "Alice Law has only ever had one goal: to become one of the brightest minds in the field of Magick.",
      "Classic L.A. Noir... terse dialogue, sharp characters and better than the movie.",
      "'A fun Christmas read! I absolutely loved the characters oh my heart!' ★★★★★",
      "Perfect for fans of Tahereh Mafi's New York Times bestselling Shatter Me trilogy, this book collects the first two novellas.",
      "Rodion Raskolnikov, an impoverished student in Saint Petersburg, plans the murder of a pawnbroker.",
    ])
      expect(isEnglish(text), text).toBe(true);
  });

  it("knows other languages, the ones that share small words with English included", () => {
    for (const text of [
      "Catabase, nom féminin, du grec ancien katábasis : descente du héros aux Enfers. Alice Law a tout donné pour réussir.",
      "Pada jam-jam jelang subuh, di sebuah kota Midwest yang lesu, ratusan orang mengantre di bursa kerja.",
      "Junto com Roland estão dois companheiros que ele levou consigo para esse universo: Eddie Dean, um ex-dependente.",
      "Después de haber superado con éxito las invocaciones de las tres puertas, Rolando está atormentado por la paradoja.",
      "Als in een stad in het Midwesten honderden mensen in de rij staan, rijdt een man in een gestolen Mercedes op hen in. Is dit het werk van een gek of was het een plan?",
      "In einer Stadt im Mittleren Westen warten Hunderte auf Arbeit, als ein Mann in einem Mercedes in die Menge fährt. Es war kein Unfall.",
      "Il giovane Santiago lascia la sua casa in Andalusia e parte per un viaggio che lo porta a scoprire se stesso.",
      "Han bor alene i en lille by, og for første gang i sit liv er han bange for det, der venter ham.",
      "För första gången i sitt liv är han rädd för det som väntar honom i den lilla staden.",
      "Mistrz i Małgorzata to powieść o miłości i o diable, który odwiedza Moskwę.",
      "В час жаркого весеннего заката на Патриарших прудах появилось двое граждан.",
      "ある朝、グレゴール・ザムザが目を覚ますと、自分が巨大な虫になっていることに気づいた。",
    ])
      expect(isEnglish(text), text).toBe(false);
  });
});

describe("editionDescription", () => {
  const edition = (isbn: string, language: string, description?: unknown) => ({
    isbn_13: [isbn],
    languages: [{ key: `/languages/${language}` }],
    ...(description ? { description } : {}),
  });
  const portuguese = edition("9788551012239", "por", "Alice Law tem apenas um objetivo: se tornar uma das mentes mais brilhantes da área de magia analítica.");
  const short = edition("9780008501877", "eng", "Two graduate students must journey to Hell to save the soul of their professor.");
  const long = edition("9780063021471", "eng", {
    type: "/type/text",
    value: "Two graduate students must set aside their rivalry and journey to Hell to save the soul of their professor, perhaps at the cost of their own.",
  });

  it("takes the English one, never another language's", () => {
    expect(editionDescription({ entries: [portuguese, edition("9780063021501", "eng"), short] }, "9780063021501")).toBe(short.description);
    expect(editionDescription({ entries: [portuguese] }, "9788551012239")).toBeNull();
  });

  it("prefers the reader's own edition, then the fullest", () => {
    expect(editionDescription({ entries: [short, long] }, "9780008501877")).toBe(short.description);
    expect(editionDescription({ entries: [short, long] }, null)).toBe((long.description as { value: string }).value);
  });

  it("goes by the words, not the edition's language: catalogs get that wrong", () => {
    expect(editionDescription({ entries: [{ ...short, languages: [{ key: "/languages/kor" }] }] }, null)).toBe(short.description);
  });

  it("reads nothing out of an odd answer", () => {
    for (const odd of [null, {}, { entries: "no" }, { entries: [null, 3, {}] }]) expect(editionDescription(odd, null)).toBeNull();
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

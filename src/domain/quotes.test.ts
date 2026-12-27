import { describe, expect, it } from "vitest";
import { cleanQuote, lockedQuotesMessage, placeText, quoteCommentBody, quoteProblem, quoteShareText, resolvePlace, splitQuotes } from "./quotes";

describe("cleanQuote", () => {
  it("closes up spaces and keeps paragraphs", () => {
    expect(cleanQuote("  One   two.\n\n  Three\tfour.  ")).toBe("One two.\nThree four.");
  });

  it("drops soft hyphens and zero-width characters", () => {
    expect(cleanQuote("im­measur​able")).toBe("immeasurable");
  });

  it("takes off one pair of quotation marks around the whole passage", () => {
    expect(cleanQuote("“The House is valuable.”")).toBe("The House is valuable.");
    expect(cleanQuote('"Plain marks"')).toBe("Plain marks");
  });

  it("leaves speech inside the passage alone", () => {
    expect(cleanQuote("“Hello,” she said. “Goodbye.”")).toBe("“Hello,” she said. “Goodbye.”");
  });
});

describe("resolvePlace", () => {
  const chapter = { title: "Chapter 12", startPercent: 40, endPercent: 44.2 };

  it("turns a page into a percent when the length is known", () => {
    expect(resolvePlace({ page: 68, totalPages: 272 })).toEqual({ percent: 25, label: "p. 68" });
    expect(resolvePlace({ page: 500, totalPages: 272 })).toEqual({ percent: 100, label: "p. 500" });
  });

  it("names the chapter when one was picked", () => {
    expect(resolvePlace({ page: 68, totalPages: 272, chapter })).toEqual({ percent: 25, label: "Chapter 12" });
    expect(resolvePlace({ percent: 41.5, chapter })).toEqual({ percent: 41.5, label: "Chapter 12" });
  });

  it("places a chapter-only quote at the chapter's end, never early", () => {
    expect(resolvePlace({ chapter })).toEqual({ percent: 45, label: "Chapter 12" });
  });

  it("keeps a page as a label when it can't be turned into a percent", () => {
    expect(resolvePlace({ page: 68 })).toEqual({ percent: null, label: "p. 68" });
    expect(resolvePlace({ page: 68, percent: 30 })).toEqual({ percent: 30, label: "p. 68" });
  });

  it("has no place when nothing was given", () => {
    expect(resolvePlace({})).toEqual({ percent: null, label: null });
  });
});

describe("wording", () => {
  it("says where a quote is", () => {
    expect(placeText(34.6, "Chapter 12")).toBe("Chapter 12 · 34%");
    expect(placeText(34.6, null)).toBe("34%");
    expect(placeText(0, null)).toBe("Start");
    expect(placeText(100, null)).toBe("The end");
    expect(placeText(null, null)).toBeNull();
  });

  it("counts locked quotes", () => {
    expect(lockedQuotesMessage(0)).toBeNull();
    expect(lockedQuotesMessage(1, 40.2)).toBe("1 quote from further on, the next at 41%. Keep reading to unlock it.");
    expect(lockedQuotesMessage(3)).toBe("3 quotes from further on. Keep reading to unlock them.");
  });

  it("writes a quote out with its source", () => {
    expect(quoteShareText("Beware.", "Frankenstein", ["Mary Shelley", "Someone Else"])).toBe("“Beware.”\nMary Shelley, Frankenstein");
    expect(quoteShareText("Beware.", "", [])).toBe("“Beware.”");
    expect(quoteShareText("Beware.", "Frankenstein", ["Mary Shelley"], "https://bookworms.live/books/1")).toBe(
      "“Beware.”\nMary Shelley, Frankenstein\n\nhttps://bookworms.live/books/1",
    );
  });
});

describe("quoteCommentBody", () => {
  it("writes a quote as a discussion post, with the note as its own paragraph", () => {
    expect(quoteCommentBody("Beware.")).toBe("“Beware.”");
    expect(quoteCommentBody("Beware.", "  ")).toBe("“Beware.”");
    expect(quoteCommentBody("Beware.\nI am fearless.", " Chills. ")).toBe("“Beware.\nI am fearless.”\n\nChills.");
  });
});

describe("quoteProblem", () => {
  it("wants a passage, within the cap, with a place unless it's private", () => {
    expect(quoteProblem("", 10, "shelf")).toMatch(/passage/);
    expect(quoteProblem("x".repeat(1001), 10, "shelf")).toMatch(/1,000/);
    expect(quoteProblem("Fine.", null, "shelf")).toMatch(/where in the book/);
    expect(quoteProblem("Fine.", null, "private")).toBeNull();
    expect(quoteProblem("Fine.", 0, "shelf")).toBeNull();
  });
});

describe("splitQuotes", () => {
  it("separates yours from other people's", () => {
    const { mine, others } = splitQuotes([{ mine: true }, { mine: false }, { mine: true }]);
    expect(mine).toHaveLength(2);
    expect(others).toHaveLength(1);
  });
});

import type { Chapter } from "./chapters";
import { quoteCardFileName, quoteCardProblem, type QuoteCardShape } from "./quote-card";
import { cleanQuote, lockedProfileMessage, lockedQuotesMessage, placeText, quoteCommentBody, quoteProblem, quoteShareText, resolvePlace, type QuoteVisibility } from "./quotes";
import { ask, type SharedCases } from "./shared-cases-ask";

// Saved quotes: their words, their place, and what a picture of one can hold (shared-cases.ts says what these are for).

const chapter = { title: "Winter Tide", startPercent: 30, endPercent: 41.2 } as Pick<Chapter, "title" | "startPercent" | "endPercent">;
const prose = (length: number) => "Nobody in the harbor could say who lit the lamps that night. ".repeat(Math.ceil(length / 61)).slice(0, length).trim();

type Place = { percent: number | null; page: number | null; totalPages: number | null; chapter: typeof chapter | null };
const at = (known: Partial<Place>): Place => ({ percent: null, page: null, totalPages: null, chapter: null, ...known });

export const QUOTES_CASES: Record<string, SharedCases> = {
  "quote-clean": ask(
    "src/domain/quotes.ts",
    [
      "Beware; for I am fearless.",
      "  “Beware; for I am fearless.”  ",
      "\"Beware\"",
      "'Beware'",
      "«Beware»",
      "„Beware“",
      "“Who?” he said. “Me.”",
      "“Who?” he said.",
      "One   line\tand\n\n  the next \r\n\r\nand a third",
      "har\u00adbor\u200b light\ufffc",
      "“",
      "“”",
      "a\u00a0b\u2003c",
      "“It's late”",
      "   ",
      "“ Beware ”",
      "“One\nTwo”",
    ],
    cleanQuote,
  ),
  "quote-place": ask(
    "src/domain/quotes.ts",
    [
      at({}),
      at({ page: 214, totalPages: 350 }),
      at({ page: 214, totalPages: 350, percent: 10 }),
      at({ page: 214, totalPages: 350, chapter }),
      at({ page: 400, totalPages: 350 }),
      at({ page: 214 }),
      at({ page: 214, percent: 61 }),
      at({ page: 0, totalPages: 350 }),
      at({ page: 0, percent: 34.567 }),
      at({ percent: 34.567 }),
      at({ percent: 34.565 }),
      at({ percent: 0 }),
      at({ percent: 130 }),
      at({ percent: -2 }),
      at({ percent: 34, chapter }),
      at({ chapter }),
      at({ chapter: { ...chapter, endPercent: 100 } }),
    ],
    resolvePlace,
  ),
  "quote-place-text": ask(
    "src/domain/quotes.ts",
    [
      { percent: null, label: null },
      { percent: null, label: "  " },
      { percent: null, label: "p. 214" },
      { percent: 34, label: "Chapter 12" },
      { percent: 34.99, label: " Chapter 12 " },
      { percent: 0.4, label: null },
      { percent: 0, label: null },
      { percent: 0, label: "Prologue" },
      { percent: 100, label: null },
      { percent: 99.9, label: "" },
    ] as { percent: number | null; label: string | null }[],
    ({ percent, label }) => placeText(percent, label),
  ),
  "quote-locked-page": ask("src/domain/quotes.ts", [0, -1, 1, 2, 14], lockedProfileMessage),
  "quote-locked": ask(
    "src/domain/quotes.ts",
    [
      { count: 0, next: null },
      { count: 1, next: null },
      { count: 1, next: 41.2 },
      { count: 3, next: 50 },
      { count: 3, next: 99.5 },
    ] as { count: number; next: number | null }[],
    ({ count, next }) => lockedQuotesMessage(count, next),
  ),
  "quote-share": ask(
    "src/domain/quotes.ts",
    [
      { body: "Beware; for I am fearless.", title: "Frankenstein", authors: ["Mary Shelley"], link: null },
      { body: "Beware; for I am fearless.", title: "Frankenstein", authors: ["Mary Shelley", "Somebody Else"], link: "https://bookworms.live/books/b1" },
      { body: "Beware.\nTwice.", title: " Frankenstein ", authors: [], link: null },
      { body: "Beware.", title: "", authors: [], link: "https://bookworms.live/books/b1" },
      { body: "Beware.", title: "", authors: [" Mary Shelley "], link: null },
    ] as { body: string; title: string; authors: string[]; link: string | null }[],
    ({ body, title, authors, link }) => quoteShareText(body, title, authors, link ?? undefined),
  ),
  "quote-comment": ask(
    "src/domain/quotes.ts",
    [
      { body: " Beware. ", note: null },
      { body: "Beware.", note: "  " },
      { body: "Beware.\nTwice.", note: " So good. " },
    ] as { body: string; note: string | null }[],
    ({ body, note }) => quoteCommentBody(body, note),
  ),
  "quote-problem": ask(
    "src/domain/quotes.ts",
    [
      { body: "", percent: null, visibility: "shelf" },
      { body: "Beware.", percent: null, visibility: "shelf" },
      { body: "Beware.", percent: null, visibility: "private" },
      { body: "Beware.", percent: 0, visibility: "shelf" },
      { body: "a".repeat(1000), percent: 5, visibility: "shelf" },
      { body: "a".repeat(1001), percent: null, visibility: "private" },
      { body: "a".repeat(12_345), percent: 5, visibility: "shelf" },
    ] as { body: string; percent: number | null; visibility: QuoteVisibility }[],
    ({ body, percent, visibility }) => quoteProblem(body, percent, visibility),
  ),
  "quote-card-problem": ask(
    "src/domain/quote-card.ts",
    [" ", "Beware.", prose(600), prose(700), prose(760), prose(800), prose(1000), "One.\n".repeat(18).trim(), "One.\n".repeat(45).trim(), "word ".repeat(200).trim()].flatMap((body) =>
      (["square", "tall"] as QuoteCardShape[]).map((shape) => ({ body, shape })),
    ),
    ({ body, shape }) => quoteCardProblem(body, shape),
  ),
  "quote-file": ask("src/domain/quote-card.ts", ["Frankenstein", "Les Misérables", "L'Étranger", "?!", "The Strange Case of Dr. Jekyll and Mr. Hyde", "Moby-Dick; or, The Whale"], quoteCardFileName),
};

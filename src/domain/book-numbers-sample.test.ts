import { describe, expect, it } from "vitest";
import {
  bookNumbers,
  bookOrders,
  finishedYears,
  numbersTeaser,
  scopeParam,
  type BookNumbers,
  type NumbersScope,
} from "./book-numbers";
import { SAMPLE_FINISHED, SAMPLE_YEAR } from "./book-numbers-sample";

/**
 * Writes and checks ios/Aurora/Debug/ShowcaseNumbers.swift: what /api/v1/numbers answers for
 * the iPhone app's sample reader, counted here by the real rules. The app only draws an
 * answer, so its sample has to be a true one; its tests decode these, which is how a change
 * to the answer's shape shows up on iPhone.
 *
 * When this fails after you changed the counting or the sample: run `npm run numbers` and
 * commit the file with your change. Never edit it by hand.
 */

/** One part of the answer to a line, and one book, so a change shows what moved. */
function lines(numbers: BookNumbers): string {
  const { library, ...rest } = numbers;
  const parts = Object.entries(rest).map(([key, value]) => `${JSON.stringify(key)}:${JSON.stringify(value)}`);
  const books = Object.entries(library).map(([id, book]) => `${JSON.stringify(id)}:${JSON.stringify(book)}`);
  return `{\n${parts.join(",\n")},\n"library":{\n${books.join(",\n")}\n}}`;
}

/** The whole answer of GET /api/v1/numbers (route.ts), for one scope. */
function answer(scope: NumbersScope): string {
  const numbers = bookNumbers(SAMPLE_FINISHED, scope);
  return `{"numbers":${lines(numbers)},\n"teaser":${JSON.stringify(numbersTeaser(numbers))},\n"datesShown":true,\n"orders":${JSON.stringify(bookOrders(numbers))}}`;
}

describe("the iPhone app's sample of your books in numbers", () => {
  const scopes: NumbersScope[] = [
    ...finishedYears(SAMPLE_FINISHED).map((year) => ({ kind: "year", year }) as const),
    { kind: "all" },
  ];

  it("opens on a year with plenty to show", () => {
    const numbers = bookNumbers(SAMPLE_FINISHED, { kind: "year", year: SAMPLE_YEAR });
    expect(numbers.all.books).toBe(27);
    expect(numbers.years).toEqual([2026, 2025, 2024]);
    expect(numbers.genres.best.length).toBeGreaterThan(2);
    expect(numbers.authors.fresh?.books).toBeGreaterThan(0);
    expect(numbers.genres.none?.books).toBe(1);
    expect(numbers.ratings.unrated.books).toBe(2);
  });

  it("is what the website would send", async () => {
    const swift = [
      "#if DEBUG",
      "// Written by `npm run numbers` (src/domain/book-numbers-sample.test.ts) from the website's own",
      "// counting of src/domain/book-numbers-sample.ts. Never edit it by hand.",
      "",
      "/// What /api/v1/numbers answers for the sample reader, for each year and for all time.",
      "enum ShowcaseNumbers {",
      `    static let year = ${JSON.stringify(String(SAMPLE_YEAR))}`,
      "",
      "    static let answers: [String: String] = [",
      ...scopes.map((scope) => {
        const text = answer(scope);
        // A raw string ends at """#, which no answer may hold.
        expect(text).not.toContain('"""');
        return `        ${JSON.stringify(scopeParam(scope))}: #"""\n${text}\n"""#,`;
      }),
      "    ]",
      "}",
      "#endif",
      "",
    ].join("\n");
    await expect(swift).toMatchFileSnapshot("../../ios/Aurora/Debug/ShowcaseNumbers.swift");
  });
});

import { bookNumbers, bookOrders, groupBooks, numbersGroup, numbersTeaser, scopeLabel, scopeParam, type BookOrder, type NumbersBook, type NumbersChart, type NumbersScope } from "./book-numbers";
import { SAMPLE_FINISHED, SAMPLE_YEAR } from "./book-numbers-sample";
import { courseLine, overallSpeeds, pagesADay, pagesAnHour, quickDetail, speedDetail, speedLabel, speedValue, type BookSpeed } from "./finish-times";
import { ask, type SharedCases } from "./shared-cases-ask";

// Your books in numbers and your reading speed (shared-cases.ts says what these are for).

// Few enough to read, and with every kind of answer in them: a tie, no rating, no genre, two authors, no day.
const shelf: NumbersBook[] = [
  ...SAMPLE_FINISHED,
  { ...SAMPLE_FINISHED[0], id: "00000000-0000-4000-8000-000000009040", title: "Two Hands", authors: ["Mara Ellison", "Theo Vance"], rating: 1, finishedOn: null },
];

/** What /api/v1/numbers sends. */
const answer = (scope: NumbersScope) => {
  const numbers = bookNumbers(shelf, scope);
  return { numbers, teaser: numbersTeaser(numbers), datesShown: true, orders: bookOrders(numbers) };
};

const all: NumbersScope = { kind: "all" };
const year: NumbersScope = { kind: "year", year: SAMPLE_YEAR };

const speed = (known: Partial<BookSpeed>): BookSpeed => ({ book_id: "b1", title: "The Lantern Keeper", cover_url: null, listening: false, pages: 100, seconds: 7200, speed: null, estimated: false, ...known });

export const NUMBERS_CASES: Record<string, SharedCases> = {
  "numbers-answer": ask("src/domain/book-numbers.ts", [all, year], answer),
  "numbers-scope": ask("src/domain/book-numbers.ts", [all, year], (scope) => ({ param: scopeParam(scope), label: scopeLabel(scope) })),
  // The books behind a number, from the first answer above.
  "numbers-books": ask(
    "src/domain/book-numbers.ts",
    [
      ...(["rating", "finished", "title"] as const).map((order) => ({ chart: "all", key: "", order })),
      { chart: "rating", key: "9", order: "finished" },
      { chart: "rating", key: "1", order: "rating" },
      { chart: "rating", key: "2", order: "rating" },
      { chart: "rating", key: "unrated", order: "title" },
      { chart: "genre", key: "fantasy", order: "rating" },
      { chart: "genre", key: "none", order: "rating" },
      { chart: "genre", key: "western", order: "rating" },
      { chart: "author", key: "mara ellison", order: "finished" },
      { chart: "author", key: "new", order: "rating" },
      { chart: "decade", key: "2010", order: "title" },
      { chart: "decade", key: "earlier", order: "title" },
      { chart: "length", key: "600-up", order: "rating" },
      { chart: "format", key: "audiobook", order: "finished" },
    ] satisfies { chart: NumbersChart; key: string; order: BookOrder }[],
    ({ chart, key, order }) => {
      const { numbers } = answer(all);
      const group = numbersGroup(numbers, chart, key);
      return group && { heading: group.heading, books: groupBooks(numbers, group, order).map((b) => b.id) };
    },
  ),
  "speed-book": ask(
    "src/domain/finish-times.ts",
    [
      speed({}),
      speed({ pages: 357, seconds: 29_880 }),
      speed({ pages: 0.4, seconds: 60 }),
      speed({ pages: 2345.5, seconds: 1800 }),
      speed({ pages: 40, seconds: 3540 }),
      speed({ pages: 124, seconds: 7200, listening: true, speed: 2 }),
      speed({ pages: 80, seconds: 5400, listening: true }),
      ...[1, 1.03, 1.05, 1.1, 1.25, 1.275, 1.5, 2.999, 3.5].map((at) => speed({ listening: true, speed: at })),
      speed({ pages: 62, seconds: 3600, listening: true, speed: 1.5, estimated: true }),
      speed({ pages: 62, seconds: 3600, listening: true, estimated: true }),
    ],
    (asked) => ({ pages: pagesAnHour(asked), value: speedValue(asked), detail: speedDetail(asked), label: speedLabel(asked) }),
  ),
  "speed-overall": ask(
    "src/domain/finish-times.ts",
    [
      [],
      [speed({}), speed({ book_id: "b2", title: "Salt Road", pages: 30, seconds: 1800 })],
      [speed({ listening: true, estimated: true, speed: 1.25 }), speed({ listening: true, estimated: true, speed: 2, book_id: "b2" })],
      [speed({ listening: true, estimated: true, speed: 1.25 }), speed({ listening: true, speed: 2, pages: 50, book_id: "b2" }), speed({ listening: true, seconds: 3600, book_id: "b3" }), speed({ listening: true, seconds: 3600, speed: 1, book_id: "b4" })],
      [speed({}), speed({ listening: true })],
    ],
    overallSpeeds,
  ),
  "speed-quick": ask(
    "src/domain/finish-times.ts",
    [{ pages: 357, days: 4 }, { pages: 1, days: 1 }, { pages: 100, days: 200 }, { pages: 12_345, days: 2 }, { pages: 5, days: 2 }],
    (asked) => ({ aDay: pagesADay(asked), detail: quickDetail(asked) }),
  ),
  "speed-course": ask(
    "src/domain/finish-times.ts",
    [
      { started: null, finish: "2026-12-31", today: "2026-12-29" },
      { started: "2026-12-29", finish: null, today: "2026-12-29" },
      { started: "2026-12-29", finish: "2026-12-29", today: "2026-12-29" },
      { started: "2026-12-25", finish: "2027-01-02", today: "2026-12-29" },
      { started: "2026-12-25", finish: "2026-12-27", today: "2026-12-29" },
      { started: "2026-12-30", finish: "2027-01-02", today: "2026-12-29" },
      { started: "2026-10-01", finish: "2027-01-02", today: "2026-12-29" },
      { started: "2026-09-30", finish: "2027-01-02", today: "2026-12-29" },
      { started: "2026-12-25", finish: "2027-12-24", today: "2026-12-29" },
      { started: "2026-12-25", finish: "2027-12-25", today: "2026-12-29" },
    ],
    ({ started, finish, today }) => courseLine(started, finish, today),
  ),
};

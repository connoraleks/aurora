import { clubShowingAlt, CLUB_SHARE, clubShareProblem, parseClubShowing, sharesOn, showingHeading, SHOWING_JOIN, showingLine, SHOWING_OPEN, showingPath, showingRest } from "./club-showing";
import { ask, type SharedCases } from "./shared-cases-ask";

/** What a club shows people who aren't in it. */

const book = (n: number, over: object = {}) => ({ id: `b${n}`, title: `Book ${n}`, authors: ["Ana Reyes"], cover_url: null, page_count: 342, subjects: ["mystery", "crime"], comic_kind: null, ...over });
const books = (n: number) => Array.from({ length: n }, (_, i) => book(i + 1));
const shows = (stage: unknown, all: unknown, over: object = {}) => ({ stage, title: null, total: Array.isArray(all) ? all.length : 0, books: all, can_share: true, ...over });
const STAGES = ["nominating", "voting", "up_next"] as const;

const ANSWERS: unknown[] = [
  null,
  "no",
  [],
  {},
  shows("closed", books(2)),
  shows(3, books(2)),
  ...STAGES.flatMap((stage) => [0, 1, 4, 5].map((n) => shows(stage, books(n)))),
  ...STAGES.flatMap((stage) => [shows(stage, books(2), { title: "February pick", can_share: false }), shows(stage, books(12), { total: 13 }), shows(stage, books(12), { total: 1234 })]),
  // What the catalog knows of each, or doesn't.
  shows("voting", [
    book(1, { page_count: null }),
    book(2, { subjects: null }),
    book(3, { subjects: ["crime"], page_count: 1 }),
    book(4, { subjects: [], comic_kind: "issue", page_count: 1250 }),
    book(5, { subjects: null, page_count: 0, authors: [], cover_url: "https://covers.example/5.jpg" }),
    book(6, { authors: null, subjects: ["fantasy"], comic_kind: "volume" }),
  ]),
  // Books and counts of a shape nobody knows.
  shows("up_next", [book(1), null, "book", { title: "No id" }, { id: "b9" }, { id: "b2", title: "Bare" }], { total: "9", title: 7, can_share: "yes" }),
  shows("nominating", "none", { total: null }),
  shows("voting", books(3), { total: 1 }),
];

export const CLUB_SHOWING_CASES: Record<string, SharedCases> = {
  "club-showing": ask("src/domain/club-showing.ts", ANSWERS, (stored) => {
    const showing = parseClubShowing(stored);
    return showing && {
      round: showing.roundTitle,
      total: showing.total,
      books: showing.books.map((b) => ({ id: b.id, title: b.title, authors: b.authors, cover: b.cover_url, facts: b.facts })),
      heading: showingHeading("Tidewater", showing),
      line: showingLine(showing),
      join: SHOWING_JOIN[showing.stage],
      open: SHOWING_OPEN[showing.stage],
      rest: showingRest(showing),
      path: showingPath("c1", showing),
      vote: sharesOn("vote", showing),
      next: sharesOn("up_next", showing),
    };
  }),
  "club-showing-words": ask("src/domain/club-showing.ts", [...STAGES], (stage) => ({
    button: CLUB_SHARE.button,
    note: CLUB_SHARE.note,
    alt: clubShowingAlt("Tidewater", { stage }),
    prompt: CLUB_SHARE.linkPrompt,
    link: CLUB_SHARE.linkButton,
    problem: clubShareProblem("timeout"),
    refused: clubShareProblem("club_share_not_allowed"),
  })),
};

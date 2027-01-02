import type { ReadWhen } from "./club-past-books";
import { booksRow, CLUB_TAB_WORDS, CLUB_TABS, clubBanner, leaderLine, readingTogetherSince, readingWaits, sinceStat } from "./club-tabs";
import { ask, type SharedCases } from "./shared-cases-ask";

// A club's page in its three tabs, and the covers across its top (shared-cases.ts says what these are for).

const book = (id: string, title = `Book ${id}`, cover: string | null = `https://covers.example/${id}.jpg`) => ({ id, title, authors: ["An Author"], cover_url: cover });
const many = (from: string, n: number) => Array.from({ length: n }, (_, i) => book(`${from}${i}`));
const none = { finished: [], current: null, upNext: [], shared: [] };

const when = (year: number | null, month: number | null = null): ReadWhen => ({ year, month });
const MADE = "2026-12-10";

export const CLUB_TABS_CASES: Record<string, SharedCases> = {
  "club-tab-words": ask("src/domain/club-tabs.ts", [null], () => ({
    tabs: CLUB_TABS.map((tab) => tab.label as string),
    name: CLUB_TAB_WORDS.tabs as string,
    readTogether: CLUB_TAB_WORDS.readTogether as string,
    leaderboard: CLUB_TAB_WORDS.leaderboard as string,
    library: CLUB_TAB_WORDS.library as string,
  })),

  "club-tab-waits": ask(
    "src/domain/club-tabs.ts",
    [
      { chat: 0, yourVote: false, comments: 0, reports: 0 },
      { chat: 2, yourVote: true, comments: 3, reports: 1 },
      { chat: 0, yourVote: true, comments: 0, reports: 0 },
    ],
    readingWaits,
  ),

  "club-banner": ask(
    "src/domain/club-tabs.ts",
    [
      none,
      { ...none, finished: many("f", 4) },
      { ...none, finished: many("f", 5) },
      { ...none, finished: many("f", 9), shared: many("s", 9) },
      { finished: many("f", 2), current: book("now"), upNext: [book("next")], shared: many("s", 3) },
      // No cover, the same book again, and another edition of one.
      { finished: [...many("f", 4), book("bare", "Bare", null)], current: book("f1"), upNext: [book("other", "BOOK f0!")], shared: many("s", 1) },
    ],
    (books) => clubBanner(books).map((b) => b.id),
  ),

  "club-since": ask(
    "src/domain/club-tabs.ts",
    [
      [],
      [when(null)],
      [when(2026, 12)],
      [when(2026)],
      [when(2027, 1)],
      [when(2026, 11)],
      [when(2026, 12), when(2024, 9), when(2024, 3), when(null)],
      [when(2024, 3), when(2024)],
    ],
    (finished) => {
      const since = readingTogetherSince(finished, MADE);
      return since && { ...since, ...sinceStat(since) };
    },
  ),

  "club-books-row": ask("src/domain/club-tabs.ts", [{ upNext: "Emma", finished: 3 }, { upNext: null, finished: 3 }, { upNext: null, finished: 0 }, { upNext: null, finished: 200 }], ({ upNext, finished }) => booksRow(upNext, finished)),

  "club-leader": ask(
    "src/domain/club-tabs.ts",
    [[], [{ user_id: "ana", days_this_week: 0 }], [{ user_id: "ana", days_this_week: 5 }, { user_id: "me", days_this_week: 2 }], [{ user_id: "me", days_this_week: 1 }]],
    (board) => leaderLine(board, (id) => (id === "me" ? "You" : "Ana")),
  ),
};

import { describeDuel, duelScore, duelTitle, leagueDetail, leagueRowText, podium, questFraction, questProgress, questTitle, timeLeft, weekLabel, DUEL_LENGTHS, DUEL_METRICS, LEAGUE_RULES, type DuelMetric, type DuelRow } from "./competition";
import { ask, type SharedCases } from "./shared-cases-ask";

/** The weekly league, duels, and how far a club's quests are. */

const METRICS: DuelMetric[] = ["pages", "days", "finish"];
const NOW = "2027-01-06T12:00:00Z";
const after = (ms: number) => new Date(Date.parse(NOW) + ms).toISOString();
const MINUTE = 60_000;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

const week = (user_id: string, points: number, rank: number) => ({ user_id, points, rank });
const BOARDS = [
  [],
  [week("ana", 340, 1)],
  [week("ana", 0, 1), week("leo", 0, 1)],
  [week("ana", 340, 1), week("leo", 0, 2)],
  [week("ana", 340, 1), week("leo", 340, 1), week("sam", 20, 3), week("joss", 20, 3)],
  [week("ana", 340, 1), week("leo", 200, 2), week("sam", 90, 3), week("joss", 20, 4), week("maren", 1, 5)],
];

const mine = [null, { rank: 1, points: 0 }, { rank: 1, points: 1 }, { rank: 2, points: 1340 }, { rank: 11, points: 90 }];
const ROWS = [true, false].flatMap((joined) =>
  mine.flatMap((row) => [0, 1, 2, 12].flatMap((players) => [[0, 0], [1, 0], [2, 1], [0, 1], [0, 3]].map(([duelInvites, duelsRunning]) => ({ joined, mine: row, players, duelInvites, duelsRunning })))),
);

/** What a duel reads like doesn't hang on these. */
const UNASKED = { created_at: NOW, starts_at: null, finished_at: null };
type AskedDuel = Omit<DuelRow, keyof typeof UNASKED>;

const duel = (metric: DuelMetric, more: Partial<AskedDuel> = {}): AskedDuel => ({
  id: "d", challenger_id: "sam", opponent_id: "ana", metric, book_id: metric === "finish" ? "b" : null, length_days: metric === "finish" ? null : 7, status: "active",
  ends_at: metric === "finish" ? null : after(3 * DAY), challenger_score: 12, opponent_score: 40, winner_id: null, ...more,
});
const SCORES: [number | null, number | null][] = [[12, 40], [40, 12], [5, 5], [12.5, 12.4], [0, 0], [null, 40], [12, null], [null, null], [100, 99.99]];
const DUELS = METRICS.flatMap((metric) => [
  duel(metric, { status: "pending", ends_at: null, challenger_score: null, opponent_score: null }),
  ...SCORES.map(([challenger_score, opponent_score]) => duel(metric, { challenger_score, opponent_score })),
  ...[null, "sam", "ana"].map((winner_id) => duel(metric, { status: "finished", winner_id })),
  duel(metric, { ends_at: after(HOUR) }),
  duel(metric, { ends_at: null }),
]).flatMap((one) => ["sam", "ana"].map((viewer) => ({ duel: one, viewer })));

const TITLES = [
  ...METRICS.flatMap((metric) => [7, 14, null].map((length_days) => ({ metric, length_days, book: null as string | null }))),
  { metric: "finish" as DuelMetric, length_days: null, book: "The Salt Road" },
];

const quest = (kind: "pages" | "halfway", target: number, progress: number, participants: number) => ({ kind, target, progress, participants });
const QUESTS = [
  ...[0, 1, 640, 899, 900, 1240].map((done) => quest("pages", 900, done, 3)), quest("pages", 0, 0, 0), quest("pages", 12_500, 1_234, 1),
  quest("halfway", 50, 0, 0), quest("halfway", 50, 0, 1), quest("halfway", 50, 1, 1), quest("halfway", 50, 3, 4), quest("halfway", 50, 5, 4),
];

export const COMPETITION_CASES: Record<string, SharedCases> = {
  "league-weeks": ask("src/domain/competition.ts", ["2026-12-07", "2026-11-30", "2026-12-28", "2027-01-04", "2028-02-28", "2027-02-22"], weekLabel),
  "league-details": ask("src/domain/competition.ts", [[0, 0, 0], [1, 1, 1], [340, 1, 5], [1_234, 2, 7], [20, 0, 2]].map(([pages, finishes, days]) => ({ pages, finishes, days })), leagueDetail),
  "league-podium": ask("src/domain/competition.ts", BOARDS, (rows) => podium(rows).map((one) => one.user_id)),
  "league-row": ask("src/domain/competition.ts", ROWS, leagueRowText),
  "league-words": ask("src/domain/competition.ts", [null], () => ({ rules: LEAGUE_RULES, lengths: DUEL_LENGTHS, ways: METRICS.map((metric) => ({ key: metric, ...DUEL_METRICS[metric] })) })),
  "duel-titles": ask("src/domain/competition.ts", TITLES, ({ book, ...one }) => duelTitle(one, book)),
  "duel-scores": ask("src/domain/competition.ts", METRICS.flatMap((metric) => [null, 0, 1, 4, 62.9, 99.99, 100, 1234].filter((n) => metric === "finish" || n === null || Number.isInteger(n)).map((score) => ({ metric, score }))), ({ metric, score }) => duelScore(metric, score)),
  "duel-time-left": ask("src/domain/competition.ts", [-DAY, 0, 30 * MINUTE, HOUR, HOUR + 1, 2 * HOUR - 1, 2 * HOUR, DAY - 1, DAY, 2 * DAY - 1, 3 * DAY, 14 * DAY].map((ms) => ({ ends: after(ms), now: NOW })), ({ ends, now }) => timeLeft(ends, Date.parse(now))),
  "duel-sides": ask("src/domain/competition.ts", DUELS.map((one) => ({ ...one, now: NOW })), (one) => describeDuel({ ...one.duel, ...UNASKED }, one.viewer, "Ana", Date.parse(one.now))),
  "club-quests": ask("src/domain/competition.ts", QUESTS, (one) => ({ title: questTitle({ ...one, month: null, book_title: null }), progress: questProgress(one), share: questFraction(one) })),
};

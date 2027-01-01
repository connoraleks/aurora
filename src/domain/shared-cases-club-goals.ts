import { clubGoalAhead, clubGoalFraction, clubGoalMine, clubGoalPace, clubGoalProgress, clubGoalPrompt, clubGoalTitle, clubGoalYearParam, nextClubGoalYear, suggestedClubTarget, CLUB_GOAL_LIMITS, CLUB_GOAL_RULES, type ClubGoalKind } from "./club-goals";
import { nextTrophy } from "./club-room";
import { questTitle, sealLabel } from "./competition";
import { ask, type SharedCases } from "./shared-cases-ask";

/** A club's goal for the year, and the seals of its quests. */

const KINDS: ClubGoalKind[] = ["books", "pages"];
const goal = (kind: ClubGoalKind, target: number, progress: number, year = 2027) => ({ kind, target, progress, year });
const on = (today: string, ...goals: ReturnType<typeof goal>[]) => goals.map((one) => ({ ...one, today }));

const GOALS = [goal("books", 60, 18), goal("books", 1, 0), goal("books", 1, 1), goal("books", 5000, 1234), goal("pages", 100, 1), goal("pages", 5_000_000, 1_234_567), goal("pages", 14_500, 20_000)];

const PACES = [
  ...on("2026-12-31", goal("books", 60, 0), goal("books", 60, 60)),
  ...on("2027-01-01", goal("books", 60, 0), goal("books", 60, 2), goal("pages", 5_000_000, 0), goal("books", 365, 0), goal("books", 366, 0)),
  // Half the year: 182 and 183 of 365 days.
  ...on("2027-07-01", ...[28, 29, 30, 31, 32].map((n) => goal("books", 60, n)), ...[4900, 4936, 4937, 5036, 5037, 5100].map((n) => goal("pages", 10_000, n)), goal("pages", 400, 120), goal("pages", 400, 260), goal("books", 12, 3)),
  ...on("2028-02-29", goal("books", 60, 9, 2028), goal("books", 60, 11, 2028), goal("books", 60, 8, 2028)),
  ...on("2027-12-15", goal("books", 60, 40), goal("books", 60, 59), goal("pages", 9000, 2000)),
  ...on("2027-12-24", goal("books", 60, 50), goal("books", 60, 58)),
  ...on("2027-12-30", goal("books", 60, 50), goal("pages", 9000, 8000)),
  ...on("2027-12-31", goal("books", 60, 50), goal("books", 60, 59), goal("pages", 9000, 8999), goal("books", 60, 60), goal("books", 60, 61), goal("books", 60, 75), goal("pages", 9000, 9001)),
  ...on("2028-01-01", goal("books", 60, 59), goal("books", 60, 10), goal("pages", 9000, 1), goal("books", 60, 60)),
];

const quest = (kind: "pages" | "halfway", month: string | null, target: number, book_title: string | null = null) => ({ kind, month, target, book_title });
const QUESTS = [quest("pages", "2026-12-01", 900), quest("pages", "2027-01-01", 12_500), quest("pages", null, 100), quest("halfway", null, 50, "The Salt Road"), quest("halfway", null, 50)];

export const CLUB_GOAL_CASES: Record<string, SharedCases> = {
  "club-goal-words": ask("src/domain/club-goals.ts", GOALS, (one) => ({ title: clubGoalTitle(one), progress: clubGoalProgress(one), share: clubGoalFraction(one), ahead: clubGoalAhead(one), mine: clubGoalMine(one.kind, one.progress) })),
  "club-goal-pace": ask("src/domain/club-goals.ts", PACES, ({ today, ...one }) => clubGoalPace(one, today)),
  "club-goal-suggested": ask("src/domain/club-goals.ts", KINDS.flatMap((kind) => [0, 1, 2, 7, 100].map((members) => ({ kind, members }))), ({ kind, members }) => suggestedClubTarget(kind, members)),
  "club-goal-limits": ask("src/domain/club-goals.ts", KINDS, (kind) => CLUB_GOAL_LIMITS[kind]),
  "club-goal-none": ask("src/domain/club-goals.ts", [true, false], (edit) => ({ prompt: clubGoalPrompt(2027, edit), ahead: clubGoalAhead({ kind: null, target: null, year: 2028 }), rules: CLUB_GOAL_RULES })),
  "club-goal-years": ask("src/domain/club-goals.ts", ["2027", "2000", "2100", "1999", "2101", "", "27", "2027.0", "+2027", " 2027", "٢٠٢٧", "20270"], clubGoalYearParam),
  "club-goal-next-year": ask("src/domain/club-goals.ts", ["2026-11-30T23:59:59Z", "2026-12-01T00:00:00Z", "2026-12-31T23:59:59Z", "2027-01-01T00:00:00Z"], (now) => nextClubGoalYear(new Date(now))),
  "club-seals": ask("src/domain/competition.ts", QUESTS, (one) => ({ title: questTitle(one), seal: sealLabel(one), next: nextTrophy([one]) })),
};

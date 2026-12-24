/**
 * Competition: the weekly friend league, duels and club quests. Scoring lives in the database
 * (supabase/migrations/20270105000100_competition.sql); this file only says how things read.
 * The iPhone app mirrors it in ios/Aurora/Competition/Competition.swift.
 */

import { percentText } from "./progress";

/** One row of public.friend_league(). */
export interface LeagueRow {
  week_start: string;
  user_id: string;
  pages: number;
  finishes: number;
  days: number;
  points: number;
  rank: number;
  days_rank: number;
}

export type DuelMetric = "pages" | "days" | "finish";
export type DuelStatus = "pending" | "active" | "finished";

/** One row of public.my_duels(). */
export interface DuelRow {
  id: string;
  challenger_id: string;
  opponent_id: string;
  metric: DuelMetric;
  book_id: string | null;
  length_days: number | null;
  status: DuelStatus;
  created_at: string;
  starts_at: string | null;
  ends_at: string | null;
  finished_at: string | null;
  /** Null before it starts, and for the other side of a race on a book they keep private. */
  challenger_score: number | null;
  opponent_score: number | null;
  winner_id: string | null;
}

/** One row of public.club_quests(). */
export interface QuestRow {
  id: string;
  kind: "pages" | "halfway";
  month: string | null;
  club_book_id: string | null;
  book_title: string | null;
  target: number;
  progress: number;
  participants: number;
  starts_at: string;
  ends_at: string;
  completed_at: string | null;
  my_pages: number | null;
  helped: boolean;
}

const n = (value: number) => Math.round(value).toLocaleString("en-US");
const plural = (count: number, one: string, many = `${one}s`) => `${n(count)} ${count === 1 ? one : many}`;

export const LEAGUE_RULES =
  "Pages read in any format, up to 400 from one book in a day, plus 50 for each book you finish. Imported history doesn't count. A new week starts every Monday.";

export const DUEL_METRICS: Record<DuelMetric, { label: string; hint: string }> = {
  pages: { label: "Most pages", hint: "Whoever reads the most pages, in any format." },
  days: { label: "Most days read", hint: "Whoever reads on the most days. Good for steady readers." },
  finish: { label: "First to finish a book", hint: "Pick a book you both want to read. First to finish it wins." },
};

export const DUEL_LENGTHS = [7, 14] as const;

/** "Dec 7 – 13" for the week starting on `weekStart` (a date, no time zone). */
export function weekLabel(weekStart: string): string {
  const start = new Date(`${weekStart}T00:00:00Z`);
  const end = new Date(start.getTime() + 6 * 86_400_000);
  const month = (d: Date) => d.toLocaleDateString("en-US", { month: "short", timeZone: "UTC" });
  const sameMonth = start.getUTCMonth() === end.getUTCMonth();
  return `${month(start)} ${start.getUTCDate()} – ${sameMonth ? "" : `${month(end)} `}${end.getUTCDate()}`;
}

/** "340 pages · 1 finish · 5 days" for one league row. */
export function leagueDetail(row: Pick<LeagueRow, "pages" | "finishes" | "days">): string {
  const parts = [plural(row.pages, "page")];
  if (row.finishes > 0) parts.push(plural(row.finishes, "finish", "finishes"));
  parts.push(plural(row.days, "day"));
  return parts.join(" · ");
}

/** The top three of a finished week, or nothing when nobody read or you were on your own. */
export function podium<T extends Pick<LeagueRow, "rank" | "points">>(rows: readonly T[]): T[] {
  if (rows.length < 2 || !rows.some((r) => r.points > 0)) return [];
  return rows.filter((r) => r.rank <= 3 && r.points > 0).slice(0, 3);
}

export function ordinal(rank: number): string {
  const tens = rank % 100;
  if (tens >= 11 && tens <= 13) return `${rank}th`;
  return `${rank}${["th", "st", "nd", "rd"][rank % 10] ?? "th"}`;
}

/**
 * The slim League row on Friends: your place this week and any duels, in two short lines.
 * `mine` is your league row when you have joined. `answer` says a friend is waiting on you.
 */
export function leagueRowText(input: {
  joined: boolean;
  mine: Pick<LeagueRow, "rank" | "points"> | null;
  players: number;
  duelInvites: number;
  duelsRunning: number;
}): { title: string; detail: string; answer: boolean } {
  const { joined, mine, players, duelInvites, duelsRunning } = input;
  const points = (mine?.points ?? 0).toLocaleString("en-US");
  const duels =
    duelInvites > 0
      ? duelInvites === 1
        ? "A friend challenged you to a duel"
        : `${duelInvites} friends challenged you to a duel`
      : duelsRunning > 0
        ? `${duelsRunning} ${duelsRunning === 1 ? "duel" : "duels"} running`
        : null;
  const answer = duelInvites > 0;
  if (!joined) return { title: "League and duels", detail: duels ?? "Join the weekly league, scored in pages read", answer };
  if (mine && players > 1) {
    return {
      title: `League · ${ordinal(mine.rank)} of ${players} this week`,
      detail: [`${points} ${mine.points === 1 ? "point" : "points"}`, duels ?? "Challenge a friend to a duel"].join(" · "),
      answer,
    };
  }
  return {
    title: `League · ${points} ${mine?.points === 1 ? "point" : "points"} this week`,
    detail: duels ?? "No friends in the league yet",
    answer,
  };
}

/** "Most pages in a week", "Most days read in two weeks", "First to finish Dune". */
export function duelTitle(duel: Pick<DuelRow, "metric" | "length_days">, bookTitle?: string | null): string {
  if (duel.metric === "finish") return `First to finish ${bookTitle ?? "the book"}`;
  const length = duel.length_days === 14 ? "two weeks" : "a week";
  return `${duel.metric === "pages" ? "Most pages" : "Most days read"} in ${length}`;
}

/** "120 pages", "4 days", "62%"; "Private" for a score the other side keeps to themselves. */
export function duelScore(metric: DuelMetric, score: number | null): string {
  if (score === null) return "Private";
  const value = Number(score);
  if (metric === "finish") return value >= 100 ? "Finished" : percentText(value);
  return plural(value, metric === "pages" ? "page" : "day");
}

/** "3 days left", "5 hours left", "Ends soon". */
export function timeLeft(endsAt: string, now: number = Date.now()): string {
  const ms = new Date(endsAt).getTime() - now;
  if (ms <= 3_600_000) return "Ends soon";
  const hours = Math.floor(ms / 3_600_000);
  if (hours < 24) return `${plural(hours, "hour")} left`;
  return `${plural(Math.floor(hours / 24), "day")} left`;
}

export interface DuelView {
  /** The other person. */
  otherId: string;
  iChallenged: boolean;
  mine: number;
  /** Null when they keep the book private: how far they are is theirs to know. */
  theirs: number | null;
  /** What to show under the title: where it stands, or how it ended. */
  line: string;
  outcome: "won" | "lost" | "draw" | null;
}

/** A duel from one person's side. `otherName` is the other person's first name. */
export function describeDuel(duel: DuelRow, viewerId: string, otherName: string, now: number = Date.now()): DuelView {
  const iChallenged = duel.challenger_id === viewerId;
  const mine = Number((iChallenged ? duel.challenger_score : duel.opponent_score) ?? 0);
  const theirScore = iChallenged ? duel.opponent_score : duel.challenger_score;
  const theirs = theirScore === null && duel.metric === "finish" && duel.status !== "pending" ? null : Number(theirScore ?? 0);
  const base = { otherId: iChallenged ? duel.opponent_id : duel.challenger_id, iChallenged, mine, theirs };
  if (duel.status === "pending") {
    return { ...base, outcome: null, line: iChallenged ? `Waiting for ${otherName} to answer` : `${otherName} challenged you` };
  }
  if (duel.status === "finished") {
    const outcome = duel.winner_id === null ? "draw" : duel.winner_id === viewerId ? "won" : "lost";
    const line = outcome === "draw" ? "A draw" : outcome === "won" ? "You won" : `${otherName} won`;
    return { ...base, outcome, line };
  }
  if (theirs === null) return { ...base, outcome: null, line: `${otherName} keeps this book private` };
  const standing = mine === theirs ? "Level" : mine > theirs ? "You're ahead" : `${otherName} is ahead`;
  const left = duel.metric === "finish" || !duel.ends_at ? null : timeLeft(duel.ends_at, now);
  return { ...base, outcome: null, line: left ? `${standing} · ${left}` : standing };
}

const monthName = (month: string, withYear = false) =>
  new Date(`${month}T00:00:00Z`).toLocaleDateString("en-US", { month: "long", year: withYear ? "numeric" : undefined, timeZone: "UTC" });

/** "Read 900 pages together in December", "Everyone past halfway in Dune by the meeting". */
export function questTitle(quest: Pick<QuestRow, "kind" | "month" | "target" | "book_title">): string {
  if (quest.kind === "pages") return `Read ${n(quest.target)} pages together${quest.month ? ` in ${monthName(quest.month)}` : ""}`;
  return `Everyone past halfway in ${quest.book_title ?? "the club read"} by the meeting`;
}

/** "640 of 900 pages", "3 of 4 readers past halfway". */
export function questProgress(quest: Pick<QuestRow, "kind" | "target" | "progress" | "participants">): string {
  if (quest.kind === "pages") return `${n(Math.min(quest.progress, quest.target))} of ${n(quest.target)} pages`;
  if (quest.participants === 0) return "Nobody has started it yet";
  return `${n(quest.progress)} of ${plural(quest.participants, "reader")} past halfway`;
}

export function questFraction(quest: Pick<QuestRow, "kind" | "target" | "progress" | "participants">): number {
  const total = quest.kind === "pages" ? quest.target : quest.participants;
  return total > 0 ? Math.max(0, Math.min(1, quest.progress / total)) : 0;
}

/** What a completed quest is remembered as: "December 2026: 900 pages together". */
export function sealLabel(quest: Pick<QuestRow, "kind" | "month" | "target" | "book_title">): string {
  if (quest.kind === "pages") return `${quest.month ? `${monthName(quest.month, true)}: ` : ""}${n(quest.target)} pages together`;
  return `Halfway together: ${quest.book_title ?? "a club read"}`;
}

/** Glyph in the middle of a club seal (drawn as text, like achievement stamps). */
export function sealGlyph(kind: QuestRow["kind"]): string {
  return kind === "pages" ? "¶" : "◐";
}

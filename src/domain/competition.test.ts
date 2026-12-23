import { describe, expect, it } from "vitest";
import {
  describeDuel,
  duelScore,
  duelTitle,
  leagueDetail,
  leagueRowText,
  ordinal,
  podium,
  questFraction,
  questProgress,
  questTitle,
  sealLabel,
  timeLeft,
  weekLabel,
  type DuelRow,
} from "./competition";

const duel = (over: Partial<DuelRow> = {}): DuelRow => ({
  id: "d1",
  challenger_id: "me",
  opponent_id: "them",
  metric: "pages",
  book_id: null,
  length_days: 7,
  status: "active",
  created_at: "2026-12-01T00:00:00Z",
  starts_at: "2026-12-01T00:00:00Z",
  ends_at: "2026-12-08T00:00:00Z",
  finished_at: null,
  challenger_score: 120,
  opponent_score: 80,
  winner_id: null,
  ...over,
});
const now = new Date("2026-12-05T00:00:00Z").getTime();

describe("league", () => {
  it("labels a week, within and across months", () => {
    expect(weekLabel("2026-12-07")).toBe("Dec 7 – 13");
    expect(weekLabel("2026-12-28")).toBe("Dec 28 – Jan 3");
  });

  it("describes a row", () => {
    expect(leagueDetail({ pages: 340, finishes: 1, days: 5 })).toBe("340 pages · 1 finish · 5 days");
    expect(leagueDetail({ pages: 1, finishes: 0, days: 1 })).toBe("1 page · 1 day");
  });

  it("has a podium only when there was a contest", () => {
    expect(podium([{ rank: 1, points: 40 }])).toEqual([]);
    expect(podium([{ rank: 1, points: 0 }, { rank: 1, points: 0 }])).toEqual([]);
    expect(podium([{ rank: 1, points: 90 }, { rank: 2, points: 40 }, { rank: 3, points: 0 }])).toHaveLength(2);
  });

  it("writes ordinals", () => {
    expect([1, 2, 3, 4, 11, 12, 13, 21, 22].map(ordinal)).toEqual(["1st", "2nd", "3rd", "4th", "11th", "12th", "13th", "21st", "22nd"]);
  });
});

describe("the League row on Friends", () => {
  const base = { joined: true, mine: { rank: 2, points: 1340 }, players: 5, duelInvites: 0, duelsRunning: 0 };

  it("gives your place and points", () => {
    expect(leagueRowText(base)).toEqual({ title: "League · 2nd of 5 this week", detail: "1,340 points · Challenge a friend to a duel", answer: false });
    expect(leagueRowText({ ...base, duelsRunning: 1 }).detail).toBe("1,340 points · 1 duel running");
    expect(leagueRowText({ ...base, mine: { rank: 1, points: 1 }, duelsRunning: 2 }).detail).toBe("1 point · 2 duels running");
  });

  it("asks for an answer when a friend has challenged you", () => {
    expect(leagueRowText({ ...base, duelInvites: 1, duelsRunning: 3 })).toEqual({
      title: "League · 2nd of 5 this week",
      detail: "1,340 points · A friend challenged you to a duel",
      answer: true,
    });
    expect(leagueRowText({ ...base, duelInvites: 2 }).detail).toBe("1,340 points · 2 friends challenged you to a duel");
  });

  it("shows points alone when no friends have joined", () => {
    expect(leagueRowText({ ...base, players: 1 })).toEqual({ title: "League · 1,340 points this week", detail: "No friends in the league yet", answer: false });
    expect(leagueRowText({ ...base, mine: null, players: 0 }).title).toBe("League · 0 points this week");
  });

  it("invites you in before you join", () => {
    expect(leagueRowText({ ...base, joined: false, mine: null })).toEqual({
      title: "League and duels",
      detail: "Join the weekly league, scored in pages read",
      answer: false,
    });
    expect(leagueRowText({ ...base, joined: false, mine: null, duelInvites: 1 }).detail).toBe("A friend challenged you to a duel");
  });
});

describe("duels", () => {
  it("names the duel", () => {
    expect(duelTitle({ metric: "pages", length_days: 7 })).toBe("Most pages in a week");
    expect(duelTitle({ metric: "days", length_days: 14 })).toBe("Most days read in two weeks");
    expect(duelTitle({ metric: "finish", length_days: null }, "Dune")).toBe("First to finish Dune");
  });

  it("writes scores in the duel's own unit", () => {
    expect(duelScore("pages", 1200)).toBe("1,200 pages");
    expect(duelScore("days", 1)).toBe("1 day");
    expect(duelScore("finish", 62.5)).toBe("62%");
    expect(duelScore("finish", 100)).toBe("Finished");
  });

  it("counts down", () => {
    expect(timeLeft("2026-12-08T00:00:00Z", now)).toBe("3 days left");
    expect(timeLeft("2026-12-05T05:30:00Z", now)).toBe("5 hours left");
    expect(timeLeft("2026-12-05T00:20:00Z", now)).toBe("Ends soon");
  });

  it("reads from either side", () => {
    expect(describeDuel(duel(), "me", "Ana", now)).toMatchObject({ mine: 120, theirs: 80, line: "You're ahead · 3 days left", iChallenged: true });
    expect(describeDuel(duel(), "them", "Sam", now)).toMatchObject({ mine: 80, theirs: 120, line: "Sam is ahead · 3 days left", otherId: "me" });
    expect(describeDuel(duel({ status: "pending" }), "them", "Sam", now).line).toBe("Sam challenged you");
    expect(describeDuel(duel({ status: "pending" }), "me", "Ana", now).line).toBe("Waiting for Ana to answer");
  });

  it("keeps the other reader's place to themselves in a race on a book they keep private", () => {
    const race = (over: Partial<DuelRow> = {}) =>
      duel({ metric: "finish", length_days: null, book_id: "b", challenger_score: 40, opponent_score: null, ...over });
    const view = describeDuel(race(), "me", "Ana", now);
    expect(view).toMatchObject({ mine: 40, theirs: null, line: "Ana keeps this book private" });
    expect(duelScore("finish", view.theirs)).toBe("Private");
    expect(describeDuel(race({ status: "finished", winner_id: "me" }), "me", "Ana", now)).toMatchObject({ theirs: null, line: "You won" });
    // Not answered yet: no scores, and nothing to hide.
    expect(describeDuel(race({ status: "pending", challenger_score: null }), "me", "Ana", now)).toMatchObject({ theirs: 0, line: "Waiting for Ana to answer" });
  });

  it("ends gently", () => {
    expect(describeDuel(duel({ status: "finished", winner_id: "me" }), "me", "Ana", now)).toMatchObject({ outcome: "won", line: "You won" });
    expect(describeDuel(duel({ status: "finished", winner_id: "me" }), "them", "Sam", now)).toMatchObject({ outcome: "lost", line: "Sam won" });
    expect(describeDuel(duel({ status: "finished" }), "me", "Ana", now)).toMatchObject({ outcome: "draw", line: "A draw" });
  });
});

describe("club quests", () => {
  const pages = { kind: "pages" as const, month: "2026-12-01", target: 900, progress: 640, participants: 3, book_title: null };
  const half = { kind: "halfway" as const, month: null, target: 50, progress: 3, participants: 4, book_title: "Dune" };

  it("names the quest and its progress", () => {
    expect(questTitle(pages)).toBe("Read 900 pages together in December");
    expect(questProgress(pages)).toBe("640 of 900 pages");
    expect(questFraction(pages)).toBeCloseTo(0.711, 2);
    expect(questTitle(half)).toBe("Everyone past halfway in Dune by the meeting");
    expect(questProgress(half)).toBe("3 of 4 readers past halfway");
    expect(questFraction(half)).toBe(0.75);
    expect(questProgress({ ...half, progress: 0, participants: 0 })).toBe("Nobody has started it yet");
  });

  it("never shows more than the target", () => {
    expect(questProgress({ ...pages, progress: 1200 })).toBe("900 of 900 pages");
    expect(questFraction({ ...pages, progress: 1200 })).toBe(1);
  });

  it("labels a seal", () => {
    expect(sealLabel(pages)).toBe("December 2026: 900 pages together");
    expect(sealLabel(half)).toBe("Halfway together: Dune");
  });
});

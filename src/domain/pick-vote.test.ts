import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import {
  PICK_VOTE_DEFAULT_HOURS,
  PICK_VOTE_INVITE,
  PICK_VOTE_LENGTHS,
  PICK_VOTE_NOTE,
  PICK_VOTE_PICTURE,
  PICK_VOTE_TITLE,
  parsePickVote,
  pickVoteCard,
  pickVoteCode,
  pickVoteLeaders,
  pickVoteProblem,
  pickVoteResult,
  pickVoteTimeLeft,
  showsCounts,
  votesLabel,
} from "./pick-vote";

const book = (n: number, votes: number | null) => ({ id: `00000000-0000-4000-8000-00000000000${n}`, title: `Book ${n}`, authors: ["A. Writer"], cover_url: null, votes });
const sent = (over: object = {}) => ({ code: "k7mq2xwp", name: "Sam", closes_at: "2026-12-27T10:00:00Z", closed: false, mine: false, voted_for: null, total: 0, books: [book(1, null), book(2, null)], ...over });

describe("a vote on what to read next", () => {
  it("reads what the database sends, and nothing half-made", () => {
    const vote = parsePickVote(sent({ books: [book(1, 3), { id: 5 }, book(2, 0)], total: 3 }))!;
    expect(vote.books.map((b) => b.votes)).toEqual([3, 0]);
    expect(vote).toMatchObject({ name: "Sam", total: 3, votedFor: null });
    expect(parsePickVote(null)).toBeNull();
    expect(parsePickVote({ code: "k7mq2xwp" })).toBeNull();
    expect(showsCounts(vote)).toBe(true);
    expect(showsCounts(parsePickVote(sent())!)).toBe(false);
  });

  it("takes a code the way people type it", () => {
    expect(pickVoteCode(" K7MQ2XWP ")).toBe("k7mq2xwp");
    for (const bad of ["", "k7mq2xw", "k7mq2xwp1", "k7mq-xwp", "k7mq2xw0"]) expect(pickVoteCode(bad)).toBeNull();
  });

  it("counts down to the nearest day or hour", () => {
    const now = new Date("2026-12-24T10:00:00Z");
    const left = (iso: string) => pickVoteTimeLeft(iso, now);
    expect(left("2026-12-27T10:00:00Z")).toBe("Closes in 3 days");
    expect(left("2026-12-27T09:59:00Z")).toBe("Closes in 3 days");
    expect(left("2026-12-25T09:59:30Z")).toBe("Closes in 1 day");
    expect(left("2026-12-25T09:00:00Z")).toBe("Closes in 23 hours");
    expect(left("2026-12-24T11:00:00Z")).toBe("Closes in 1 hour");
    expect(left("2026-12-24T10:30:00Z")).toBe("Closes in less than an hour");
    expect(left("2026-12-24T10:00:00Z")).toBe("Voting has closed");
    expect(left("not a date")).toBe("Voting has closed");
  });

  it("says how it stands and how it went", () => {
    const books = (a: number, b: number) => parsePickVote(sent({ books: [book(1, a), book(2, b)] }))!.books;
    expect(pickVoteResult({ closed: false, books: books(0, 0) })).toBe("No votes yet");
    expect(pickVoteResult({ closed: true, books: books(0, 0) })).toBe("Nobody voted this time");
    expect(pickVoteResult({ closed: false, books: books(2, 1) })).toBe("Book 1 is ahead");
    expect(pickVoteResult({ closed: true, books: books(1, 4) })).toBe("The pick: Book 2");
    expect(pickVoteResult({ closed: false, books: books(2, 2) })).toBe("It's a tie so far");
    expect(pickVoteResult({ closed: true, books: books(2, 2) })).toBe("A tie: Book 1 and Book 2");
    expect(pickVoteLeaders(books(0, 0))).toEqual([]);
    expect([0, 1, 1200].map(votesLabel)).toEqual(["No votes", "1 vote", "1,200 votes"]);
  });

  it("draws the choices while it's open, without a count or a name, and the count once it's over", () => {
    const open = pickVoteCard(parsePickVote(sent({ mine: true, books: [book(1, 2), book(2, 0)], total: 2 }))!)!;
    expect(open).toMatchObject({ eyebrow: "Help me pick", title: "What should I read next?", address: "bookworms.live/pick/k7mq2xwp" });
    expect(open.books.map((b) => b.votes)).toEqual([null, null]);
    expect(JSON.stringify(open)).not.toContain("Sam");
    const over = pickVoteCard(parsePickVote(sent({ closed: true, books: [book(1, 2), book(2, 0)], total: 2 }))!)!;
    expect(over.books.map((b) => [b.votes, b.ahead])).toEqual([[2, true], [0, false]]);
    const none = parsePickVote(sent({ closed: true, books: [book(1, 0), book(2, 0)] }))!;
    expect(pickVoteCard(none)).toBeNull();
    expect(pickVoteCard(none, "Sam")!.title).toBe("What should Sam read next?");
    expect(pickVoteCard(parsePickVote(sent({ books: [book(1, null)] }))!)).toBeNull();
  });

  it("explains a refusal in words, and anything else as a failed try", () => {
    expect(pickVoteProblem("pick_vote_closed")).toBe("Voting has closed.");
    expect(pickVoteProblem("fetch failed")).toBe("That didn't work. Check your connection and try again.");
  });
});

describe("the iPhone app's copy", () => {
  const swift = readFileSync(join(__dirname, "../../ios/Aurora/Domain/PickVote.swift"), "utf8");
  it("says the same things", () => {
    for (const line of [PICK_VOTE_TITLE, PICK_VOTE_INVITE, PICK_VOTE_NOTE, PICK_VOTE_PICTURE.note, PICK_VOTE_PICTURE.alt]) expect(swift).toContain(`"${line}"`);
  });

  it("offers the same lengths", () => {
    for (const { hours, label } of PICK_VOTE_LENGTHS) expect(swift).toContain(`Length(hours: ${hours}, label: "${label}")`);
    expect(swift).toContain(`defaultHours = ${PICK_VOTE_DEFAULT_HOURS}`);
  });

  it("words the refusals an asker can meet the same way", () => {
    const refusals = [...swift.matchAll(/"(pick_vote_[a-z_]+)": "([^"]+)"/g)];
    expect(refusals.length).toBeGreaterThanOrEqual(5);
    for (const [, code, words] of refusals) expect(words).toBe(pickVoteProblem(code));
  });
});

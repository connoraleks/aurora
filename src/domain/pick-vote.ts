/**
 * "Help me pick": a reader puts two to four books from their library up for a vote and sends the
 * link; anyone who has it says which one to read next, with or without an account. The database
 * decides who may do what (supabase/migrations/20270317000100_help_me_pick.sql); this module
 * reads what it sends and holds the words. Mirrored on iPhone in ios/Aurora/Domain/PickVote.swift.
 */

import { parseBook, type SpaceBook } from "./profile-space";

export const PICK_VOTE_MIN = 2;
export const PICK_VOTE_MAX = 4;

/** How long a vote stays open. */
export const PICK_VOTE_LENGTHS = [
  { hours: 24, label: "1 day" },
  { hours: 72, label: "3 days" },
  { hours: 168, label: "1 week" },
] as const;
export const PICK_VOTE_DEFAULT_HOURS = 72;

/** Where a reader asks, and sees how it's going. */
export const PICK_VOTE_PATH = "/shelf/discover/ask";
export const PICK_VOTE_TITLE = "Help me pick";
export const PICK_VOTE_INVITE = "Can't decide what to read next? Send friends a link and let them vote. They don't need an account.";
/** What the link shows, said before it's made. */
export const PICK_VOTE_NOTE = "Anyone with the link sees your name, these books and, once they've voted, the count. You see how many votes each book gets, never who voted for what.";
/** On a picture, which never names its reader. */
export const PICK_VOTE_QUESTION = "What should I read next?";

export interface PickVoteBook extends SpaceBook {
  /** Null until you've voted or it's over. */
  votes: number | null;
}

export interface PickVote {
  code: string;
  /** The reader who is asking. */
  name: string;
  closesAt: string;
  closed: boolean;
  /** You are the one asking. */
  mine: boolean;
  /** The book you voted for. */
  votedFor: string | null;
  total: number;
  books: PickVoteBook[];
}

const CODE = /^[a-z2-9]{8}$/;

/** A code as someone might type it off a picture, or null when it can't be one. */
export function pickVoteCode(raw: string): string | null {
  const code = raw.trim().toLowerCase();
  return CODE.test(code) ? code : null;
}

export const pickVotePath = (code: string) => `/pick/${code}`;
export const pickVoteAddress = (code: string) => `bookworms.live${pickVotePath(code)}`;

const count = (v: unknown): number => (typeof v === "number" && Number.isFinite(v) && v > 0 ? Math.floor(v) : 0);

/** What the database sent, read carefully. Null: there's no such vote (or not for you). */
export function parsePickVote(raw: unknown): PickVote | null {
  if (!raw || typeof raw !== "object") return null;
  const v = raw as Record<string, unknown>;
  if (typeof v.code !== "string" || typeof v.name !== "string" || typeof v.closes_at !== "string") return null;
  return {
    code: v.code,
    name: v.name,
    closesAt: v.closes_at,
    closed: v.closed === true,
    mine: v.mine === true,
    votedFor: typeof v.voted_for === "string" ? v.voted_for : null,
    total: count(v.total),
    books: (Array.isArray(v.books) ? v.books : []).flatMap((row) => {
      const book = parseBook(row);
      const votes = (row as { votes?: unknown } | null)?.votes;
      return book ? [{ ...book, votes: votes == null ? null : count(votes) }] : [];
    }),
  };
}

/** Whether you see the count: you asked, you voted, or it's over. */
export const showsCounts = (vote: Pick<PickVote, "books">) => vote.books.some((b) => b.votes != null);

/** The book or books ahead; none while nobody has voted. */
export function pickVoteLeaders<T extends { votes: number | null }>(books: readonly T[]): T[] {
  const most = Math.max(0, ...books.map((b) => b.votes ?? 0));
  return most > 0 ? books.filter((b) => b.votes === most) : [];
}

export const votesLabel = (n: number) => (n === 0 ? "No votes" : n === 1 ? "1 vote" : `${n.toLocaleString("en-US")} votes`);

/** "Closes in 3 days", to the nearest day or hour, so a fresh three-day vote says three; "Voting has closed" after. */
export function pickVoteTimeLeft(closesAt: string, now: Date = new Date()): string {
  const minutes = (new Date(closesAt).getTime() - now.getTime()) / 60_000;
  if (!(minutes > 0)) return "Voting has closed";
  if (minutes < 60) return "Closes in less than an hour";
  const hours = Math.round(minutes / 60);
  if (hours < 24) return hours === 1 ? "Closes in 1 hour" : `Closes in ${hours} hours`;
  const days = Math.round(hours / 24);
  return days === 1 ? "Closes in 1 day" : `Closes in ${days} days`;
}

/** The heading friends see. */
export const pickVoteHeading = (name: string) => `What should ${name} read next?`;

/** How it went, or stands, in a line. */
export function pickVoteResult(vote: Pick<PickVote, "books" | "closed">): string {
  const leaders = pickVoteLeaders(vote.books);
  if (!leaders.length) return vote.closed ? "Nobody voted this time" : "No votes yet";
  if (leaders.length > 1) return vote.closed ? `A tie: ${leaders.map((b) => b.title).join(" and ")}` : "It's a tie so far";
  return vote.closed ? `The pick: ${leaders[0].title}` : `${leaders[0].title} is ahead`;
}

/** What a refusal from the database means, in words. */
const PROBLEMS: Record<string, string> = {
  pick_vote_needs_two_to_four: "Pick two to four books.",
  pick_vote_not_your_book: "One of those books isn't in your library anymore, or is private. Pick another.",
  pick_vote_already_open: "You already have a vote open. End it before you start another.",
  pick_vote_rate_limit: "That's a lot of votes for one day. Try again tomorrow.",
  pick_vote_not_found: "This vote isn't here anymore.",
  pick_vote_is_yours: "This is your own vote. Send the link to a friend.",
  pick_vote_closed: "Voting has closed.",
  pick_vote_no_such_book: "That book isn't up for the vote anymore. Pick another.",
  pick_vote_full: "This vote is full.",
};

export function pickVoteProblem(message: string | null | undefined): string {
  const code = Object.keys(PROBLEMS).find((key) => message?.includes(key));
  return code ? PROBLEMS[code] : "That didn't work. Check your connection and try again.";
}

// ---------------------------------------------------------------------------
// The picture
// ---------------------------------------------------------------------------

export const PICK_VOTE_PICTURE = {
  label: "Share as picture",
  note: "It carries the vote's address, so anyone who sees it can type it in. Your name isn't on it.",
  alt: "The books up for your vote, with its address",
} as const;

export interface PickVoteCardData {
  eyebrow: string;
  title: string;
  books: { title: string; coverUrl: string | null; votes: number | null; ahead: boolean }[];
  /** Printed at the foot, to be typed. */
  address: string;
}

/**
 * The vote as a picture: the books and where to vote while it's open, the count once it's over.
 * `asker` is for the preview a chat shows beside the link; the picture a reader shares doesn't
 * name them. Null when there aren't two books left to choose from, or it ended with no votes and
 * there's nothing to share.
 */
export function pickVoteCard(vote: PickVote, asker: string | null = null): PickVoteCardData | null {
  if (vote.books.length < PICK_VOTE_MIN) return null;
  const leaders = vote.closed ? pickVoteLeaders(vote.books) : [];
  const over = leaders.length > 0;
  if (vote.closed && !over && !asker) return null;
  return {
    eyebrow: over ? "The votes are in" : PICK_VOTE_TITLE,
    title: over ? (asker ? `${asker}'s next read` : "My next read, picked by friends") : asker ? pickVoteHeading(asker) : PICK_VOTE_QUESTION,
    books: vote.books.map((b) => ({ title: b.title, coverUrl: b.cover_url, votes: over ? (b.votes ?? 0) : null, ahead: leaders.some((l) => l.id === b.id) })),
    address: pickVoteAddress(vote.code),
  };
}

import { ordinal } from "./competition";
import { counted, firstName, listed } from "./words";

/**
 * What a club's book vote says at each step, so everyone can tell where it is, who has had a
 * turn and what comes next. The iPhone's is ios/Aurora/Domain/BookVote.swift: same words.
 */

export type VoteStatus = "nominating" | "voting" | "closed";
export const VOTE_STEPS = ["Nominate", "Vote", "Winner"] as const;
export const voteStep = (status: VoteStatus): number => ({ nominating: 0, voting: 1, closed: 2 })[status];

export interface VoteMember {
  id: string;
  name: string;
  isAdmin: boolean;
}
export interface VoteNomination {
  nominated_by: string | null;
  /** The club's, from the wishlists: nobody's turn. */
  from_overlap: boolean;
}

/** Named only when it's one or two: a longer list reads like a scolding. */
const NAMED = 2;

/** Who in the club has nominated something themselves, and who hasn't. */
export function nominators<M extends VoteMember>(members: readonly M[], nominations: readonly VoteNomination[]): { done: M[]; waiting: M[] } {
  const ids = new Set(nominations.filter((n) => !n.from_overlap).map((n) => n.nominated_by));
  return { done: members.filter((m) => ids.has(m.id)), waiting: members.filter((m) => !ids.has(m.id)) };
}

/** "2 of 3 have nominated. Waiting on Priya." */
export function nominatedLine(members: readonly VoteMember[], nominations: readonly VoteNomination[], me: string | undefined): string {
  const { done, waiting } = nominators(members, nominations);
  if (waiting.length === 0) return "Everyone has nominated.";
  if (done.length === 0) return "Nobody has nominated yet.";
  const line = `${done.length} of ${members.length} ${done.length === 1 ? "has" : "have"} nominated.`;
  if (waiting.length > NAMED) return line;
  return `${line} Waiting on ${listed(waiting.map((m) => (m.id === me ? "you" : firstName(m.name))))}.`;
}

/** "Nobody has voted yet.", "1 of 3 has voted.", "Everyone has voted." */
export function votedLine(voted: number, members: number): string {
  if (voted <= 0) return "Nobody has voted yet.";
  if (voted >= members) return "Everyone has voted.";
  return `${voted} of ${members} ${voted === 1 ? "has" : "have"} voted.`;
}

/**
 * Why a vote wasn't saved, by the database's code: it's for a book that's no longer there, or
 * voting has closed or gone back to nominations.
 */
export const BOOKS_CHANGED = "22023";
export function ballotError(code: string | undefined): string {
  if (code === BOOKS_CHANGED) return "The books changed. Check the list, then vote again.";
  if (code === "42501") return "Voting isn't open right now.";
  return "Couldn't save your vote. Try again.";
}

/** What to do while nominations are open, and who moves the vote on. */
export function nominatingHelp(perMember: number, members: readonly VoteMember[], me: string | undefined): string {
  const admins = members.filter((m) => m.isAdmin);
  const who = admins.length > NAMED || admins.length === 0 ? "an admin" : listed(admins.map((m) => firstName(m.name)), "or");
  const next = admins.some((m) => m.id === me) ? "Open voting when everyone's had a turn." : `Voting starts when ${who} opens it.`;
  return `Suggest up to ${counted(perMember, "book")}. ${next}`;
}

/**
 * What to do on the ballot, which goes in two steps: tap the books in the order you want them,
 * then, with every one in it, drag to arrange. `ranked` and `left` are how many books are in the
 * order and out of it; `changing` is a vote that was sent and is open again.
 */
export function votingHelp({ ranked, left, changing }: { ranked: number; left: number; changing: boolean }): string {
  if (changing) return "Change what you like. Your old vote counts until you save.";
  if (ranked === 0) return "Tap the books in the order you want them, your favorite first.";
  if (left > 0) return "Tap the rest in order. A book you leave out gets no points.";
  return ranked > 1 ? "That's all of them. Drag to change the order." : "That's the only book this time.";
}

/** Over the books on the Nominate step, looked back at once nominations are over. */
export function onTheBallot(status: VoteStatus, books: number): string {
  if (status === "voting") return books === 1 ? "This is the book to vote on." : `These are the ${books} books to vote on.`;
  return books === 1 ? "This was the only book." : `The vote was between these ${books} books.`;
}

/** Over your own order on the Vote step, looked back at once there's a winner. */
export const howYouVoted = (first: string | undefined): string => (first ? `${first} was your first pick.` : "You didn't vote in this round.");

/** The empty place a tapped book goes to. */
export const nextPlace = (ranked: number): string => (ranked === 0 ? "Your favorite" : "Your next one");

/** Over the books that aren't in the order. */
export const trayTitle = (ranked: number): string => (ranked === 0 ? "On the ballot" : "Left out for now");

/** Under the button of a first vote, after how many have voted. */
export const CAN_CHANGE = "You can change your vote until voting closes.";

/** After voting: "The Salt Road is your first pick." */
export const VOTE_IN = "Your vote is in";
export const firstPick = (title: string): string => `${title} is your first pick.`;

/** After voting: what everyone is waiting for. */
export function winnerWait({ everyone, isAdmin }: { everyone: boolean; isAdmin: boolean }): string {
  if (!everyone) return "The winner shows here once voting closes.";
  return isAdmin ? "Close voting to see the winner." : "The winner shows here once an admin closes voting.";
}

/** The order with one book moved to another place (0 is first), the rest closing up around it. */
export function movedTo(order: readonly string[], id: string, place: number): string[] {
  const rest = order.filter((x) => x !== id);
  rest.splice(Math.max(0, Math.min(rest.length, place)), 0, id);
  return rest;
}

/** Before voting opens: what's in it, who hasn't had a turn, and that it can be undone. */
export function openVotingQuestion(members: readonly VoteMember[], nominations: readonly VoteNomination[], me: string | undefined): { question: string; detail: string } {
  const { waiting } = nominators(members, nominations);
  const count = nominations.length;
  const missing =
    waiting.length === 0
      ? ""
      : waiting.length > NAMED
        ? `${waiting.length} people haven't nominated yet. `
        : waiting.length === 1
          ? waiting[0].id === me
            ? "You haven't nominated yet. "
            : `${firstName(waiting[0].name)} hasn't nominated yet. `
          : `${sentenceStart(listed(waiting.map((m) => (m.id === me ? "you" : firstName(m.name)))))} haven't nominated yet. `;
  return {
    question: count === 1 ? "Open voting on this one book?" : `Open voting on these ${count} books?`,
    detail: `${missing}Nobody can add books while voting is open, but you can go back to nominations.`,
  };
}

const sentenceStart = (s: string) => s.charAt(0).toUpperCase() + s.slice(1);

/** Before going back: the books stay, the votes don't. */
export const BACK_QUESTION = "Go back to nominations?";
export function backDetail(voted: number): string {
  const votes = voted <= 0 ? "" : voted === 1 ? " The 1 vote so far is cleared, since the books can change." : ` The ${voted} votes so far are cleared, since the books can change.`;
  return `The books stay, and everyone can add more.${votes}`;
}

/** "3 people voted. It's in the club's Up next." `place` is where the winner is in the club's books. */
export function winnerLine({ ballots, nominations, place }: { ballots: number; nominations: number; place: string | undefined }): string {
  const how = ballots > 0 ? `${ballots} ${ballots === 1 ? "person" : "people"} voted.` : nominations === 1 ? "Chosen without a vote." : "Closed before anyone voted.";
  const where = place === "current" ? " The club is reading it now." : place === "upcoming" ? " It's in the club's Up next." : "";
  return how + where;
}

/** For a week, and as long as it waits in Up next, the winner leads the page; after that it's below, as the last round. */
export function winnerIsNews(closedAt: string | null, place: string | undefined, now: number = Date.now()): boolean {
  return closedAt !== null && (place === "upcoming" || now - Date.parse(closedAt) < 7 * 86_400_000);
}

/** Over the winner, on the Winner step. */
export function winnerTitle(title: string, { ballots, place }: { ballots: number; place: string | undefined }): string {
  return place === "current" ? `You're all reading ${title}` : ballots > 0 ? `${title} won` : `${title} is next`;
}

/** "13 points, 3 first places" */
export const pointsLine = (points: number, firsts: number): string => counted(points, "point") + (firsts > 0 ? `, ${counted(firsts, "first place")}` : "");

/** What a tie is decided by (`round_results()` in the database puts the books in this order). */
export interface TiedBook {
  title: string;
  points: number;
  /** The worst place a ballot gave it. */
  lowest: number;
  firsts: number;
}

/**
 * Why the winner is over a book with as many points; nothing when there is none. It names what
 * decided it, so a vote from before the lowest ranking counted still says what it went by.
 */
export function tieLine(results: readonly TiedBook[]): string | null {
  const [won, next] = results;
  if (!won || !next || won.points === 0 || won.points !== next.points) return null;
  const why =
    won.lowest < next.lowest
      ? `because nobody ranked it lower than ${ordinal(won.lowest)}`
      : won.firsts > next.firsts
        ? "with more 1st places"
        : "because it was nominated first";
  return `${won.title} and ${next.title} tied on points. ${won.title} won ${why}.`;
}

/**
 * The ballot as it shows: the order this device kept, or else the one sent (none before a first
 * vote), without books that have left the round. A kept order whose books are all gone is no
 * order at all. Books in neither are the ones left out.
 */
export function ballotOrder(kept: readonly string[] | null, sent: readonly string[], books: readonly string[]): string[] {
  const here = (ids: readonly string[]) => ids.filter((id) => books.includes(id));
  if (kept && (kept.length === 0 || here(kept).length > 0)) return here(kept);
  return here(sent);
}

/** Under a ballot whose order was changed and not sent: it isn't lost, and it doesn't count yet. */
export function unsentLine(voted: boolean): string {
  return `Not ${voted ? "saved" : "sent"} yet. This device keeps your order.`;
}

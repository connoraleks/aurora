import { BACK_QUESTION, backDetail, ballotError, ballotOrder, CAN_CHANGE, firstPick, howYouVoted, movedTo, nextPlace, nominatedLine, nominatingHelp, nominators, onTheBallot, openVotingQuestion, pointsLine, tieLine, trayTitle, unsentLine, VOTE_IN, VOTE_STEPS, votedLine, voteStep, votingHelp, winnerIsNews, winnerLine, winnerTitle, winnerWait, type TiedBook, type VoteStatus } from "./book-vote";
import { roundAction } from "./club-cards";
import { finishedCount, startedLine, startsWhen, waitsUntilStarted, winnerRow } from "./club-books";
import { voteStatus } from "./club-hub";
import { ask, type SharedCases } from "./shared-cases-ask";

/** What a club's vote on its next book says at each step, and around it. */

const ana = { id: "ana", name: "Ana Reyes", isAdmin: true };
const leo = { id: "leo", name: "Leo Park", isAdmin: false };
const mei = { id: "mei", name: "Mei", isAdmin: false };
const sam = { id: "sam", name: "Sam Rivers", isAdmin: false };
const admin = (m: typeof ana) => ({ ...m, isAdmin: true });
const by = (id: string | null, from_overlap = false) => ({ nominated_by: id, from_overlap });

const TURNS = [
  { members: [ana], puts: [] },
  { members: [ana, leo, mei], puts: [by("ana"), by("ana"), by("leo", true), by("gone"), by(null)] },
  { members: [ana, leo, mei], puts: [by("ana"), by("leo")] },
  { members: [ana, leo, mei], puts: [by("ana"), by("leo"), by("mei")] },
  { members: [ana, leo, mei, sam], puts: [by("leo")] },
  { members: [ana, leo, sam], puts: [by("leo")] },
  { members: [ana, sam], puts: [by("ana")] },
].flatMap((turn) => ["sam", "ana", null].map((me) => ({ ...turn, me })));

const CLUBS = [[], [ana, leo], [admin(sam), leo], [ana, admin(leo), sam], [ana, admin(leo), admin(mei)], [ana, admin(leo), admin(mei), admin(sam)]];

const book = (title: string, points: number, lowest: number, firsts: number): TiedBook => ({ title, points, lowest, firsts });
const STATUSES: VoteStatus[] = ["nominating", "voting", "closed"];
const NOW = "2027-01-10T12:00:00Z";

export const VOTE_CASES: Record<string, SharedCases> = {
  "vote-steps": ask("src/domain/book-vote.ts", STATUSES, (status) => ({ step: voteStep(status), name: VOTE_STEPS[voteStep(status)] })),

  "vote-turns": ask("src/domain/book-vote.ts", TURNS, ({ members, puts, me }) => {
    const { done, waiting } = nominators(members, puts);
    const { question, detail } = openVotingQuestion(members, puts, me ?? undefined);
    return { done: done.map((m) => m.id), waiting: waiting.map((m) => m.id), line: nominatedLine(members, puts, me ?? undefined), question, detail };
  }),

  "vote-nominating": ask(
    "src/domain/book-vote.ts",
    CLUBS.flatMap((members) => [1, 2].map((each) => ({ members, each, me: "sam" }))),
    ({ members, each, me }) => nominatingHelp(each, members, me),
  ),

  "vote-voted": ask(
    "src/domain/book-vote.ts",
    [0, 1, 2, 3, 4].map((voted) => ({ voted, members: 3 })),
    ({ voted, members }) => ({ line: votedLine(voted, members), back: backDetail(voted) }),
  ),

  "vote-ballot": ask(
    "src/domain/book-vote.ts",
    [0, 1, 2].flatMap((ranked) => [0, 1].flatMap((left) => [false, true].map((changing) => ({ ranked, left, changing })))),
    (now) => ({ help: votingHelp(now), next: nextPlace(now.ranked), tray: trayTitle(now.ranked), unsent: unsentLine(now.changing) }),
  ),

  "vote-looking-back": ask(
    "src/domain/book-vote.ts",
    STATUSES.slice(1).flatMap((status) => [1, 4].map((books) => ({ status, books }))),
    ({ status, books }) => onTheBallot(status, books),
  ),

  "vote-words": ask(
    "src/domain/book-vote.ts",
    ["Emma", null],
    (first) => ({ voted: howYouVoted(first ?? undefined), pick: firstPick(first ?? "Kindred"), change: CAN_CHANGE, sent: VOTE_IN, back: BACK_QUESTION }),
  ),

  "vote-wait": ask(
    "src/domain/book-vote.ts",
    [false, true].flatMap((everyone) => [false, true].map((isAdmin) => ({ everyone, isAdmin }))),
    winnerWait,
  ),

  "vote-refused": ask("src/domain/book-vote.ts", ["22023", "42501", "XX000", null], (code) => ballotError(code ?? undefined)),

  "vote-moved": ask(
    "src/domain/book-vote.ts",
    [-1, 0, 1, 2, 3, 9].flatMap((place) => ["a", "c", "new"].map((id) => ({ order: ["a", "b", "c"], id, place }))),
    ({ order, id, place }) => movedTo(order, id, place),
  ),

  "vote-order": ask(
    "src/domain/book-vote.ts",
    [
      { kept: null, sent: [], books: ["a", "b"] },
      { kept: null, sent: ["b", "gone", "a"], books: ["a", "b", "c"] },
      { kept: [], sent: ["b", "a"], books: ["a", "b"] },
      { kept: ["c", "gone"], sent: ["b", "a"], books: ["a", "b", "c"] },
      { kept: ["gone", "gone too"], sent: ["b", "a"], books: ["a", "b"] },
    ] as { kept: string[] | null; sent: string[]; books: string[] }[],
    ({ kept, sent, books }) => ballotOrder(kept, sent, books),
  ),

  "vote-winner": ask(
    "src/domain/book-vote.ts",
    [0, 1, 3].flatMap((ballots) => [1, 4].flatMap((nominations) => ["current", "upcoming", "finished", null].map((place) => ({ ballots, nominations, place })))),
    ({ ballots, nominations, place }) => ({ title: winnerTitle("Emma", { ballots, place: place ?? undefined }), line: winnerLine({ ballots, nominations, place: place ?? undefined }) }),
  ),

  "vote-news": ask(
    "src/domain/book-vote.ts",
    [null, "2027-01-10T11:00:00Z", "2027-01-03T12:00:01Z", "2027-01-03T12:00:00Z", "2026-11-01T00:00:00+00:00"].flatMap((closedAt) => ["upcoming", "current", null].map((place) => ({ closedAt, place, now: NOW }))),
    ({ closedAt, place, now }) => winnerIsNews(closedAt, place ?? undefined, Date.parse(now)),
  ),

  "vote-points": ask(
    "src/domain/book-vote.ts",
    [{ points: 0, firsts: 0 }, { points: 1, firsts: 1 }, { points: 13, firsts: 3 }],
    ({ points, firsts }) => pointsLine(points, firsts),
  ),

  "vote-tie": ask(
    "src/domain/book-vote.ts",
    [
      [],
      [book("Emma", 4, 1, 1)],
      [book("Emma", 4, 1, 1), book("Hild", 3, 2, 1)],
      [book("Emma", 0, 0, 0), book("Hild", 0, 0, 0)],
      ...[1, 2, 3, 4, 11, 12, 13, 21, 22].map((lowest) => [book("Emma", 4, lowest, 1), book("Hild", 4, lowest + 1, 2)]),
      [book("Emma", 4, 2, 2), book("Hild", 4, 2, 1)],
      [book("Emma", 4, 2, 1), book("Hild", 4, 2, 1), book("Persuasion", 4, 2, 1)],
    ],
    tieLine,
  ),

  "club-vote-status": ask(
    "src/domain/club-hub.ts",
    [
      null,
      { status: "voting" as const, ballots: [], nominations: [by("sam")] },
      { status: "voting" as const, ballots: [{ user_id: "sam" }], nominations: [] },
      { status: "nominating" as const, ballots: [], nominations: [] },
      { status: "nominating" as const, ballots: [], nominations: [by("sam", true)] },
      { status: "nominating" as const, ballots: [], nominations: [by("sam", true), by("sam")] },
    ],
    voteStatus,
  ),

  "club-round-action": ask("src/domain/club-cards.ts", ["voting", "nominating"] as const, (status) => roundAction({ id: "r", status, nominations: 2 })),

  "club-finished-count": ask(
    "src/domain/club-books.ts",
    [0, 1, 2, 3].flatMap((done) => [1, 3].map((members) => ({ done, members }))),
    ({ done, members }) => finishedCount(done, members),
  ),

  "club-winner-waits": ask(
    "src/domain/club-books.ts",
    ["Emma", null].flatMap((current) => [true, false].flatMap((isAdmin) => [1, 2].map((nominations) => ({ current, isAdmin, nominations })))),
    (now) => ({ ...winnerRow({ title: "Hild", ...now }), starts: startsWhen(now.current, "Nobody has finished it yet"), until: waitsUntilStarted("Hild") }),
  ),

  "club-winner-started": ask(
    "src/domain/club-books.ts",
    [null, "2027-01-10T03:00:00Z", "2027-01-09T23:00:00Z", "2026-12-20T12:00:00Z"].flatMap((startedAt) =>
      [null, "2027-01-31", "2028-02-01"].flatMap((finishBy) => ["UTC", "America/New_York"].map((timeZone) => ({ startedAt, finishBy, today: "2027-01-10", timeZone }))),
    ),
    startedLine,
  ),
};

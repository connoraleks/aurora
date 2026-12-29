import { describe, expect, it } from "vitest";
import {
  backDetail,
  ballotError,
  nominatedLine,
  nominatingHelp,
  nominators,
  openVotingQuestion,
  votedLine,
  pointsLine,
  tieLine,
  winnerIsNews,
  winnerLine,
  winnerTitle,
  ballotOrder,
  unsentLine,
  votingHelp,
  nextPlace,
  trayTitle,
  firstPick,
  winnerWait,
  movedTo,
  onTheBallot,
  howYouVoted,
} from "./book-vote";

const robin = { id: "r", name: "Robin Hale", isAdmin: true };
const sage = { id: "s", name: "Sage Moss", isAdmin: false };
const priya = { id: "p", name: "Priya Nair", isAdmin: false };
const leo = { id: "l", name: "Leo Park", isAdmin: false };
const club = [robin, sage, priya];
const by = (id: string | null, from_overlap = false) => ({ nominated_by: id, from_overlap });

describe("who has nominated", () => {
  it("counts people, not books, and leaves out the club's own and people who left", () => {
    const { done, waiting } = nominators(club, [by("r"), by("r"), by("s", true), by("gone"), by(null)]);
    expect(done.map((m) => m.id)).toEqual(["r"]);
    expect(waiting.map((m) => m.id)).toEqual(["s", "p"]);
  });

  it("names one or two it's waiting on, you included, and no more", () => {
    expect(nominatedLine(club, [by("r"), by("s")], "r")).toBe("2 of 3 have nominated. Waiting on Priya.");
    expect(nominatedLine(club, [by("r")], "p")).toBe("1 of 3 has nominated. Waiting on Sage and you.");
    expect(nominatedLine([...club, leo], [by("r")], "r")).toBe("1 of 4 has nominated.");
    expect(nominatedLine(club, [], "r")).toBe("Nobody has nominated yet.");
    expect(nominatedLine(club, club.map((m) => by(m.id)), "r")).toBe("Everyone has nominated.");
  });
});

it("says who opens voting", () => {
  expect(nominatingHelp(2, club, "s")).toBe("Suggest up to 2 books. Voting starts when Robin opens it.");
  expect(nominatingHelp(1, [robin, { ...sage, isAdmin: true }, priya], "p")).toBe("Suggest up to 1 book. Voting starts when Robin or Sage opens it.");
  expect(nominatingHelp(2, club, "r")).toBe("Suggest up to 2 books. Open voting when everyone's had a turn.");
  expect(nominatingHelp(2, [robin, sage, leo].map((m) => ({ ...m, isAdmin: true })), "p")).toBe("Suggest up to 2 books. Voting starts when an admin opens it.");
});

it("asks before voting opens, saying who hasn't had a turn", () => {
  const back = "Nobody can add books while voting is open, but you can go back to nominations.";
  expect(openVotingQuestion(club, [by("r"), by("s"), by("r")], "r")).toEqual({ question: "Open voting on these 3 books?", detail: `Priya hasn't nominated yet. ${back}` });
  expect(openVotingQuestion(club, [by("p")], "r")).toEqual({ question: "Open voting on this one book?", detail: `Robin and Sage haven't nominated yet. ${back}`.replace("Robin", "You") });
  expect(openVotingQuestion(club, [by("s"), by("p")], "r").detail).toBe(`You haven't nominated yet. ${back}`);
  expect(openVotingQuestion([...club, leo], [by("r")], "r").detail).toBe(`3 people haven't nominated yet. ${back}`);
  expect(openVotingQuestion(club, club.map((m) => by(m.id)), "r").detail).toBe(back);
});

it("counts votes", () => {
  expect([0, 1, 2, 3, 4].map((n) => votedLine(n, 3))).toEqual([
    "Nobody has voted yet.",
    "1 of 3 has voted.",
    "2 of 3 have voted.",
    "Everyone has voted.",
    "Everyone has voted.",
  ]);
  expect(backDetail(0)).toBe("The books stay, and everyone can add more.");
  expect(backDetail(1)).toBe("The books stay, and everyone can add more. The 1 vote so far is cleared, since the books can change.");
  expect(backDetail(2)).toContain("The 2 votes so far are cleared");
});

it("says why a vote wasn't saved", () => {
  expect(ballotError("22023")).toBe("The books changed. Check the list, then vote again.");
  expect(ballotError("42501")).toBe("Voting isn't open right now.");
  expect(ballotError(undefined)).toBe("Couldn't save your vote. Try again.");
});

it("says how the book was picked and where it went", () => {
  expect(winnerLine({ ballots: 3, nominations: 3, place: "upcoming" })).toBe("3 people voted. It's in the club's Up next.");
  expect(winnerLine({ ballots: 1, nominations: 3, place: "current" })).toBe("1 person voted. The club is reading it now.");
  expect(winnerLine({ ballots: 0, nominations: 1, place: undefined })).toBe("Chosen without a vote.");
  expect(winnerLine({ ballots: 0, nominations: 2, place: undefined })).toBe("Closed before anyone voted.");
});

it("leads with the winner for a week", () => {
  const now = Date.parse("2026-12-27T12:00:00Z");
  expect(winnerIsNews("2026-12-21T12:00:00Z", "current", now)).toBe(true);
  expect(winnerIsNews("2026-12-20T11:00:00Z", "current", now)).toBe(false);
  // One nobody has started yet still needs its button.
  expect(winnerIsNews("2026-11-20T11:00:00Z", "upcoming", now)).toBe(true);
  expect(winnerIsNews(null, undefined, now)).toBe(false);
});

it("names the winner by where it is, and counts its points", () => {
  expect(winnerTitle("Dune", { ballots: 3, place: "upcoming" })).toBe("Dune won");
  expect(winnerTitle("Dune", { ballots: 0, place: "upcoming" })).toBe("Dune is next");
  expect(winnerTitle("Dune", { ballots: 3, place: "current" })).toBe("You're all reading Dune");
  expect(pointsLine(13, 3)).toBe("13 points, 3 first places");
  expect(pointsLine(1, 1)).toBe("1 point, 1 first place");
  expect(pointsLine(7, 0)).toBe("7 points");
});

it("says what decided a tie, and nothing without one", () => {
  const book = (title: string, points: number, lowest: number, firsts: number) => ({ title, points, lowest, firsts });
  expect(tieLine([book("Dune", 6, 2, 0), book("Stoner", 6, 3, 1), book("Emma", 5, 2, 1)])).toBe(
    "Dune and Stoner tied on points. Dune won because nobody ranked it lower than 2nd.",
  );
  expect(tieLine([book("Dune", 6, 3, 2), book("Stoner", 6, 3, 1)])).toBe("Dune and Stoner tied on points. Dune won with more 1st places.");
  // A vote from before the lowest ranking counted.
  expect(tieLine([book("Stoner", 6, 3, 1), book("Dune", 6, 2, 0)])).toBe("Stoner and Dune tied on points. Stoner won with more 1st places.");
  expect(tieLine([book("Dune", 3, 2, 1), book("Stoner", 3, 2, 1)])).toBe("Dune and Stoner tied on points. Dune won because it was nominated first.");
  expect(tieLine([book("Dune", 7, 2, 1), book("Stoner", 6, 2, 1), book("Emma", 6, 2, 0)])).toBeNull();
  expect(tieLine([book("Dune", 0, 0, 0), book("Stoner", 0, 0, 0)])).toBeNull();
  expect(tieLine([book("Dune", 1, 1, 1)])).toBeNull();
  expect(tieLine([])).toBeNull();
});

it("shows the order kept on this device over the one sent", () => {
  // A first ballot starts empty.
  expect(ballotOrder(null, [], ["a", "b", "c"])).toEqual([]);
  expect(ballotOrder(null, ["a", "b", "c"], ["a", "b", "c"])).toEqual(["a", "b", "c"]);
  expect(ballotOrder(["c", "a"], ["a", "b", "c"], ["a", "b", "c"])).toEqual(["c", "a"]);
  // A book that left the round leaves both; one that joined it isn't ranked by itself.
  expect(ballotOrder(["c", "a"], ["a"], ["a", "b"])).toEqual(["a"]);
  expect(ballotOrder(["x"], ["b", "a"], ["a", "b"])).toEqual(["b", "a"]);
  // Everything taken off is a choice too.
  expect(ballotOrder([], ["a"], ["a"])).toEqual([]);
});

it("says a changed order isn't a vote yet", () => {
  expect(unsentLine(false)).toBe("Not sent yet. This device keeps your order.");
  expect(unsentLine(true)).toBe("Not saved yet. This device keeps your order.");
});

it("says what to do on the ballot: tap in order, then arrange", () => {
  const help = (ranked: number, left: number, changing = false) => votingHelp({ ranked, left, changing });
  expect(help(0, 4)).toBe("Tap the books in the order you want them, your favorite first.");
  expect(help(2, 2)).toBe("Tap the rest in order. A book you leave out gets no points.");
  expect(help(4, 0)).toBe("That's all of them. Drag to change the order.");
  expect(help(1, 0)).toBe("That's the only book this time.");
  expect(help(4, 0, true)).toBe("Change what you like. Your old vote counts until you save.");
  expect([0, 1].map(nextPlace)).toEqual(["Your favorite", "Your next one"]);
  expect([0, 1].map(trayTitle)).toEqual(["On the ballot", "Left out for now"]);
});

it("says what a sent vote waits for", () => {
  expect(firstPick("The Salt Road")).toBe("The Salt Road is your first pick.");
  expect(winnerWait({ everyone: false, isAdmin: true })).toBe("The winner shows here once voting closes.");
  expect(winnerWait({ everyone: true, isAdmin: true })).toBe("Close voting to see the winner.");
  expect(winnerWait({ everyone: true, isAdmin: false })).toBe("The winner shows here once an admin closes voting.");
});

it("says what a step you look back at was", () => {
  expect([1, 5].map((n) => onTheBallot("voting", n))).toEqual(["This is the book to vote on.", "These are the 5 books to vote on."]);
  expect([1, 5].map((n) => onTheBallot("closed", n))).toEqual(["This was the only book.", "The vote was between these 5 books."]);
  expect(howYouVoted("The Salt Road")).toBe("The Salt Road was your first pick.");
  expect(howYouVoted(undefined)).toBe("You didn't vote in this round.");
});

it("moves a book to another place, and no further than the ends", () => {
  const order = ["a", "b", "c", "d"];
  expect(movedTo(order, "d", 0)).toEqual(["d", "a", "b", "c"]);
  expect(movedTo(order, "a", 2)).toEqual(["b", "c", "a", "d"]);
  expect(movedTo(order, "b", 9)).toEqual(["a", "c", "d", "b"]);
  expect(movedTo(order, "b", -1)).toEqual(["b", "a", "c", "d"]);
  expect(order).toEqual(["a", "b", "c", "d"]);
});

import { describe, expect, it } from "vitest";
import {
  booksStatus,
  chatStatus,
  clubStanding,
  finishByShort,
  finishByStatus,
  meetingsStatus,
  pollsStatus,
  readingSince,
  reportsStatus,
  libraryStatus,
  voteStatus,
  wishlistStatus,
} from "./club-hub";

const names: Record<string, string> = { me: "Sam", ana: "Ana", leo: "Leo" };
const nameOf = (id: string) => names[id] ?? "Member";

describe("clubStanding", () => {
  it("says nobody has logged when there are no rows", () => {
    expect(clubStanding([], "me", nameOf)).toBe("Nobody has logged progress yet");
  });
  it("gives your place and the leader's, rounded down", () => {
    expect(
      clubStanding(
        [
          { user_id: "ana", progress_percent: 71.9 },
          { user_id: "me", progress_percent: 42.6 },
        ],
        "me",
        nameOf,
      ),
    ).toBe("You're at 42% · Ana leads at 71%");
  });
  it("says you lead when you are first", () => {
    expect(
      clubStanding(
        [
          { user_id: "me", progress_percent: 80 },
          { user_id: "leo", progress_percent: 10 },
        ],
        "me",
        nameOf,
      ),
    ).toBe("You're in the lead at 80%");
  });
  it("names only the leader when you haven't logged", () => {
    expect(clubStanding([{ user_id: "ana", progress_percent: 100 }], "me", nameOf)).toBe("Ana has finished");
  });
  it("says you've finished", () => {
    expect(
      clubStanding(
        [
          { user_id: "me", progress_percent: 100 },
          { user_id: "ana", progress_percent: 100 },
        ],
        "me",
        nameOf,
      ),
    ).toBe("You've finished");
  });
});

describe("tile statuses", () => {
  it("vote", () => {
    expect(voteStatus(null)).toEqual({ line: "None open", yourTurn: false });
    const voting = { status: "voting", ballots: [], nominations: [{ from_overlap: false }] };
    expect(voteStatus(voting)).toEqual({ line: "Voting is open", yourTurn: true });
    expect(voteStatus({ ...voting, ballots: [{}] })).toEqual({ line: "Voting is open", yourTurn: false });
    const nominating = { status: "nominating", ballots: [], nominations: [] };
    expect(voteStatus(nominating)).toEqual({ line: "Nominations open", yourTurn: true });
    expect(voteStatus({ ...nominating, nominations: [{ from_overlap: true }] })).toEqual({ line: "Nominations open", yourTurn: true });
    expect(voteStatus({ ...nominating, nominations: [{ from_overlap: false }] })).toEqual({ line: "Nominations open", yourTurn: false });
  });
  it("polls", () => {
    expect(pollsStatus(0)).toBe("None open");
    expect(pollsStatus(2)).toBe("2 open");
  });
  it("reports", () => {
    expect(reportsStatus(1)).toBe("1 report to look at");
    expect(reportsStatus(2)).toBe("2 reports to look at");
  });
  it("wishlists", () => {
    expect(wishlistStatus(3, 4)).toBe("3 in common");
    expect(wishlistStatus(0, 1)).toBe("1 list");
    expect(wishlistStatus(0, 3)).toBe("3 lists");
    expect(wishlistStatus(0, 0)).toBe("Bring yours");
  });
  it("meetings", () => {
    expect(meetingsStatus(null)).toBe("None yet");
    // The day where the meeting is, not in UTC.
    expect(meetingsStatus({ starts_at: "2027-01-05T01:00:00Z", timezone: "America/New_York" })).toBe("Jan 4");
  });
  it("finish by", () => {
    expect(finishByStatus(null, "2026-12-26")).toBe("No date set");
    expect(finishByStatus("2027-01-14", "2026-12-26")).toBe("January 14 · 19 days left");
    expect(finishByStatus("2026-12-27", "2026-12-26")).toBe("December 27 · 1 day left");
    expect(finishByStatus("2026-12-26", "2026-12-26")).toBe("December 26 · today");
    expect(finishByStatus("2026-12-25", "2026-12-26")).toBe("December 25 · 1 day ago");
    expect(finishByStatus("2026-12-20", "2026-12-26")).toBe("December 20 · 6 days ago");
  });
  it("finish by, beside the book's name", () => {
    expect(finishByShort(null, "2026-12-27")).toBeNull();
    expect(finishByShort("2027-01-01", "2026-12-27")).toBe("by Jan 1 · 5 days left");
    expect(finishByShort("2026-12-27", "2026-12-27")).toBe("by Dec 27 · today");
    expect(finishByShort("2026-12-26", "2026-12-27")).toBe("by Dec 26 · 1 day ago");
  });
  it("reading since", () => {
    const since = (startedAt: string | null, today = "2026-12-27") => readingSince(startedAt, today, "America/New_York");
    expect(since(null)).toBeNull();
    expect(since("2026-12-27T15:00:00Z")).toBe("Started today");
    // Still the 26th in New York.
    expect(since("2026-12-27T03:00:00Z")).toBe("Reading since December 26 · 1 day");
    expect(since("2026-12-19T15:08:39.509496+00:00")).toBe("Reading since December 19 · 8 days");
    expect(since("2026-12-14T17:00:00Z")).toBe("Reading since December 14 · 13 days");
    expect(since("2026-12-13T17:00:00Z")).toBe("Reading since December 13 · 2 weeks");
    expect(since("2026-10-28T17:00:00Z")).toBe("Reading since October 28 · 8 weeks");
    expect(since("2026-10-27T17:00:00Z")).toBe("Reading since October 27 · 2 months");
    expect(since("2025-12-28T17:00:00Z")).toBe("Reading since December 28, 2025 · 11 months");
    expect(since("2025-12-27T17:00:00Z")).toBe("Reading since December 27, 2025 · 1 year");
    // A clock that runs ahead.
    expect(since("2026-12-28T17:00:00Z")).toBe("Started today");
  });
  it("books", () => {
    expect(booksStatus("Rivers", 1)).toBe("Up next: Rivers · 1 finished");
    expect(booksStatus(null, 25)).toBe("25 finished");
    expect(booksStatus(null, 200)).toBe("200+ finished");
    expect(booksStatus(null, 0)).toBe("Up next and past books");
  });
  it("Chat says the latest message, or invites the first one", () => {
    expect(chatStatus("Maya: See you Saturday")).toBe("Maya: See you Saturday");
    expect(chatStatus(null)).toBe("Say hello");
  });

  it("Library counts the free books", () => {
    expect(libraryStatus(0)).toBe("Free books");
    expect(libraryStatus(1)).toBe("1 free book");
    expect(libraryStatus(6)).toBe("6 free books");
  });
});

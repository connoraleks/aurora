import { describe, expect, it } from "vitest";
import {
  booksStatus,
  chatStatus,
  clubStanding,
  finishByStatus,
  meetingsStatus,
  noMeetingLine,
  peopleStatus,
  pollsStatus,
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

describe("row statuses", () => {
  it("vote", () => {
    expect(voteStatus(null)).toEqual({ line: "No round open", badge: null });
    expect(voteStatus(null, 3)).toEqual({ line: "No round open: see what the club wants", badge: null });
    expect(voteStatus({ title: "Spring", status: "voting" })).toEqual({ line: "Spring: voting open", badge: "Vote" });
    expect(voteStatus({ title: "Spring", status: "nominating" })).toEqual({
      line: "Spring: nominations open",
      badge: "Nominate",
    });
  });
  it("polls", () => {
    expect(pollsStatus(0)).toBe("Ask the club a question");
    expect(pollsStatus(1)).toBe("1 open poll");
    expect(pollsStatus(2)).toBe("2 open polls");
  });
  it("reports", () => {
    expect(reportsStatus(1)).toBe("1 report to look at");
    expect(reportsStatus(2)).toBe("2 reports to look at");
  });
  it("wishlists", () => {
    expect(wishlistStatus(3, "Dune", 4)).toBe("3 books on 2+ lists, top: Dune");
    expect(wishlistStatus(0, null, 1)).toBe("1 list brought");
    expect(wishlistStatus(0, null, 3)).toBe("3 lists: see what everyone wants to read");
    expect(wishlistStatus(0, null, 0)).toBe("Bring your wishlist to find shared picks");
  });
  it("meetings", () => {
    expect(meetingsStatus(0)).toBe("Nothing scheduled");
    expect(meetingsStatus(2)).toBe("2 coming up");
    expect(meetingsStatus(3)).toBe("3 or more coming up");
  });
  it("finish by", () => {
    expect(finishByStatus(null, "2026-12-26")).toBe("No date set");
    expect(finishByStatus("2027-01-14", "2026-12-26")).toBe("January 14 · 19 days left");
    expect(finishByStatus("2026-12-27", "2026-12-26")).toBe("December 27 · 1 day left");
    expect(finishByStatus("2026-12-26", "2026-12-26")).toBe("December 26 · today");
    expect(finishByStatus("2026-12-25", "2026-12-26")).toBe("December 25 · 1 day ago");
    expect(finishByStatus("2026-12-20", "2026-12-26")).toBe("December 20 · 6 days ago");
  });
  it("no meeting coming up", () => {
    expect(noMeetingLine(true)).toBe("Nothing scheduled. Optional.");
    expect(noMeetingLine(false)).toBe("Nothing scheduled yet.");
  });
  it("books", () => {
    expect(booksStatus("Rivers", 1)).toBe("Up next: Rivers · 1 finished");
    expect(booksStatus(null, 25)).toBe("20+ finished");
    expect(booksStatus(null, 0)).toBe("Up next and past books");
  });
  it("people", () => {
    const ranked = [
      { user_id: "ana", days_this_week: 4 },
      { user_id: "me", days_this_week: 2 },
    ];
    expect(peopleStatus(4, ranked, "me", nameOf)).toBe("4 members · Ana leads this week");
    expect(peopleStatus(4, [{ user_id: "me", days_this_week: 3 }], "me", nameOf)).toBe(
      "4 members · You lead this week",
    );
    expect(
      peopleStatus(
        4,
        [
          { user_id: "ana", days_this_week: 2 },
          { user_id: "me", days_this_week: 2 },
        ],
        "me",
        nameOf,
      ),
    ).toBe("4 members");
    expect(peopleStatus(1, [], "me", nameOf)).toBe("1 member");
  });

  it("Chat says the latest message, or invites the first one", () => {
    expect(chatStatus("Maya: See you Saturday")).toBe("Maya: See you Saturday");
    expect(chatStatus(null)).toBe("Say hello to the club");
  });

  it("Club library counts the free books and names the latest", () => {
    expect(libraryStatus(0, null)).toBe("Free books everyone can open");
    expect(libraryStatus(1, { title: "Dracula", by: "You" })).toBe("1 free book · You added Dracula");
    expect(libraryStatus(6, { title: "Frankenstein", by: "Ana" })).toBe("6 free books · Ana added Frankenstein");
    expect(libraryStatus(2, { title: "Emma", by: null })).toBe("2 free books · Latest: Emma");
    expect(libraryStatus(2, null)).toBe("2 free books");
  });
});

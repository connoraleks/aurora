import { describe, expect, it } from "vitest";
import { clubProgressLabel, myProgressLabel, newCommentsLabel, roundAction, roundLine } from "./club-cards";

describe("club card words", () => {
  it("counts new comments", () => {
    expect(newCommentsLabel(0)).toBe("No new comments");
    expect(newCommentsLabel(1)).toBe("1 new comment");
    expect(newCommentsLabel(3)).toBe("3 new comments");
  });

  it("says where you and the club are", () => {
    expect(myProgressLabel(null)).toBe("You haven't started");
    expect(myProgressLabel(43.7)).toBe("You 43%");
    expect(myProgressLabel(100)).toBe("You finished");
    expect(clubProgressLabel(50.6, 4)).toBe("Club average 51%");
    expect(clubProgressLabel(null, 0)).toBeNull();
  });

  it("describes an open round", () => {
    expect(roundLine({ id: "r", status: "voting", nominations: 3 })).toBe("Voting is open: 3 nominations");
    expect(roundLine({ id: "r", status: "voting", nominations: 1 })).toBe("Voting is open: 1 nomination");
    expect(roundLine({ id: "r", status: "nominating", nominations: 0 })).toBe("Taking nominations for the next book");
    expect(roundLine({ id: "r", status: "nominating", nominations: 2 })).toBe("Taking nominations: 2 so far");
    expect(roundAction({ id: "r", status: "voting", nominations: 3 })).toBe("Vote");
    expect(roundAction({ id: "r", status: "nominating", nominations: 0 })).toBe("Nominate");
  });
});

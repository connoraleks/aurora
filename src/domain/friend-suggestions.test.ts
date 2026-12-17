import { describe, expect, it } from "vitest";
import { friendsInCommon, isSuggestionReason, suggestionAction, suggestionLabel } from "./friend-suggestions";

describe("friend suggestions", () => {
  it("says why someone is suggested", () => {
    expect(suggestionLabel({ reason: "invited_you", club_name: "Night Owls", mutual_friends: 3 })).toBe("Invited you");
    expect(suggestionLabel({ reason: "joined_from_you", club_name: "Night Owls", mutual_friends: 0 })).toBe("Joined from your invite");
    expect(suggestionLabel({ reason: "club", club_name: "Night Owls", mutual_friends: 2 })).toBe("In Night Owls");
    expect(suggestionLabel({ reason: "club", club_name: null, mutual_friends: 0 })).toBe("In one of your clubs");
    expect(suggestionLabel({ reason: "mutual", club_name: null, mutual_friends: 2 })).toBe("2 friends in common");
    expect(suggestionLabel({ reason: "mutual", club_name: null, mutual_friends: 1 })).toBe("1 friend in common");
    expect(suggestionLabel({ reason: "mutual", club_name: null, mutual_friends: 0 })).toBe("Friend of a friend");
  });

  it("counts friends in common only when there are some", () => {
    expect(friendsInCommon(0)).toBeNull();
    expect(friendsInCommon(Number.NaN)).toBeNull();
    expect(friendsInCommon(4)).toBe("4 friends in common");
  });

  it("offers Add back only to the person who invited you", () => {
    expect(suggestionAction("invited_you")).toBe("Add back");
    expect(suggestionAction("joined_from_you")).toBe("Add");
    expect(suggestionAction("club")).toBe("Add");
    expect(suggestionAction("mutual")).toBe("Add");
  });

  it("recognizes the reasons the database sends", () => {
    expect(isSuggestionReason("club")).toBe(true);
    expect(isSuggestionReason("taste")).toBe(false);
    expect(isSuggestionReason(null)).toBe(false);
  });
});

import { describe, expect, it } from "vitest";
import { inviteErrorMessage, inviteStateLabel, inviteSummary } from "./club-invites";

describe("club invites", () => {
  it("summarises an invite", () => {
    expect(inviteSummary({ inviter_name: "Ana", member_count: 4, current_book_title: "Piranesi" })).toBe(
      "Ana invited you · 4 members · reading Piranesi",
    );
    expect(inviteSummary({ inviter_name: null, member_count: 1, current_book_title: null })).toBe("You're invited · 1 member");
  });

  it("labels people who can't be invited", () => {
    expect(inviteStateLabel("can_invite")).toBeNull();
    expect(inviteStateLabel("invited")).toBe("Invited");
    expect(inviteStateLabel("member")).toBe("In the club");
  });

  it("explains refusals without leaking why someone is unavailable", () => {
    expect(inviteErrorMessage("already invited")).toMatch(/waiting/);
    expect(inviteErrorMessage("you can't invite this person")).toBe("You can't invite this person.");
    expect(inviteErrorMessage(undefined)).toMatch(/Try again/);
  });
});

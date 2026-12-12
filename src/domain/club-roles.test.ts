import { describe, expect, it } from "vitest";
import { canChangeRole, canEditClub, canLeave, canRemove } from "./club-roles";

describe("club roles", () => {
  it("lets everyone but the owner leave", () => {
    expect(canLeave("member")).toBe(true);
    expect(canLeave("admin")).toBe(true);
    expect(canLeave("owner")).toBe(false);
  });

  it("lets the owner remove anyone else and admins remove members", () => {
    expect(canRemove("owner", "admin")).toBe(true);
    expect(canRemove("owner", "member")).toBe(true);
    expect(canRemove("admin", "member")).toBe(true);
    expect(canRemove("admin", "admin")).toBe(false);
    expect(canRemove("member", "member")).toBe(false);
    expect(canRemove("admin", "owner")).toBe(false);
  });

  it("leaves roles and the club's details to the right people", () => {
    expect(canChangeRole("owner", "member")).toBe(true);
    expect(canChangeRole("owner", "admin")).toBe(true);
    expect(canChangeRole("admin", "member")).toBe(false);
    expect(canEditClub("admin")).toBe(true);
    expect(canEditClub("member")).toBe(false);
  });
});

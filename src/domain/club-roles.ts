/**
 * Who can do what to whom in a club, matching the database (club_memberships delete policy,
 * set_club_member_role, transfer_club_ownership). The iPhone app mirrors this in
 * ios/Aurora/Clubs/ClubSettingsView.swift (ClubPermissions).
 */
export type Role = "owner" | "admin" | "member";

/** Leave the club yourself. The owner hands it over (or deletes it) first. */
export function canLeave(me: Role): boolean {
  return me !== "owner";
}

/** Remove someone: the owner removes anyone else; admins remove members. */
export function canRemove(me: Role, them: Role): boolean {
  if (them === "owner") return false;
  return me === "owner" || (me === "admin" && them === "member");
}

/** Make someone an admin or a member again. Only the owner, like granting admin invites. */
export function canChangeRole(me: Role, them: Role): boolean {
  return me === "owner" && them !== "owner";
}

/** Rename the club or change its description. */
export function canEditClub(me: Role): boolean {
  return me !== "member";
}

/** Hand the club to someone else, or delete it. */
export function isOwner(me: Role): boolean {
  return me === "owner";
}

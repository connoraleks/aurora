/**
 * Inviting people to a club inside the app (the link invite lives in ./invites).
 * The iPhone app mirrors these in ios/Aurora/Services/SocialAPI.swift.
 */

/** Whether someone in the "Invite people" picker can be invited, and if not, why. */
export type ClubInviteState = "can_invite" | "member" | "invited" | "declined" | "unavailable";

export interface ClubInviteOption {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
  is_friend: boolean;
  state: ClubInviteState;
}

export interface MyClubInvite {
  id: string;
  club_id: string;
  club_name: string;
  club_description: string | null;
  member_count: number;
  current_book_title: string | null;
  current_book_cover: string | null;
  inviter_id: string | null;
  inviter_name: string | null;
  inviter_username: string | null;
  inviter_avatar: string | null;
  created_at: string;
}

export interface PendingClubInvite {
  id: string;
  invitee_id: string;
  username: string;
  display_name: string;
  avatar_url: string | null;
  inviter_name: string | null;
  created_at: string;
}

/** The small label beside someone who can't be invited right now. */
export function inviteStateLabel(state: ClubInviteState): string | null {
  switch (state) {
    case "member":
      return "In the club";
    case "invited":
      return "Invited";
    case "declined":
      return "Declined recently";
    case "unavailable":
      return "Not taking invites";
    default:
      return null;
  }
}

/** "Ana invited you · 4 members · reading Piranesi" under the club's name. */
export function inviteSummary(invite: Pick<MyClubInvite, "inviter_name" | "member_count" | "current_book_title">): string {
  const parts = [
    invite.inviter_name ? `${invite.inviter_name} invited you` : "You're invited",
    `${invite.member_count} member${invite.member_count === 1 ? "" : "s"}`,
  ];
  if (invite.current_book_title) parts.push(`reading ${invite.current_book_title}`);
  return parts.join(" · ");
}

export const INVITE_GONE = "That invite isn't open any more.";

/** Said after declining, next to Undo. */
export const declinedNote = (clubName: string) => `Declined. ${clubName} can invite you again in a week.`;

/** What to tell an admin when the database refuses an invite. */
export function inviteErrorMessage(message: string | undefined): string {
  const m = (message ?? "").toLowerCase();
  if (m.includes("already in this club")) return "They're already in this club.";
  if (m.includes("already invited")) return "They already have an invite waiting.";
  if (m.includes("declined recently")) return "They declined recently. You can invite them again in a few days.";
  if (m.includes("too many invites")) return "That's a lot of invites for one day. Try again tomorrow.";
  if (m.includes("only club admins")) return "Only club admins can invite people.";
  if (m.includes("can't invite")) return "You can't invite this person.";
  return "Couldn't send that invite. Try again.";
}

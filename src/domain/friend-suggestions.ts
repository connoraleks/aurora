// Friend suggestions (the "Suggested" rows under the Friends search): why someone is
// suggested, in words. The database decides who appears (friend_suggestions());
// ios/Aurora/Domain/FriendSuggestions.swift mirrors the labels.

export const SUGGESTION_REASONS = ["invited_you", "joined_from_you", "club", "mutual"] as const;
export type SuggestionReason = (typeof SUGGESTION_REASONS)[number];

export interface SuggestionWhy {
  reason: SuggestionReason;
  club_name: string | null;
  mutual_friends: number;
}

export function isSuggestionReason(value: unknown): value is SuggestionReason {
  return typeof value === "string" && (SUGGESTION_REASONS as readonly string[]).includes(value);
}

/** "2 friends in common", or null when there are none. */
export function friendsInCommon(count: number): string | null {
  if (!Number.isFinite(count) || count < 1) return null;
  const n = Math.floor(count);
  return `${n} ${n === 1 ? "friend" : "friends"} in common`;
}

/** The line under a suggested person's name. */
export function suggestionLabel(why: SuggestionWhy): string {
  switch (why.reason) {
    case "invited_you":
      return "Invited you";
    case "joined_from_you":
      return "Joined from your invite";
    case "club":
      return why.club_name ? `In ${why.club_name}` : "In one of your clubs";
    case "mutual":
      return friendsInCommon(why.mutual_friends) ?? "Friend of a friend";
  }
}

/** "Add back" for the person who brought you in, "Add" for everyone else. */
export function suggestionAction(reason: SuggestionReason): string {
  return reason === "invited_you" ? "Add back" : "Add";
}

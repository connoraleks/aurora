/**
 * "How did you hear about Book Worms?" on Set up your profile (web /welcome, iPhone WelcomeView).
 * One tap, skippable, fixed choices only. The keys match the check constraint on
 * public.signup_answers.heard_from, and ios/Aurora/Auth/HeardFrom.swift lists the same keys
 * and labels in the same order (src/domain/signup-answers.test.ts compares them).
 */
export const HEARD_FROM = [
  { key: "friend", label: "A friend" },
  { key: "club", label: "My book club" },
  { key: "app_store", label: "App Store" },
  { key: "social", label: "Social media" },
  { key: "reddit", label: "Reddit" },
  { key: "search", label: "Web search" },
  { key: "other", label: "Somewhere else" },
] as const;

export type HeardFrom = (typeof HEARD_FROM)[number]["key"];

const KEYS: ReadonlySet<string> = new Set(HEARD_FROM.map((c) => c.key));

/** The answer from a form, or null when skipped or not one of the choices. */
export function parseHeardFrom(value: unknown): HeardFrom | null {
  return typeof value === "string" && KEYS.has(value) ? (value as HeardFrom) : null;
}

/**
 * Home's "Invite a friend or your club" card: shown once the reader has logged any reading,
 * until they put it away, and never once they already have a friend and a club.
 */
export function showsInvitePrompt(state: { hasLogged: boolean; done: boolean; hasFriend: boolean; hasClub: boolean }): boolean {
  return state.hasLogged && !state.done && !(state.hasFriend && state.hasClub);
}

/**
 * The card's club button: invite people to a club you run (the one with the fewest members,
 * which most needs them), start one if you're in none, or nothing if you're only a member.
 */
export function inviteClubTarget(
  clubs: readonly { id: string; role: string; memberCount: number }[],
): { kind: "invite"; clubId: string } | { kind: "start" } | null {
  if (clubs.length === 0) return { kind: "start" };
  const run = clubs.filter((c) => c.role === "owner" || c.role === "admin").sort((a, b) => a.memberCount - b.memberCount);
  return run[0] ? { kind: "invite", clubId: run[0].id } : null;
}

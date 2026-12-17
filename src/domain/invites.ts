const CODE_ALPHABET = /^[ABCDEFGHJKMNPQRSTUVWXYZ23456789]{10}$/;

/** Accept codes typed with spaces, dashes or lower case. */
export function normalizeInviteCode(input: string): string {
  return input.toUpperCase().replace(/[^A-Z0-9]/g, "");
}

export function isWellFormedInviteCode(input: string): boolean {
  return CODE_ALPHABET.test(normalizeInviteCode(input));
}

/** Show as XXXXX-XXXXX for easier reading aloud. */
export function formatInviteCode(code: string): string {
  const c = normalizeInviteCode(code);
  return c.length === 10 ? `${c.slice(0, 5)}-${c.slice(5)}` : c;
}

/**
 * Set by "Join club" on an invite page when you're signed out, so that after you sign in or
 * create an account the invite page joins you straight away instead of asking a second time.
 * Only this site writes it (httpOnly, from a form post), so another site can't join you to a club.
 */
export const JOIN_INTENT_COOKIE = "join_intent";
/** Long enough to read the code email and make an account. */
export const JOIN_INTENT_MAX_AGE_SECONDS = 30 * 60;

/** The invite code in a /join/CODE path (the `next` of a sign-in), or null. */
export function inviteCodeFromPath(path: string | null | undefined): string | null {
  const match = /^\/join\/([^/?#]+)/.exec(path ?? "");
  if (!match) return null;
  const code = normalizeInviteCode(decodeURIComponent(match[1]));
  return code ? code : null;
}

/** The club id in a /clubs/<id> path (where joining lands), or null. */
export function clubIdFromPath(path: string | null | undefined): string | null {
  const match = /^\/clubs\/([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})(?:[/?#]|$)/i.exec(path ?? "");
  return match ? match[1].toLowerCase() : null;
}

export type InviteDevice = "iphone" | "android" | "other";

/**
 * Which "get the app" line an invite page shows. iPads ask for desktop pages and say
 * "Macintosh", so they get the general line, which also links to the App Store.
 */
export function inviteDevice(userAgent: string | null | undefined): InviteDevice {
  const ua = userAgent ?? "";
  if (/Android/i.test(ua)) return "android";
  if (/iPhone|iPod/i.test(ua)) return "iphone";
  return "other";
}

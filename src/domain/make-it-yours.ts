/**
 * "Make it yours", the walkthrough of the ways to customize Book Worms (web /make-it-yours, iPhone
 * MakeItYoursView). The iPhone app has the same steps in the same order, with the app icon and
 * widgets, which a website doesn't have, before "more".
 *
 * It opens by itself once for each account: right after signing up, or for an older account the
 * next time they come to Home (web) or open the app (iPhone). Opening it any way counts, so closing
 * it is enough, and signup_answers.make_it_yours_seen_at remembers it on every device.
 */
export type MakeItYoursStep = "genres" | "books" | "theme" | "picture" | "bookcase" | "more";

/** Whether the walkthrough still has to open by itself. Unknown (it couldn't be read): it waits. */
export type MakeItYoursState = "seen" | "due" | "unknown";

/** Whose walkthrough this browser knows was opened (their account id), so Home needn't ask. */
export const MAKE_IT_YOURS_COOKIE = "make_it_yours_seen";

/** Where Home sends somebody who hasn't had it: the walkthrough, with a word on why it's here. */
export const MAKE_IT_YOURS_START = "/make-it-yours?start=1";

/** Above the first step when it opened by itself. The iPhone app says the same (MakeItYours.intro). */
export const MAKE_IT_YOURS_INTRO = "A few quick ways to make Book Worms yours. Close this any time. It stays in Settings, under Appearance.";

/** What the account's row (signup_answers) says. Nobody has a row until something is saved in it. */
export function makeItYoursState(read: { data: { make_it_yours_seen_at: string | null } | null; error: unknown }): MakeItYoursState {
  if (read.error) return "unknown";
  return read.data?.make_it_yours_seen_at ? "seen" : "due";
}

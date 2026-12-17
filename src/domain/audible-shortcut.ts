/**
 * Logging Audible listening automatically (iPhone): the ready-made "Log Audible" shortcut and
 * the steps around it. The website's /audible page and the app's Settings → Log Audible
 * automatically (AudibleAutoLogView.swift) say the same things; change both together.
 *
 * The shortcut is three Shortcuts actions, already linked: Wait 2 seconds, Take Screenshot,
 * Book Worms' Log Audible Screenshot. Friends who built it by hand got the order wrong or left
 * the Screenshot box unlinked, so the app and this page offer it as one "Add Shortcut" tap.
 */

/**
 * The shortcut's iCloud link (Shortcuts → long-press it → Share → Copy iCloud Link), or null
 * until there is one: then the page and the app show the build-it-yourself steps instead.
 * The app reads it from GET /api/v1/audible-shortcut, so changing it needs no app build.
 */
export const AUDIBLE_SHORTCUT_URL: string | null = null;

/** Only links Shortcuts itself shares are handed out. */
export function isShortcutLink(url: string | null | undefined): url is string {
  if (!url) return false;
  try {
    const u = new URL(url);
    return u.protocol === "https:" && u.hostname === "www.icloud.com" && u.pathname.startsWith("/shortcuts/");
  } catch {
    return false;
  }
}

export function audibleShortcutLink(): string | null {
  return isShortcutLink(AUDIBLE_SHORTCUT_URL) ? AUDIBLE_SHORTCUT_URL : null;
}

export const BUILD_STEPS = [
  "In Shortcuts, tap + to make a new shortcut and name it Log Audible.",
  "Add Wait and set it to 2 seconds.",
  "Add Take Screenshot under it.",
  "Add Book Worms' Log Audible Screenshot last. The word Screenshot in it should turn blue. If it's gray, tap it and pick Screenshot.",
] as const;

export const AUTOMATION_STEPS = [
  "In Shortcuts, open Automation and tap +.",
  "Choose App, tap Choose, pick Audible and tap Done.",
  "Keep Is Opened, pick Run Immediately, and tap Next.",
  "Under My Shortcuts, pick Log Audible. That's it.",
] as const;

export const TAP_STEPS = [
  "Settings → Accessibility → Touch → Back Tap → Double Tap, then pick Log Audible.",
  "Or Settings → Action Button → Shortcut, then pick Log Audible.",
] as const;

export const TROUBLESHOOTING = [
  {
    title: "Nothing happens",
    text: "Check the automation says Run Immediately, not Run After Confirmation, and that the audiobook is marked as reading in Book Worms.",
  },
  {
    title: "“No screenshot reached Book Worms”",
    text: "In your shortcut, Wait comes first, then Take Screenshot, then Log Audible Screenshot. Nothing goes between the last two. Tap the word Screenshot in Log Audible Screenshot and pick Screenshot if it's gray.",
  },
  {
    title: "“The screenshot wasn't Audible's player”",
    text: "Audible was still loading or opened on your library. Make the Wait 3 seconds, or open the player before you leave Audible.",
  },
  {
    title: "“Couldn't place that screenshot”",
    text: "Log the audiobook once by hand with its length (Log progress → Audiobook), then the shortcut can work out the rest.",
  },
] as const;

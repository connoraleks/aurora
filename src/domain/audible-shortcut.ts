/**
 * Logging Audible listening automatically (iPhone): the ready-made "Log Audible" shortcut and
 * the steps around it. The website's /audible page and the app's Settings → Log Audible
 * automatically (AudibleAutoLogView.swift) say the same things; change both together.
 *
 * The shortcut is two Shortcuts actions, already linked: Take Screenshot, then Book Worms' Log
 * Audible Screenshot. Friends who built it by hand got the order wrong or left the Screenshot
 * box unlinked, so the app and this page offer it as one "Add Shortcut" tap. A tap (Back Tap,
 * Action button) is the main way to run it: Take Screenshot flashes the screen, and a fresh
 * Audible launch opens on the library, so the open-Audible automation is only an optional extra.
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
  "Add Take Screenshot.",
  "Add Book Worms' Log Audible Screenshot under it. The word Screenshot in it should turn blue. If it's gray, tap it and pick Screenshot.",
] as const;

export const AUTOMATION_STEPS = [
  "In Log Audible, add Wait (3 seconds) at the top, before Take Screenshot.",
  "In Shortcuts, open Automation and tap +.",
  "Choose App, tap Choose, pick Audible and tap Done.",
  "Keep Is Opened, pick Run Immediately, and tap Next.",
  "Under My Shortcuts, pick Log Audible.",
] as const;

export const TAP_STEPS = [
  "Settings → Accessibility → Touch → Back Tap → Double Tap, then pick Log Audible.",
  "Or Settings → Action Button → Shortcut, then pick Log Audible.",
] as const;

export const TROUBLESHOOTING = [
  {
    title: "Nothing happens",
    text: "Check Back Tap or the Action button is set to Log Audible, and that the audiobook is marked as reading in Book Worms. For the automation, check it says Run Immediately.",
  },
  {
    title: "“No screenshot reached Book Worms”",
    text: "In your shortcut, Take Screenshot comes right before Log Audible Screenshot, with nothing between them. Tap the word Screenshot in Log Audible Screenshot and pick Screenshot if it's gray.",
  },
  {
    title: "“The screenshot wasn't Audible's player”",
    text: "Tap while the player is showing, the screen with the chapter and time left. With the automation, Audible may have opened on your library: tap your book, then double-tap the back of your phone.",
  },
  {
    title: "“Couldn't place that screenshot”",
    text: "Log the audiobook once by hand with its length (Log progress → Audiobook), then the shortcut can work out the rest.",
  },
] as const;

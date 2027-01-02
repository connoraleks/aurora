/**
 * Logging Audible listening from a screenshot (iPhone): take a screenshot of Audible's player and
 * share it to Book Worms, which reads it on the phone and saves your place (the app's share
 * extension). The website's /audible page and the app's Settings → Log Audible from a screenshot
 * (AudibleAutoLogView.swift) give the same steps; a test checks they match word for word.
 *
 * This replaced a Shortcuts setup (2026-12-18): friends got the shortcut wrong, Shortcuts' Take
 * Screenshot flashed the screen, and Audible opens its own Share sheet on any screenshot of its
 * player anyway. The app's "Log Audible Screenshot" Shortcuts action still works for anyone who
 * set it up.
 */

export const SHARE_STEPS = [
  "In Audible, open the player: the screen with the chapter and time left.",
  "Take a screenshot. If Audible opens its own Share sheet, close it.",
  "Tap the screenshot's preview in the corner, then tap Share.",
  "Pick Book Worms. If it's not in the row of apps, swipe to the end and tap More.",
  "Book Worms shows the chapter and percent it saved, with an Undo. Then tap Done and Delete Screenshot, so it doesn't stay in Photos.",
] as const;

export const TROUBLESHOOTING = [
  {
    title: "Book Worms isn't in the Share sheet",
    text: "Swipe the row of apps to the end and tap More. If it's not there either, update Book Worms.",
  },
  {
    title: "“That isn't Audible's player”",
    text: "Take the screenshot on the player, the screen with the chapter and time left, not your library.",
  },
  {
    title: "“Open Book Worms first”",
    text: "Open Book Worms and sign in, so it knows which books you're reading, and mark the audiobook as reading.",
  },
  {
    title: "“Which book?”",
    text: "Nothing on the screenshot said for sure which of your books it was. Tap the right one, or None of these to save nothing.",
  },
  {
    title: "“Couldn't place that screenshot”",
    text: "Log the audiobook once by hand with its length (Log progress → Audiobook), then sharing can work out the rest.",
  },
  {
    title: "“Saved on this phone”",
    text: "Book Worms couldn't reach your account just then. Your place is kept and saved the next time you're online and open Book Worms.",
  },
] as const;

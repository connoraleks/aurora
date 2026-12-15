# How Book Worms gets easier to use

Picked by Connor on 2026-12-14: learn from real readers first (feedback + usage stats), keep the
design system in code, and only bring in a designer once the data points at the flows that hurt.

## 1. What readers tell us (one inbox)

Everything lands in the operator inbox at **bookworms.live/reports → Feedback**, and operators get a
push for each batch of unread notes.

| Source | How it arrives |
| --- | --- |
| Settings → Help improve Book Worms → Send feedback (web + iPhone) | `public.feedback`, `source = 'app'`, with screen, app version and device |
| TestFlight screenshots and crash reports with a comment | copied daily by `.github/workflows/testflight-feedback.yml` (`scripts/testflight-feedback.mjs`), `source = 'testflight'` |
| support@bookworms.live | Connor's Gmail |

The TestFlight copy needs five repository secrets (Settings → Secrets and variables → Actions):
`ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY` (the .p8 file's text), `SUPABASE_URL`
(`https://amgprbtvwavtianzmgpy.supabase.co`) and `SUPABASE_SECRET_KEY` (Supabase → Project
Settings → API keys → secret key). Until they're set the job does nothing. The repository is
public, so the job prints counts only.

## 2. Usage stats (TelemetryDeck)

Anonymous counts, web + iPhone, defined in `src/domain/usage-stats.ts` and mirrored in
`ios/Aurora/Services/UsageStats.swift`. TelemetryDeck app "Bookworms", id
`7E263679-739B-4B85-B3D4-3ADC5F8C6D26`, organization namespace `com.bookworms` (signals go to
`https://nom.telemetrydeck.com/v2/namespace/com.bookworms/`). Emptying `TELEMETRYDECK_APP_ID`
(web) and `UsageStats.appID` (iPhone) turns stats and the Settings switch off. Readers can switch
it off in Settings (web cookie / iPhone AppStorage `aurora-usage-stats`).

Events: `Screen.viewed` (payload `Screen.name`), `Onboarding.finished`, `Book.added`,
`Progress.logged` (manual logs only, not the reader saving its place), `Club.joined`,
`Feedback.sent`, `Reader.opened`. Every event carries `BookWorms.platform` (web / ios).
The account id is sent only as `sha256("bookworms-usage-v1:<uuid>")`.

Funnel to build in TelemetryDeck: Onboarding.finished → Book.added → Progress.logged →
Club.joined. Development builds and preview deploys send test-mode signals.

App Privacy (App Store Connect) once the app id is set: add **Usage Data → Product
Interaction**, used for **Analytics**, **not linked** to the person, **not** used for tracking.

## 3. Every UI change

- Web and iPhone ship together (Connor's parity rule; the EPUB reader is iPhone-only).
- Apple Human Interface Guidelines basics: 44 pt tap targets, Dynamic Type / text zoom, contrast
  on Night and Paper, standard navigation and back behaviour, no surprise gestures.
- Screenshots in the PR: iPhone Duo folded (~466 pt) and unfolded (~626 pt), and the web at
  466 px and 1280 px.
- Before redesigning a flow, look at how Lore, Fable, StoryGraph and Apple Books handle it and
  say what we borrow.
- New screens get a usage-stats name on both platforms (same words).

## 4. Monthly club usability call (30 minutes, one member)

Five members over five months finds most problems in a flow. FaceTime or Zoom with screen
sharing; record only with their OK. Say: "We're testing the app, not you. Think out loud. If
something is confusing, that's the app's fault and exactly what we want to hear."

Pick three tasks (rotate them as fixes land):

1. "You just read 30 pages of the club book. Log it." (Watch: where they look first, page vs
   percent, whether they find the logger from the club page.)
2. "Read what people said about the club book, without seeing anything past where you are."
   (Watch: do they trust the spoiler gate; can they find the newest posts.)
3. "Add the next book you want to read, then find it again." (Watch: search, edition choice,
   Library sections and filters.)
4. Alternates: vote on the next club read; find when the next meeting is; invite a friend.

Don't help unless they're stuck for a minute. Afterwards ask: "What was the most annoying
part? What would you change first?" Note each problem as *what they tried → what happened →
how bad (blocked / slowed / annoyed)*, and send the notes to a Claude thread to turn into fixes.

## 5. When to bring in a designer

After 4-6 weeks of the above, if the same 2-3 flows keep showing up, pay a freelance product
designer for a fixed-scope pass on just those (roughly 20-40 hours). The artist friend handles
the icon, mark and illustrations (art asset list in the App Store launch notes).

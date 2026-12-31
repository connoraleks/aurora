# How Book Worms gets easier to use

Picked by Connor on 2026-12-14: learn from real readers first (feedback + usage stats), keep the
design system in code, and only bring in a designer once the data points at the flows that hurt.

## 1. What readers tell us (one inbox)

Everything lands in the operator inbox at **bookworms.live/reports → Feedback**, and operators get a
push for each batch of unread notes.

| Source | How it arrives |
| --- | --- |
| Settings → Help improve Book Worms → Send feedback (web + iPhone) | `public.feedback`, `source = 'app'`, with screen, app version and device |
| TestFlight screenshots and crash reports with a comment | copied daily by the website (`src/lib/testflight-feedback.ts`, woken at 11:00 UTC by pg_cron job `aurora-testflight-feedback`), `source = 'testflight'` |
| support@bookworms.live | Connor's Gmail |

The TestFlight copy uses the App Store Connect key in the database (the same one the Discord
posts use, handed over from the repository's secrets: see `docs/app-store-updates.md`). It used
to be a GitHub Actions schedule, which rarely fired on this repository. Run it by hand from the
Supabase SQL editor: `select app.call_site_job('testflight_feedback_url', '{}'::jsonb, 60000);`
It reports counts only.

## 2. Usage stats (TelemetryDeck)

Anonymous counts, web + iPhone + Android, defined in `src/domain/usage-stats.ts` and mirrored in
`ios/Aurora/Services/UsageStats.swift` and `android/rules/…/Usage.kt`. TelemetryDeck app "Bookworms", id
`7E263679-739B-4B85-B3D4-3ADC5F8C6D26`, organization namespace `com.bookworms` (signals go to
`https://nom.telemetrydeck.com/v2/namespace/com.bookworms/`). Emptying `TELEMETRYDECK_APP_ID`
(web) and `UsageStats.appID` (iPhone) turns stats and the Settings switch off. An Android build from
a computer sends nothing unless it was made with `AURORA_REPORTS=test`.

The tracking plan, with the seven questions the stats answer, is `.telemetry/tracking-plan.yaml`
(audit of what came before: `.telemetry/audits/`). Twelve signals, the same everywhere:

| Signal | Details (all from fixed lists) | Counts |
| --- | --- | --- |
| `Screen.viewed` | `Screen.name` | Each screen once per person per day on a phone, once per visit on the website |
| `Onboarding.finished` | | "Set up your profile" done (sign-up) |
| `Book.added` | `Book.status`, `Book.via`, `Book.kind` | A book new to the list (not moves, not imports) |
| `Progress.logged` | `Progress.format`, `.mode`, `.via`, `.finished` | Progress logged by hand (not the reader saving its place) |
| `Reader.opened` | `Reader.kind` | A book or comic opened in the iPhone reader |
| `Club.joined` | `Club.via` | Joined by link, by in-app invite, or by starting the club |
| `Discussion.posted` | `Discussion.kind` | A club comment, a reply, or an emoji on a passage |
| `Friend.requested` | | A new friend request (not accepting one) |
| `Store.opened` | `Store.name` | A Get a copy link followed |
| `Search.noResults` | `Search.kind` | A book, comic or people search that stayed empty for 2 seconds |
| `Error.shown` | `Screen.name` | An error message appeared (web: red alerts; apps: error alerts) |
| `Feedback.sent` | | Feedback sent from Settings |

Every signal also carries `BookWorms.platform` (web / ios / android), `BookWorms.channel` (web / app store /
testflight / google play), `BookWorms.layout` (phone / folded / unfolded / tablet / desktop), `BookWorms.theme`,
`BookWorms.accountAge` (first day / first week / first month / older) and the app version; the
apps add the phone's model, system version, build number and text size (Android's by the iPhone's nearest name, so both
land in one chart). The account id is sent only as
`sha256("bookworms-usage-v1:<uuid>")`.

Rules:
- Every value comes from a fixed list in code. Never names, titles, ids or anything typed.
- Nothing is sent while signed out, from the App Review demo account, or when the reader's
  switch is off. The switch is saved on the account (`user_settings.share_usage_stats`), so it
  covers the website and the apps; the website and the iPhone keep a copy (cookie / UserDefaults
  `aurora-usage-stats`) so it is obeyed at once. Android asks the account each time it opens or
  comes to the front, and sends nothing, crash reports included, before it has answered; what happened meanwhile waits in memory, twenty things at most.
- The website saves nothing else in the browser for stats: no visit id, no list of screens, no
  details cookie. Signals sent from the server therefore carry no layout or theme.
- What the database already records exactly (votes, RSVPs, reviews, imports, saved quotes,
  Discover answers) gets no signal: count those with SQL.
- TelemetryDeck's free plan stops accepting data at 50,000 signals a month. Screens count once
  a day for that reason. Check the month's total before adding a signal that could fire often.
- `src/domain/usage-parity.test.ts` reads the Swift file and fails when the two platforms differ.
  Android's lists replay the cases that code writes (`shared/cases/usage-*.json`).
- Development builds and preview deploys send test-mode signals.

Charts to build in TelemetryDeck: the activation funnel (Onboarding.finished → Book.added →
Progress.logged → Club.joined, split by `BookWorms.accountAge`), weekly people by platform,
Progress.logged by format / mode / via, screen reach (people per `Screen.name`), Error.shown and
Search.noResults by screen and platform, Store.opened by store, and layout / text size.

App Privacy (App Store Connect): **Usage Data → Product Interaction** and **Identifiers → User
ID** (TelemetryDeck's guide asks for it even though the id is hashed), each used for
**Analytics**, **not linked** to the person, **not** used for tracking. Google Play's form:
`docs/google-play.md`.

## 3. Every UI change

- Web and iPhone ship together (Connor's parity rule; the EPUB reader is iPhone-only, and so are things only a phone has: widgets and the choice of app icon).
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

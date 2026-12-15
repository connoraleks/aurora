# App Store updates in Discord

The club's Discord channel gets a post when Book Worms changes on the App Store. Nobody has to
remember to announce anything.

| What happened | What gets posted | Where it's read from |
| --- | --- | --- |
| A new version is live on the App Store | "Book Worms 1.1.0 is out on the App Store", the What's New text, a link to the listing | Apple's public lookup (what readers actually see) |
| A new TestFlight build is ready for outside testers | "Book Worms 1.1.0 (12) is ready in TestFlight" and its What to Test notes | App Store Connect |
| App Review status changes (off) | "…is waiting for App Review", "…is in review with Apple", approved, needs changes | App Store Connect |

## How it works

`.github/workflows/app-store-updates.yml` runs `scripts/app-store-updates.mjs` every 20 minutes.
The deciding part is `scripts/lib/app-store-updates.mjs`, tested by
`src/domain/app-store-updates.test.ts`.

- It remembers what it already announced (newest version, highest build number) in the GitHub
  Actions cache, so each thing is posted once. If a post fails it is tried again next run.
- The first run, and any run after the memory is lost, stays quiet and just notes what is out
  now. Old news is never posted.
- A TestFlight build is announced when outside testers can install it (after Beta App Review),
  not when it is uploaded. Several new builds at once: only the newest is posted.
- Every post shows the app icon as its avatar (the App Store's copy, so a new icon follows on
  its own). A release post also carries the share card from `src/app/opengraph-image.jpg`.
- Posts can't ping `@everyone`, whatever the release notes say.
- The repository is public, so the logs show version numbers and counts only.

## Setup (repository secrets: Settings → Secrets and variables → Actions)

- `DISCORD_WEBHOOK_URL`: the channel's webhook (Discord → channel settings → Integrations →
  Webhooks). Anyone holding it can post to the channel, so it lives only here. Without it the
  job does nothing. To move the posts to another channel, make a webhook there and replace it.
- `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY` (the .p8 file's text): only for TestFlight
  and review posts. The same three the TestFlight feedback copy uses. Without them, new
  versions are still posted.

To change what gets posted, edit `APP_STORE_UPDATE_EVENTS` in the workflow
(`release`, `testflight`, `review`).

## Trying it

Actions → App Store updates → Run workflow, then pick a mode:

- `test` posts one line that says it's a test.
- `dry-run` prints what would be posted and posts nothing.
- `check` is the normal run.

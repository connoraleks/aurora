# App Store updates in Discord

The club's Discord channel gets a post when Book Worms changes on the App Store. Nobody has to
remember to announce anything.

| What happened | What gets posted | Where it's read from |
| --- | --- | --- |
| A new version is live on the App Store | "Book Worms 1.1.0 is out on the App Store", the What's New text, a link to the listing | Apple's public lookup (what readers actually see) |
| A new TestFlight build is ready for outside testers | "Book Worms 1.1.0 (12) is ready in TestFlight" and its What to Test notes | App Store Connect |
| App Review status changes (off) | "…is waiting for App Review", "…is in review with Apple", approved, needs changes | App Store Connect |

## How it works

The database wakes `/api/v1/store-updates` every 10 minutes (pg_cron job `aurora-store-updates`,
with the jobs' secret like the website's other background jobs: `src/lib/job-auth.ts`). The
route runs `src/lib/store-updates.ts`; the deciding part is `src/domain/app-store-updates.mjs`,
tested by `src/domain/app-store-updates.test.ts`.

It used to run on a GitHub Actions schedule, which never fired on this repository (only runs
started by hand ever happened), so builds 13 and 14 went unannounced. Don't move it back.

- It remembers what it already announced (newest version, highest build number) in the
  database (`app.config` key `store_updates_state`), so each thing is posted once. If a post
  fails it is tried again next run.
- With no memory at all it stays quiet and just notes what is out now. Old news is never
  posted. (The move started it at "1.0.0 live, build 13 announced", so build 14 posts once.)
- A TestFlight build is announced when outside testers can install it (after Beta App Review),
  not when it is uploaded. Several new builds at once: only the newest is posted.
- Every post shows the app icon as its avatar (the App Store's copy, so a new icon follows on
  its own). A release post also carries the share card from `src/app/opengraph-image.jpg`.
- Posts can't ping `@everyone`, whatever the release notes say.
- Logs show version numbers and counts only.

## Setup

The Discord webhook and App Store Connect key live in the repository's secrets
(Settings → Secrets and variables → Actions) and are handed to the website by
`.github/workflows/store-updates-secrets.yml`, which runs by itself when that file changes on
main. GitHub signs a token proving the request is that workflow on main
(`src/lib/github-oidc.ts`); the website saves the values in `app.config` (server only).

- `DISCORD_WEBHOOK_URL`: the channel's webhook (Discord → channel settings → Integrations →
  Webhooks). Anyone holding it can post to the channel. Without it the job does nothing. To
  move the posts to another channel, make a webhook there, replace the secret, then run
  "Hand Discord + App Store keys to the website" (Actions → Run workflow).
- `ASC_KEY_ID`, `ASC_ISSUER_ID`, `ASC_PRIVATE_KEY` (the .p8 file's text): only for TestFlight
  and review posts. Without them, new versions are still posted.

To change what gets posted, set `store_updates_events` in `app.config` (SQL editor), e.g.
`insert into app.config values ('store_updates_events', 'release,testflight,review') on conflict (key) do update set value = excluded.value;`

## Trying it (Supabase SQL editor)

- Dry run, posts nothing: `select app.call_site_job('store_updates_url', '{"mode":"dry-run"}'::jsonb, 30000);`
  then read the answer in `net._http_response` (newest row).
- Normal run: same with `'{"mode":"check"}'`.
- `'{"mode":"test"}'` posts one line that says it's a test.
- Is it running? `select status_code, created from net._http_response order by id desc limit 5;`
  and `select * from cron.job_run_details where jobid = (select jobid from cron.job where jobname = 'aurora-store-updates') order by start_time desc limit 5;`

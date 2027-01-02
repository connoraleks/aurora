# Notifications

What people hear about, and how it reaches them. The website and both apps show the same things.

## What triggers one

Database triggers (`supabase/migrations/20261223000100_notifications.sql`) write a row per
recipient into `notifications`:

| Kind | Who gets it | Settings group |
|---|---|---|
| `reply` | the author of the comment replied to (if they can read the reply) | Replies to you |
| `discussion` | club members who can read the new post (anchor at or behind their position) | Club discussions |
| `meeting_new`, `meeting_changed`, `meeting_cancelled` | club members | Meetings |
| `meeting_reminder` | members who didn't say "can't go", once, within a day of the meeting, and not until six hours after they last heard about it (`meetings.announced_at`: made, or its time or place changed), so a meeting made for tonight isn't followed by a reminder within the hour | Meetings |
| `round_nominating`, `round_voting`, `poll`, `club_read` | club members | Club news |
| `nomination_removed` | whoever's book an admin took out of the vote (not the club's own, from the wishlists). An admin going back to nominations sends `round_nominating` again, and unread rows about the earlier step go | Club news |
| `member_joined` | club owner and admins | Club news |
| `club_owner` | whoever a club is handed to, or who inherits it when its owner deletes their account; an unread one goes if the club is handed on again | Club news |
| `friend_request`, `friend_accepted` | the other person | Friends |
| `club_invite` | the person an admin invited (in-app invite, `club_member_invites`); accept or decline under Clubs | Friends |
| `loan_request` | the owner of a paper book a friend would like to borrow, once it's theirs to lend | Friends |
| `loan_lent`, `loan_asked_back`, `loan_due` | whoever asked for or has the book: it's theirs to read, its owner needs it back, it goes back in two days (`queue_loan_reminders()`, one reminder a loan) | Friends |
| `loan_past_due`, `loan_more_time`, `loan_returned` | the owner: once after the day it was due, when the reader keeps it two more weeks, and when they gave it back | Friends |
| `file_request` | the owner of a book file shared with a club, when a clubmate asks to take it offline for some days; at most 3 a day from one person, and an unread one goes when it's taken back or answered | Friends |
| `file_lent`, `file_asked_back` | the clubmate: the owner said yes (a no sends nothing), or would like it back | Friends |
| `cheer` | whoever was cheered | Cheers |

Rules: never yourself, never across a block, never a comment past your position (spoilers).
Deleting or hiding a comment removes its words from notifications. Editing one updates the
words for everyone who can read it; if the edit moves it later in the book, people who haven't
read that far lose it as if it had been removed. Posts in the same
discussion, cheers and new members fold into one unread row (`group_key`), which is pushed
and emailed only once until it's read.

Rows hold data, not sentences. `src/domain/notifications.ts` (web, push, email) and
`ios/Aurora/Notifications/AppNotification.swift` (app) turn them into words and links; keep
them in step.

## Where it shows

- **Web:** bell in the header with the unread count, `/notifications`, "New for you" at the
  top of Home, a dot on Social in the nav and a count on Clubs and Friends in its switch,
  Settings → Notifications.
- **iPhone and Android:** the same card on Home, a bell at the top of Home, the list, a badge count on
  the Social tab (clubs plus friends), a count on Clubs and Friends in its switch and, on the iPhone, on the
  app icon, push notifications, Settings → Notifications.
- Opening a discussion, a club or the friends page marks what's about it read
  (`mark_notifications_read_for`).

## Asking to send them (iPhone and Android)

The phone shows its own prompt once, so a card of ours asks first (`PushAskCard`), and only where alerts
are worth having: a club's page (where joining leads), an open book vote, a conversation with a
friend (there it's a slim banner at the top, `PushAskBanner`, that never covers a message or the
writing box), and Home for somebody with a club or a friend. Never on a first day with nobody to
hear from. The website has no push, so it asks nothing.

The rules are in `ios/Aurora/Notifications/PushAsk.swift` and, the same for Android, `PushAsk.kt` in `android/rules` (Connor, 2026-12-28: not annoying):

- One memory for all of those places, and one of them shows it at a time: the first it was seen in,
  except that it leaves Home once somebody gets to one of the others.
- Twice at most on a phone, ever. The second is two weeks after "Not now" or later, not on Home,
  and its button says "Don't ask again".
- A card nobody answers goes away after three days of being seen, and counts as a "Not now".
- Nobody is asked once the phone has their answer, yes or no. Settings keeps its own button. (Android before 13
  has no prompt: there the card's own answer counts.)
- "Not now" on the card from before these rules counts as the first of the two.

A new place that wants to ask is a new `PushAsk.Place`, never a prompt of its own.

## Delivery (push and email)

`/api/v1/notifications/deliver` claims undelivered rows (`claim_notification_deliveries`,
service role) and sends:

- **Push** to the phones in `push_devices` (the app registers after the reader allows
  notifications; sign-out removes it): iPhones through APNs (`apns.ts`), Android phones through
  Firebase Cloud Messaging (`fcm.ts`). Both get the same words. An Android phone is named by its
  Firebase installation id (registration tokens are deprecated) and gets only data, and the app
  shows the alert itself: one whose `reader` isn't who is signed in there is dropped.
  No account id goes through Google: `reader` and `group` are scrambled. A link can hold a username.
- **Email** through Resend, from noreply@bookworms.live, for the groups the reader has email on.

It runs when the database wakes it (pg_net, right after rows are written) and once a day as a
sweep (pg_cron job `aurora-notification-sweep`), which also queues meeting reminders and
clears out old notifications. pg_cron queues reminders hourly too.

A push or email that fails for a reason that may pass (APNs, Google or Resend down, busy, slow, or
refusing our key) is tried again: the sender hands back what is still owed
(`retry_notification_deliveries`: the email, and the phones that got no push), kept in
`app.notification_retries`, and that part alone is offered again after 5 minutes, then 30
minutes, then 3 hours, then given up. What arrived is never sent twice, a retry is dropped
once the reader has seen the notification in the app, and a message the service will never
accept (a bad address, a payload it rejects) isn't retried. pg_cron job
`aurora-notification-retry` checks every 10 minutes and wakes the sender only when something
is waiting, which also picks up a notification whose first wake-up was lost.

The endpoint only answers callers with the jobs' secret (`src/lib/job-auth.ts`), sent as
`Authorization: Bearer …`. The database makes that secret itself (`app.config`, key
`job_secret`, migration `20270121000200_job_secret.sql`) and sends it with every wake-up, so
there is nothing to set up. The hourly genre catch-up (`/api/v1/books/genres/catch-up`, pg_cron
job `aurora-genre-catch-up`) is protected the same way. On a host without pg_cron, add the two
paths to `crons` in `vercel.json` and set `CRON_SECRET` in Vercel: Vercel Cron sends it, and
the endpoints accept it too.

### Setup (Vercel environment variables)

| Variable | What |
|---|---|
| `SUPABASE_SECRET_KEY` | Supabase → Project Settings → API keys → a secret key (`sb_secret_…`). Without it nothing is pushed or emailed; the in-app list still works. |
| `APNS_KEY_ID`, `APNS_PRIVATE_KEY` | An Apple Push Notifications key: developer.apple.com → Keys → + → Apple Push Notifications service (APNs), Sandbox & Production. Paste the .p8 file's contents. |
| `FIREBASE_SERVICE_ACCOUNT` | For Android: Firebase console → Project settings → Service accounts → Generate new private key. Paste all of the JSON file. Without it Android phones get no pushes, and nothing else changes. |
| `RESEND_API_KEY` | resend.com → API Keys (sending access, bookworms.live domain). |

The Android app takes four values from the same Firebase project when it's built (`android/README.md`), and has no push
without them. What it does with an alert, and whom it registers the phone for, is in
`android/app/src/main/kotlin/live/bookworms/app/push`.

The iPhone app needs the Push Notifications capability (`aps-environment` in
`Aurora.entitlements`); automatic signing adds it to the App ID on the next build.

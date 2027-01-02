# Google Play: what we answer about data

Google Play asks what an app does with data before it can be tested by more than a few people
("Data safety", under App content in the Play Console). These are the answers for Book Worms, and
where each comes from. The privacy policy (`src/app/privacy/page.tsx`) must say the same.

Google's page, read December 31, 2026: https://support.google.com/googleplay/android-developer/answer/10787469

- An app that is only on **internal testing** doesn't need the form. Closed and open testing and the
  public release do.
- "Collected" is anything that leaves the phone, also when it goes to a company that works for us.
- "Shared" is giving it to somebody else. A company that only works for us (Supabase, Vercel, Resend,
  TelemetryDeck, Sentry, Anthropic, Google's Firebase for alerts) doesn't count, nor does something the reader does themselves and
  expects, such as opening a store or handing a picture to another app.
- A code that stands in for a person still has to be named.

## The first questions

| Question | Answer |
| --- | --- |
| Does the app collect or share any of the required kinds of data? | Yes |
| Is all of it encrypted on its way? | Yes. The app only talks to `https` addresses. |
| Can people ask for their data to be deleted? | Yes |
| Where somebody without the app can delete their account | https://bookworms.live/support#delete-account |
| Privacy policy | https://bookworms.live/privacy |
| Is any data shared? | No, for every kind below |

## What is collected

"Can be left out" means the reader can use the app without giving it.

| Google's kind | Collected | Can be left out | What for | What it is here |
| --- | --- | --- | --- | --- |
| Personal info: name | Yes | No | App functionality, account management | Display name |
| Personal info: email address | Yes | No | Account management, developer communications | Sign-in, codes, emails they left on |
| Personal info: user IDs | Yes | No | App functionality, account management, analytics | Username, account id; the scrambled code in usage stats |
| Photos and videos: photos | Yes | Yes | App functionality | Profile picture, a cover of your own |
| Messages: other in-app messages | Yes | Yes | App functionality | What somebody writes to a friend or in a club's chat. Kept in our database, and the newest on the phones of who is in the chat. An alert can show the first words of one, and goes through Google (Firebase Cloud Messaging) |
| Files and docs | Yes, used and thrown away | Yes | App functionality | The export file of an import. Read by our server, not stored |
| Contacts | Yes | Yes | App functionality | Who your friends are, whom you asked and whom you blocked. Google counts this "social graph information" as contacts; the phone's own contacts are never read |
| App activity: app interactions | Yes | Yes | Analytics, app functionality | Usage stats, unless switched off; when you were last active |
| App activity: in-app search history | Yes | Yes | App functionality | The words of a search, which our server passes to the book catalogs without saying whose they are |
| App activity: other user-generated content | Yes | Yes | App functionality | Bio, reviews, quotes, notes (to a friend, about a book you lend them and about one on a shelf you share, too), replies, tags, feedback |
| App activity: other actions | Yes | Yes | App functionality, personalization | Library, progress, reading time, ratings, goals, votes, genres |
| App info and performance: crash logs | Yes | Yes | Analytics | Crash reports, unless switched off |
| App info and performance: diagnostics | Yes | Yes | Analytics | That the app stopped answering, or that a screen failed, with the phone's model and Android version |
| Device or other IDs | Yes | Yes | App functionality | Only once somebody turns on alerts: the Firebase installation id, a made-up code for this copy of the app. It's how Google finds the phone, and is kept in our database until they sign out. Nothing of the phone's own is read, and no advertising id |

## What isn't

| Google's kind | Why not |
| --- | --- |
| Location | No permission, and nothing works out a place from the address of the connection: Sentry is told not to, and TelemetryDeck says it keeps no addresses |
| Address, phone number, race, beliefs, orientation, other personal info | Never asked |
| Financial info | Nothing is sold in the app |
| Health and fitness | Never asked |
| Audio files | Nothing is recorded or sent |
| Calendar | Nothing is read. Adding a meeting to it (part 4) stays on the phone |
| Web browsing | Pages open in the phone's own browser, which tells the app nothing |
| Installed apps | Never looked at |

The code usage stats have for a visit is made up, kept in memory and gone when the app closes, so it isn't a device id.

What Firebase collects by itself was read on January 2, 2027 (https://firebase.google.com/docs/android/play-data-disclosure):
the installation id, the app's version, and the phone's model and Android version, encrypted on the way. We use its
messaging and nothing else of it: no Google Analytics, no delivery statistics.

An Audible screenshot is read on the phone and never leaves it, so it isn't named above.

## The one shop

"Get a copy" on a book's page and "Give to" on a friend's both lead to a printed book at Bookshop.org, on phones set to
the United States, and to no other shop. Google's payments policy leaves things that are posted to you alone
(support.google.com/googleplay/android-developer/answer/9858738, read on 2026-12-30), and doesn't settle links to where
ebooks and audiobooks are sold, so those stay out (`Shops.SHOWN`). Nobody is told that somebody looked, and nothing is
saved. `PRINT_BOOK_LINKS=off` in Vercel takes the shop away without a new version.

## Before each release

Read this again when a part adds something that leaves the phone, and change it, the privacy policy and
the form in the Play Console in one go.

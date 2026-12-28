# Book Worms for Android: the base

Status: approved by Connor, December 28, 2026. The plan is `docs/superpowers/plans/2026-12-28-android-base.md`. The whole-app plan, with the reasons for a separate app, is the document "Book Worms for Android: how to build it".

## What this is

The Android app is too big for one design, so it is built in stages and each stage gets its own. This one covers two things:

1. How the whole Android app is put together, so later stages don't have to decide it again.
2. The first real stage, the base: you sign in and land in an app that looks like yours, with your books in it.

**Why:** Connor wants Book Worms to reach people who don't have an iPhone, and wants nothing a reader can do in one phone app to be missing from the other. The website is outside that rule.

**Where we stand:** the throwaway trial (December 28, 2026) showed that our own reader, with the same places in a book and the same page curl, works on a simulated Android 16 phone. Two things wait for a real phone: whether Audible lets us hear it, and how smooth the page turn is. The base depends on neither.

## Goals

- Someone with an existing account signs in and sees their own theme, name and books.
- Someone new can create an account and set up their profile.
- A rule the apps share, such as how a percent is rounded, can't quietly come out differently on Android.
- There is a list of everything the iPhone app does, and checks that keep it honest.
- Android work never waits for the Mac, and never holds up iPhone or website work before Android is public.

## Not in the base

- Logging, search, Discover, clubs, friends, messages, notifications, the readers, audio and widgets. They have their own stages.
- Any public release. The public gets the app when the list of features is complete, not before.
- Changes to the iPhone app, to the website's pages or to the database.
- Anything Android could do that the iPhone app can't.

## What would make it a failure

- It feels like a website in a box, or like an iPhone app that was copied without thought: a Back that goes to the wrong place, text that ignores the phone's text size.
- The two apps show different numbers for the same book.
- The feature list goes stale and stops being believed.

## Approaches

**The app itself.** Connor picked "Its own Android app" on December 28, 2026, over sharing the iPhone's code through Skip. The price is that each feature is written once more.

**Keeping the shared rules the same.** Three ways:

| Way | For | Against |
| --- | --- | --- |
| Rewrite each rule and its tests by hand | Simple to start | Two sets of tests can drift, and nobody notices |
| **Rewrite each rule, but test it against answers made by the website's code** (my pick) | One set of right answers. When a rule changes, Android's tests say so until Android changes too | Each shared rule needs a list of example inputs |
| Run the website's own rule code inside the app | Nothing written twice | Slower start, harder to debug, and awkward to call from every screen |

## How the whole app is put together

### Where it lives

A new `android/` folder in the same repository, in Kotlin with Jetpack Compose. Two parts to begin with:

- `rules`: plain Kotlin with no Android in it. Every shared rule lives here, so its tests run in seconds.
- `app`: screens, sign-in, talking to the database.

The reader becomes a third part, `reader`, in its own stage. The trial's code is not carried over: that stage decides what to take from it.

The app needs Android 10 or later, the oldest version where hearing another app is possible, and is built for Android 16, which Google Play requires of new apps. Its permanent name on Google Play is `live.bookworms.app`.

### What it talks to

The same as the iPhone app: Supabase directly for most things, and `/api/v1` on bookworms.live where the iPhone uses that. Who may see what is already decided in the database, so Android needs no rules of its own for it.

Supabase's own library for Kotlin (`supabase-kt`, official since December 2026) does the talking. Its version 4, the first under Supabase's own name, is still a test version, so the base starts on 3.9 and moves when 4 is finished. Only one small layer in the app touches it.

Test builds talk to the live service, like the iPhone's. The two public settings they need are kept in GitHub, since the repository doesn't hold them.

### One answer for each shared thing

- **What to ask the database for.** `npm run reads` writes the iPhone's list from `src/lib/reads.ts` today. It will write Android's too.
- **Colors and sizes.** Made from `src/design/tokens.ts` by the same kind of command. That file first gets the colors it lacks today: the firmer text over a theme's color, and the high-contrast set. The contrast test then covers Android's copy too.
- **Rules.** A new command, `npm run cases`, runs the website's own functions over a list of example inputs and saves the answers in `shared/cases/`. Android's tests replay them. The website's tests fail when the saved answers are out of date.
- **Numbers the server works out**, such as streaks, are read from the server, as the iPhone does. They are never worked out a second time in the app.
- **Rules only the iPhone has**, such as the exact place in a book: their Swift tests are ported with them, in the stage that needs them.

### The list of features

`src/domain/app-features.ts` holds one line for each thing a reader can do on the iPhone: its name, the area it belongs to, which stage brings it to Android, whether Android has it yet, and the closest match where Android can't do the same.

It is filled in now from the iPhone app's screens, menus and settings and from every What's new entry. To keep it honest:

- Every screen in the shared list of screen names belongs to a feature on the list, or is marked as website only.
- Every new What's new entry names the feature it is about.
- The check that already compares what the website and iPhone read from the database also reports what the iPhone uses and Android doesn't yet.
- From the day Android goes public, a feature missing on one side fails the check, so it can't be merged. Until then it only shows on the list.

These can't see everything. A single missing button would pass. So each stage also ends with the two apps compared screen by screen, from pictures.

### Looks like Book Worms, behaves like Android

- **Same look:** the same layout, cards, colors, covers and words as the iPhone app, in Night and Paper and in your own theme.
- **Android's behavior:** its Back gesture, its share menu, its text size setting and TalkBack, its screen reader. The app doesn't take its colors from the phone's wallpaper, because your theme decides them.
- **What has to differ:** Apple's fonts and icons may not be used on Android. Headings use Fraunces, the website's serif, and text uses the phone's own font. Icons come from Google's free Material Symbols. Cards have the same see-through color without Apple's glass effect.
- **Sizes:** an ordinary phone, a foldable closed and open, and a tablet. On a wide screen the tabs move from the bottom to the side.

Before the screens are built, Connor sees pictures of sign-in, Home and Library beside their iPhone versions and can change the look.

### How it is checked

- A GitHub check on Linux builds the app and runs its tests whenever `android/` or something it is made from changes. Nothing runs on the Mac.
- **Before Android is public, a failure there never blocks an iPhone or website change.** It shows as a warning, and Android has to be caught up before its stage counts as done. Once Android is public, it blocks.
- Screens are drawn and compared without a phone, in Night and Paper, at ordinary and largest text, on the phone, foldable and tablet sizes.
- Signing in and the main path are clicked through on a simulated phone against the same local copy of the backend the website's click-through tests use. That copy has no Google or Apple, so those two are tested there with a pretend answer, and once for real by a person with an Android phone.

## The first stage: what you can do when it's done

1. **Sign in** the way the iPhone app does it: your email first, then your password or a 6-digit code, or Google or Apple. Google and Apple open a secure browser page and come back to the app. Someone who signed in with a code is offered a password.
2. **Set up a new account:** name, username, and how you heard about Book Worms, with the iPhone app's words. Your starter picture shows. Changing it comes with profiles.
3. **Move around:** Home, Library, Social and You, with Search set apart. Each tab remembers where you were in it, Back goes where you'd expect, and the app reopens on the tab you left.
4. **See your theme:** Night, Paper or whatever the phone uses, your own colors and heading style, and your theme book's glow. It is kept on the phone, so the app opens in it.
5. **See your books:** Library shows them by status with the right covers and percents, from your account. It is a plain page of covers, for looking only. Your shelf style, keepsakes, stacks, own order, filters and the other views come in the next stage with opening and logging, and their buttons aren't shown until then.
6. **Sign out**, which removes everything of yours from the phone. An account can already be deleted on the website; the app gets its own button with Settings, before any release.

Home, Social, You and Search show their title and a plain line saying what will be there. Nobody outside the project gets this version, so nothing half finished reaches a reader.

### When something goes wrong

- **No connection:** your books and theme from last time show, with a line saying they may be out of date. A first start without a connection says so and offers to try again.
- **Couldn't load:** the page says that and offers to try again. It never looks as if you have no books.
- **The email check fails twice:** the app says so, and doesn't guess between a password and a code. The iPhone app learned this one the hard way.
- **Your sign-in has ended:** you land on the sign-in screen with a short reason.
- **Sign-in and backups:** the sign-in is kept encrypted, and is left out of Android's automatic backup.

### Done means

- The six steps above work on a simulated phone, with an existing account and a new one. Google and Apple sign-in may still be waiting for their one check on a real phone.
- Shared rules match: percents, counts and names in sentences, calendar days, theme colors, and which usernames are allowed.
- The feature list is complete for today's iPhone app, and its checks run.
- Every text color passes the contrast test, everything you tap is at least 48 points in size, and the screens work with TalkBack and the largest text.
- `AGENTS.md` and `docs/architecture.md` say how Android fits in.
- Connor has seen the pictures and says it looks right.

## After the base

Each of these gets a short design of its own, in this order: books and reading; people; the reader, then comics; sound; Android's own surfaces, such as widgets and the reading timer; the closed test and Google Play.

Testers can start after "books and reading". By then we need:

- **A Google Play account** (Connor). Its small test track gives testers an app that updates itself.
- **Error reports for Android**, with the privacy policy and the store answers updated first, as our rules ask.
- **The key that signs the app**, kept as a GitHub secret with a copy for Connor.

Three questions stay open until their stage, and none of them affects the base: how a book lent inside a club reaches an Android phone, whether Listening can work with Audible, and what older phones do for The Story So Far.

## Left to the builder

Library versions; file and class names; how pages are kept when Android closes the app; which tool compares screen pictures; the example inputs for each shared rule; the exact wording of the lines on empty tabs.

Things to know:

- `aurora://auth-callback` is already allowed as a way back from Google and Apple, so sign-in needs no new setup in Supabase.
- Apple sign-in on Android uses the website's Apple key, which has to be renewed every six months (`docs/sign-in.md`). When it lapses, Apple sign-in stops on Android as well as on the website.
- Links to bookworms.live don't open in the Android app until the stage that has the pages they lead to.

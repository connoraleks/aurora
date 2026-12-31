# Android usage stats and crash reports: implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** the Android app counts the same things as the iPhone app, says when it broke, and stops both at once with one switch; the privacy page says so first.

**Architecture:** what may be sent is decided in `rules` (plain Kotlin): fixed lists, a signal, a crash report built from parts. `app/usage` holds the two things that send (`UsageStats`, `CrashReports`), the phone's facts and the switch. Screens and models see one small interface, `Counts`. No Sentry or TelemetryDeck library: the website has none either, and nothing then has to be scrubbed.

**Tech stack:** Kotlin, ktor (already there), SharedPreferences for what has to be read at once.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 1), `docs/ux-process.md` section 2, AGENTS.md on crash reports.

## Global constraints

- Every value comes from a fixed list in code. Never a name, title, id, address, search or anything typed; never an error's own message.
- Same signal, screen and detail names, salt, app id, address and excluded accounts as `src/domain/usage-stats.ts`. New there: platform `android`, channel `google play`. A test compares the Kotlin with it.
- Nothing is counted while signed out, for the excluded account, or with the switch off. The switch is `user_settings.share_usage_stats`, obeyed at once, before it's saved.
- What isn't sent is kept in memory only, 20 at most. A screen counts once per person, phone and day.
- Debug builds: signals in test mode, no crash reports unless built with `AURORA_CRASH_REPORTS=test`.
- A crash report holds: the error's type, a sentence from a fixed list or "(message left out)", our and Android's stack frames (class, function, file, line), screen, layout, code, phone maker and model, system version, app version. `user.geo` empty, `infer_ip: never`. No other part.
- The privacy page changes in the same pull request, before the first build that sends.

## Review focus

- Switched off on the website, then this phone opens (or somebody signs in here for the first time): nothing may go out before the phone knows, and nothing after.
- A crash while the app starts, or a report file cut off by a full phone: the app must open, and one bad file may not stop the others or repeat forever.
- An error's text, a class name made at run time, or a thread's name that quotes a title: nothing of it may be in the report.
- Two people on one phone, the second signs in while the first one's counts wait: never sent as the second, nor after signing out.
- The app opened again days later on the page it was on: that page counts for the new day, once.

## Tasks

### Task 1: the website's lists know Android

**Files:** `src/domain/usage-stats.ts`, `usage-stats.test.ts`, new `src/domain/usage-android.test.ts`, new `src/domain/shared-cases-usage.ts` (in `shared-cases.ts`), `.telemetry/tracking-plan.yaml`.

**Produces:** `CHANNELS` with `"google play"`, `USAGE_PLATFORMS = ["web","ios","android"]`, `buildSignal({platform: "android"})`; `shared/cases/usage.json` with `accountAge`, `countScreenOnce`, `hash`, `signal`.

- [ ] Test first in `usage-stats.test.ts`: `buildSignal` for android says `"BookWorms.platform": "android"`, `"BookWorms.channel": "google play"`. Fails, then passes.
- [ ] Cases: ages at 0.9, 1, 6.9, 7, 29.9, 30 days, no date and a date to come; screens with nothing stored, unreadable, another day, another person, the same again; the hash of a made-up id in capitals and small letters; one signal of each kind.
- [ ] `usage-android.test.ts` (parity, after `usage-parity.test.ts`): reads `Usage.kt` and expects the same events, screens, values, id, address, salt and excluded accounts, and that nothing outside `app/usage` posts a signal. It fails until Task 2.

### Task 2: what may be said, in Kotlin

**Files:** `rules/Usage.kt`, `rules/CrashReport.kt`, tests `UsageTest.kt`, `CrashReportTest.kt`.

**Produces:**
- `enum class Screen(val word: String)`, `BookVia`, `ProgressMode`, `ProgressVia`, `SearchKind` (`word` each); `BookVia.from(Screen)`, `ProgressVia.from(Screen)`.
- `class Signal private constructor(val type: String, val details: Map<String, String>)` with `viewed(Screen)`, `errorShown(Screen)`, `bookAdded(status, via, comic): Signal?`, `progressLogged(format, mode, via, finished): Signal?`, `storeOpened(id)`, `searchNoResults(kind)`, `ONBOARDED`, `FEEDBACK`.
- `object Usage { hash(userId); accountAge(made, now); countScreenOnce(stored, screen, day, who): Pair<Boolean, String>; textSize(fontScale); batch(signals…): String }`.
- `CrashReport.of(error: Throwable, about: About): JsonObject`, `CrashReport.fault(type, code, about)`, `CrashReport.ended(how: Ended, about)`, `CrashReport.envelope(report, sentAt): String`, `CrashReport.knownMessage(text)`.

- [ ] `UsageTest` replays the cases. Text sizes: 0.85 → `S`, 1.0 → `L`, 1.15 → `XL`, 1.3 → `XXXL`, 1.5 → `AccessibilityM`, 2.0 → `AccessibilityL`: the iPhone's name for the nearest size.
- [ ] Where from: Search, Find a book, Author → search; Book → book page; Discover, Awards, Help me pick, Home → discover; Series → series; else other. Progress: Home → home, Book → book page, else other.
- [ ] `CrashReportTest`: an error whose message is `Couldn't open "Beloved"` says `(message left out)`; `Index 5 out of bounds for length 5` says `Index out of range`; causes come too, five at most, and a ring of causes ends; frames oldest first, 100 at most, `in_app` for `live.bookworms`; a type or function name with a space becomes `Error`/is left out; every key in the report is one of the listed ones (walks the whole JSON); no suppressed errors.

### Task 3: sending, and the switch

**Files:** `app/usage/{Counts,UsageStats,CrashReports,PhoneFacts,Post}.kt`; `BookWorms.kt`, `AppModel.kt`, `Backend.kt` (`Session.SignedIn.since`), `SupabaseDoor.kt`, `build.gradle.kts`; tests `app/usage/{UsageStatsTest,CrashReportsTest}.kt`.

**Produces:**
- `interface Counts { val screen: Screen; fun on(screen: Screen); fun count(signal: Signal?) }`, `NoCounts`, `LocalCounts`.
- `UsageStats(store, post, scope, facts, now): Counts` with `entered(userId, since)`, `left()`, `switched(on: Boolean)`.
- `CrashReports(folder, store, post, facts, environment)` with `start()`, `onScreen(screen)`, `fault(type, code)`, `switched(on)`, and the handler that writes and hands on.

- [ ] Counts wait until this account's switch is known; off drops them; on sends them in one request. Offline keeps the last 20; leaving or another person drops them.
- [ ] A crash writes one file and hands the error to the handler that was there; opening sends what's there and deletes each after any answer; a file that can't be read goes; ten at most are kept; off deletes the folder.
- [ ] From Android 11 on, what ended the app last time: a crash in native code, no answer (ANR), or closed for memory while on screen. Once each; the screen and layout come from `setProcessStateSummary`.
- [ ] Faults: a `PostgrestRestException`'s code, any other refusal but sign-in's, an answer that can't be read. Once per screen until the app is opened again, 20 at most. Not offline, not `BackendError`s with words for the reader.

### Task 4: what is counted, and the switch in Settings

**Files:** `MainScreen.kt`, new `app/usage/Counting.kt` (`CountScreen`, `CountEmpty`, `screenOf(OpenedPage)`), `SignInScreen`, `WelcomeScreen/Model`, `HelpCards.kt`, `SettingsModel.kt`, `Adding.kt`, `BookActions.kt`, `LogSheet.kt`, `GetACopyCard.kt`, `SearchScreen.kt`, `FillShelf.kt`, `WhatsNewSheet.kt`, `Parts.kt`, `AccountModel.kt`; tests beside each.

- [ ] `screenOf` is an exhaustive `when`; pages the iPhone doesn't count give null and keep the name before. A sheet with a name of its own gives it back when it closes. A page counts when it's on screen, also when the app comes back.
- [ ] A new book counts once, not a move, not an import; a series once. A log counts after it's saved, with how and where from; the timer's as timer.
- [ ] `Problem` counts an error shown, with the screen. Discover's "where these come from" isn't one.
- [ ] A search that found nothing counts after two seconds, once a visit.
- [ ] The switch: `Setting.Stats("share_usage_stats", …)`, the iPhone's label and words ("the website and the app"); obeyed as it's flipped, back when it can't be saved.

### Task 5: what we say about it

**Files:** `src/app/privacy/page.tsx`, `src/app/support/page.tsx`, `docs/ux-process.md`, `docs/architecture.md`, `android/README.md`, AGENTS.md line on crash reports, new `docs/google-play.md`, `app-features.ts` (`usage-choice` → `android: true`), Sentry project `bookworms-android`.

- [ ] Privacy page: today's date; Android's app named in what's kept, in usage stats, in crash reports, in what a crash report says and in deleting the account. Nothing said that isn't so yet (no Google alerts).
- [ ] `docs/google-play.md`: Google Play's data form, question by question, with the answer and where it's from.
- [ ] Support page: deleting your account in the Android app and without any app.
- [ ] Tests, full check, pictures of Settings, one fresh review, pull request.

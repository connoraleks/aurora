# Android: What's new, and "a newer version is out" — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (inline). Steps use `- [ ]`.

**Goal:** After an update Android tells once what's new, keeps the whole list in Settings, and says when a newer version is out or when this one is too old.

**Architecture:** The website keeps the only list of news and the only version numbers. It answers Android with what Android has. Which news to show is a shared rule, replayed from the website's cases. Two small models (`NewsModel`, `UpdateModel`) live with the account; what this phone has seen is kept apart from the account's copies, because signing out empties those.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 1). iPhone: `ios/Aurora/WhatsNew/WhatsNew.swift`, `ios/Aurora/App/AppUpdate.swift`.

## Global Constraints

- Words are the iPhone's, in US English. Colors from the theme, 48 dp targets, text grows. ✕ closes, back arrow goes back.
- An entry shows on Android only when every feature it names is `android: true`. An entry that names none never does.
- Until there is an Android release the website's answer has no newest version, and the app says nothing.
- No change in `ios/`, `.github/scripts` or `.github/workflows/ios.yml`. The iPhone's and the website's answers stay as they are.
- A button to a place Android doesn't have yet is left out.

## Rulings

- "Seen" and "Not now" are kept for the phone, not the account, as on the iPhone. They say nothing about a person.
- The sheet waits until nothing else is open over the page and no keyboard is up. The iPhone's shows regardless.
- An entry counts as new on Android by the same `liveAt`. A feature that came to Android later than its entry is in the list but may not pop up. After Android is public both get it at once.
- A build from a computer has no source date: all news count as in it, and it never hears of a newer version (as on the iPhone).
- Dates are the website's (UTC), so both say the same day.
- One place for the update link: the Google Play page. TestFlight has no Android twin, since Play updates testers in place.

## Review Focus

1. The phone turns, or Android closes the app, with the sheet open: it stays, or doesn't come twice.
2. No connection when the app opens: nothing shows, nothing is marked seen, and it's asked again next time.
3. An unknown icon, target or field from a newer website: a star, no button, never a crash.
4. A new account hears nothing about updates from before it joined.
5. "Not now" on 1.1 stays quiet for 1.1 and speaks for 1.2; the too-old page can be left.

---

### Task 1: The website's answers

**Files:** Create `src/domain/whats-new-android.ts` + test. Modify `src/app/api/v1/whats-new/route.ts`, `src/domain/app-update.ts` + test, `src/domain/whats-new/2026-12-29-one-search.ts` (add `search-people`), `src/domain/whats-new/2026-12-29d.ts` ("a friend reads most" adds `view-profile`), `src/domain/app-features.ts` header comment if it says how entries reach Android.

**Produces:** `releasesForAndroid(releases: WhatsNewRelease[], features = APP_FEATURES): WhatsNewRelease[]`; `GET whats-new?platform=android`; `AppVersionInfo.android: { version: string | null; oldest: string; url: string }`, constants `NEWEST_ANDROID_VERSION = null`, `OLDEST_ANDROID_VERSION = "0.1"`, `ANDROID_URL = "https://play.google.com/store/apps/details?id=live.bookworms.app"`.

- [ ] Tests: an entry whose features are all there shows; one with a missing feature, an unnamed one and a `platforms: ["web"]` one don't; a release with none left is gone; newest first. `versionInfoFrom(null, undefined).android` equals `{ version: null, oldest: "0.1", url }`; the `ios` part is unchanged. `NEWEST` is null or at least `OLDEST` (compareVersions).
- [ ] See them fail, write it, see them pass, eslint, tsc. Commit.

### Task 2: The shared rules

**Files:** Create `src/domain/shared-cases-news.ts`, `android/rules/.../News.kt`, `AppVersions.kt`, tests `NewsTest.kt`, `AppVersionsTest.kt`. Modify `src/domain/shared-cases.ts`, `shared-cases-find.ts` (`PLACES_HERE` + `whats-new`), `SearchMatch.kt`.

**Produces (Kotlin):**
- `@Serializable data class NewsItem(title, how, icon: String = "star", action: NewsAction? = null, headline: Boolean = false)`, `NewsAction(label, to)`, `NewsRelease(id, liveAt, items)`.
- `object News { SHOW_DAYS = 45; POPUP_ITEMS = 6; fun toShow(releases, seenId: String?, joinedAt: String?, builtAt: Instant?, now: Instant): List<NewsRelease>; fun first(total: Int): Int; fun order(items): List<NewsItem>; fun label(liveAt: String): String; fun update(releases): NewsUpdate?; fun byDay(releases): List<NewsDay>; fun inBuild(releases, builtAt, now) }`
- `NewsUpdate(id, label, items)` tells a highlight once even when two releases carry it. `NewsDay(id, label, items)`.
- `object AppVersions { fun compare(a, b): Int; data class Latest(version: String?, oldest: String?, url: String); fun newer(latest, installed: String?): String?; fun tooOld(latest, installed: String?): Boolean }`. `installed == null` (a computer's build) is never told.
- `SearchPlace.News("whats-new", "What's new", "updates changes")`.

- [ ] Cases: `news-to-show` (the website's own test situations: seen, joined, build, stale, order), `news-first` (1, 6, 7, 8, 9, 33), `news-order`, `news-label`, `version-compare`. `npm run -s cases`. Kotlin tests replay them; `update`, `byDay`, `newer`, `tooOld` have their own.
- [ ] Red, green, commit.

### Task 3: Asking and remembering

**Files:** Create `data/NewsBackend.kt`, `data/PhoneNotes.kt`, `data/SupabaseNews.kt`, `news/NewsModel.kt`, `news/UpdateModel.kt`; modify `Backend.kt`, `SupabaseBackend.kt`, `FakeBackend.kt`, `app/build.gradle.kts` (`SOURCE_DATE` from `AURORA_SOURCE_DATE`, seconds, "" on a computer), `BookWorms.kt`.

**Produces:** `NewsBackend { suspend fun news(): WhatsNew; suspend fun newestApp(): AppVersions.Latest }`, `WhatsNew(releases, joinedAt)`; `PhoneNotes(prefs)` with `seenNews: String?`, `closedUpdate: String?`; `Build(version: String?, builtAt: Instant?)`; `NewsModel(backend, phone, build, now)`: `update: StateFlow<NewsUpdate?>`, `list: StateFlow<NewsList>` (Loading, Failed, Days), `suspend fun look()` once, `fun shown()`, `fun close()`, `fun load()`; `UpdateModel(backend, phone, build, clock)`: `ready: StateFlow<AppVersions.Latest?>`, `closed`, `tooOld: StateFlow<Boolean>`, `suspend fun look()` at most every 30 minutes and again after a failure, `fun notNow()`, `fun later()`.

- [ ] Tests for each Review Focus line that lives here, plus the 30 minutes. Red, green, commit.

### Task 4: The screens

**Files:** Create `news/WhatsNewSheet.kt`, `news/WhatsNewPage.kt`, `news/UpdateNotice.kt` (card, row, too-old page), drawables for the ten icons that are missing; modify `Places.kt` (`NewsKey`), `MainScreen.kt`, `HomeScreen.kt`, `SettingsPage.kt`, `HelpCards.kt`, `SearchRows.kt`, `app-features.ts` (`whats-new`, `update-notice`), docs, `android/README.md` (how a release sets the date and the number), phone run.

- [ ] Sheet: "UPDATED DECEMBER 29, 2026", "What's new", "A few things worth trying in this update.", items (icon, name, how, "Open Library ›"), "Show N more", "Continue" stays at the foot. A button closes the sheet, then goes.
- [ ] Page from Settings and Search, by day. "Couldn't load what's new. Check your connection and try again." with Try again. Opening it marks the newest seen.
- [ ] Home: one line above the cards, the fuller card at large text. Settings > About: "Book Worms 1.1 is out", "Update". Too old: "Time to update Book Worms" over everything, with "Not now".
- [ ] Tests for each, pictures on phone, tablet, foldable and large text beside the iPhone's, phone run opens What's new from Settings.
- [ ] Full check, one fresh review, pull request.

# Android base Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An Android app you sign in to, that opens in your own theme with your books in it, built on shared rules that can't drift from the website and iPhone.

**Architecture:** A new `android/` Gradle project with two modules. `rules` is plain Kotlin: every shared rule, checked by replaying answers the website's own functions wrote to `shared/cases/`. `app` is Jetpack Compose over one `Backend` interface; a single file touches Supabase's library. Lists, colors and drawings are generated from the website's sources by Vitest file snapshots, as `ios/Shared/Reads.swift` is today.

**Tech Stack:** Kotlin 2.5.0, Android Gradle Plugin 9.5.3, Gradle 9.9.4, Compose BOM 2026.12.00, Navigation 3 1.2.2, supabase-kt 3.9.0 (`io.github.jan-tennert.supabase`), Ktor 3.6.3, Coil 3.7.0, kotlinx-serialization 1.13.0, Robolectric 4.18.1, Roborazzi 1.84.0, JUnit 4.13.2, Vitest (existing).

**Spec:** `docs/superpowers/specs/2026-12-28-android-base-design.md` (approved by Connor, 2026-12-28)

## Global Constraints

- Application id and namespace root: `live.bookworms.app`. `minSdk = 29`, `targetSdk = 36`. `compileSdk` is 37.1, because Compose 1.13 needs it.
- Nothing in `ios/`, no website page and no migration changes. Allowed outside `android/` and `shared/`: `src/domain`, `src/design`, `src/lib` (the files named below), `package.json`, `.github/workflows`, `AGENTS.md`, `docs`.
- No Android checks on Connor's Mac. Before `ANDROID_PUBLIC` is true, an Android failure never blocks a pull request that leaves `android/` alone.
- Authorization stays in the database. The app holds only the project's address and publishable key, from `AURORA_SUPABASE_URL` and `AURORA_SUPABASE_KEY` (environment or Gradle property). The repository is public: never commit either.
- No book files are uploaded or stored by us. Nothing personal goes to a log.
- Words are the iPhone app's, in US English. Colors come from `Tokens` or the theme, never raw in a screen. Headings: Fraunces; text: the phone's font; icons: Material Symbols. No colors from the wallpaper.
- Everything tapped is at least 48 dp. Text scales with the phone's setting. Text contrast is 4.5:1, field edges 3:1.
- Anything Android could do that iPhone can't stays out. No usage stats or crash reports in this stage: they need the privacy policy changed first.
- Maven Central through `https://maven-central.storage-download.googleapis.com/maven2/` (the direct address often answers 429 in the cloud), Google's repository second.

## Review Focus

1. **The app is closed while the browser is open for Google or Apple.** Coming back still finishes the sign-in, or lands on sign-in with a reason, never a blank screen. (Task 7)
2. **Two accounts on one phone.** The second never sees the first one's books, theme or tab, not even for a frame. (Tasks 8, 10, 11)
3. **A slow answer that arrives after you signed out, or after a newer load.** It is dropped. (Task 11)
4. **A book with odd data:** no cover, no author, no percent, a 300-character title, a status this version doesn't know. It shows, or is left out, without taking the Library down. (Task 11)
5. **Largest text on a small phone with the keyboard up.** The field and its button can still be reached on every sign-in step. (Tasks 7, 9)

## Files

```
shared/cases/*.json                      answers from the website's functions (generated)
src/domain/shared-cases.ts               the example inputs, and which function answers them
src/domain/shared-cases.test.ts          writes and checks shared/cases (npm run cases)
src/domain/app-features.ts (+ .test.ts)  the list of features
src/design/tokens.ts                     gains washed and high-contrast colors
src/design/android-tokens.test.ts        writes and checks Tokens.kt and profile-pictures.json (npm run tokens)
.github/workflows/android.yml            build, tests, pictures; the phone run

android/rules/src/main/kotlin/live/bookworms/rules/
  Reads.kt, Tokens.kt                    generated
  Percent.kt Words.kt Days.kt Bookcase.kt Usernames.kt SignInWords.kt StarterPicture.kt
  ColorMath.kt PageTheme.kt AppTheme.kt
android/app/src/main/kotlin/live/bookworms/app/
  BookWormsApp.kt MainActivity.kt        start, deep link back from the browser, phase
  data/   Backend.kt Rows.kt SupabaseBackend.kt SavedCopies.kt
  auth/   SealedSession.kt AuthModel.kt SignInScreen.kt SetPasswordSheet.kt WelcomeModel.kt WelcomeScreen.kt
  design/ AppThemeStore.kt Theme.kt Backdrop.kt Parts.kt BookCover.kt PictureView.kt
  shell/  Places.kt MainScreen.kt ComingPage.kt
  library/ ShelfModel.kt LibraryScreen.kt
android/app/src/test/…                   unit and picture tests; pictures in src/test/pictures
android/app/src/androidTest/…            the click-through on a simulated phone
```

## Order and delivery

- **Pull request 1:** Tasks 1 to 5, no screens. `android-trial/` and its workflow are deleted in its first commit.
- **Gate:** Connor says yes to the pictures of sign-in, Home and Library beside the iPhone's. Tasks 6 to 12 don't start before that. What he changes is written into the spec first.
- **Pull request 2:** Tasks 6 to 12.

---

### Task 1: The project, its check, and the first shared rule

**Files:**
- Delete: `android-trial/`, `.github/workflows/android-trial.yml`
- Create: `android/settings.gradle.kts`, `android/build.gradle.kts`, `android/gradle/libs.versions.toml`, `android/gradle.properties`, the Gradle wrapper, `android/.gitignore`, `android/rules/build.gradle.kts`, `android/app/build.gradle.kts`, `android/app/src/main/AndroidManifest.xml`, `MainActivity.kt` (an empty page in the app's background color), `rules/Percent.kt`, `src/domain/shared-cases.ts`, `src/domain/shared-cases.test.ts`, `.github/workflows/android.yml`
- Modify: `package.json` (`"cases": "vitest run --project unit src/domain/shared-cases.test.ts -u"`)
- Test: `android/rules/src/test/kotlin/live/bookworms/rules/Cases.kt`, `PercentTest.kt`

**Interfaces:**
- Produces: `SHARED_CASES: Record<string, { from: string; cases: { in: unknown; out: unknown }[] }>`; file format `{"from": "src/domain/progress.ts", "cases": [{"in": …, "out": …}]}`; Kotlin `inline fun <reified I, reified O> replay(name: String, answer: (I) -> O)`, which fails naming each input that differs; `object Percent { fun whole(place: Double): Int; fun text(place: Double): String; fun reach(place: Double): Int; fun amount(amount: Double): Int }`.

- [ ] **Step 1:** Delete the trial. Set the project up with the versions above; `rules` applies only `org.jetbrains.kotlin.jvm`, so an Android import there can't compile. Toolchain 21, bytecode 17. `./gradlew :app:assembleDebug` succeeds and `:app` shows `BuildConfig.SUPABASE_URL` empty when neither setting is given.
- [ ] **Step 2:** Write `shared-cases.test.ts`. For each entry it runs the website's function over the inputs and compares with `toMatchFileSnapshot("../../shared/cases/<name>.json")`. First entry, `percent`: the nine values of `SAMPLES` in `percent.test.ts` plus `99.999`, each answered by `{ whole, text, reach, amount }`. A second test fails when `shared/cases/` holds a file no entry makes.
- [ ] **Step 3:** Run `npx vitest run --project unit src/domain/shared-cases.test.ts`. Expected: FAIL, no snapshot file (in CI mode). Run `npm run cases`. Expected: `shared/cases/percent.json` with ten cases, `99.6` answered `99`, `"99%"`, `100`, `100`.
- [ ] **Step 4:** Write `PercentTest`:

```kotlin
@Test fun `rounds as the website does`() = replay<Double, Answer>("percent") { Answer(Percent.whole(it), Percent.text(it), Percent.reach(it), Percent.amount(it)) }
@Test fun `a number that isn't one is nothing`() = assertEquals(0, Percent.whole(Double.NaN))
```

- [ ] **Step 5:** `./gradlew :rules:test` fails to compile, then passes once `Percent` is written.
- [ ] **Step 6:** Write `android.yml`: on pull requests and pushes to `main` that touch `android/**`, `shared/cases/**`, `src/design/tokens.ts`, `src/lib/reads.ts`, `src/domain/app-features.ts` or the workflow. Ubuntu, Java 21, `gradle/actions/setup-gradle@v4`, then `./gradlew :rules:test :app:testDebugUnitTest :app:assembleDebug`. The last step decides: a failure fails the job when the change touches `android/` or `ANDROID_PUBLIC` is true; otherwise it prints `::warning::Android has to catch up: …` and the job ends green. Upload the APK as an artifact.
- [ ] **Step 7:** Prove both ends on the branch: a wrong value in `shared/cases/percent.json` alone gives a green job with the warning, and the same with a change in `android/` gives a red one. Take the proof commits out again.
- [ ] **Step 8:** Commit: `Android: the project, its check and the first shared rule`.

### Task 2: The other shared rules

**Files:**
- Modify: `src/domain/shared-cases.ts`
- Create: `Words.kt`, `Days.kt`, `Bookcase.kt`, `Usernames.kt`, `SignInWords.kt`, `StarterPicture.kt` in `rules`, and a test for each
- Create: `src/domain/android-words.test.ts`

**Interfaces:**
- Consumes: `replay`, `SHARED_CASES`.
- Produces:
  - `Words.formatCount(Int)`, `counted(n: Int, one: String, many: String = one + "s")`, `firstName`, `possessive`, `listed(items, word = "and")`, `listedShort(items, rest = "more")`: all return `String`
  - `Days.dayKey(instant: String, zone: String): String`, `addDays(day: String, days: Int): String`, `daysBetween(a: String, b: String): Int`, `weekday(day: String): Int`, `shortDay(day: String): String`
  - `Bookcase.byStatus(books: List<ShelfBook>): List<ShelfSection>` with `data class ShelfBook(id, status, updatedAt, finishedOn: String?)` and `data class ShelfSection(key: String, title: String, ids: List<String>)`; `Bookcase.secondLine(status: String, percent: Double, rating: Int?, author: String?): SecondLine` (`Stars(rating)`, `Progress(percent)`, `Text(text)`)
  - `Usernames.problem(name: String, username: String): String?`, `Usernames.HINT`, `Usernames.looksLikeEmailName(name: String, email: String?): Boolean`
  - `SignInWords.isValidEmail(String): Boolean`, `SignInWords.message(status: Int?, code: String, text: String, action: Action): String`, `enum Action { SendCode, VerifyCode, Password, Other }`
  - `HeardFrom` enum with `key` and `label`; `StarterPicture.of(userId: String): ReadyPicture(picture: String, color: String)`

- [ ] **Step 1:** Add the cases, answered by the website's functions:

| Case file | Function | Inputs that must be there |
| --- | --- | --- |
| `words` | `src/domain/words.ts` | 0, 1, 1234; "Ana de la Cruz", " Ana ", ""; "James"; lists of 0 to 5 with both endings |
| `days` | `src/domain/days.ts` | `2026-12-24T03:30:00Z` in `America/New_York` (the 23rd) and `Asia/Tokyo`; both US clock changes; Feb 28 and 29 of 2028; across a year |
| `library` | `arrangedSections(…, { by: "status", order: "recent", stackSeries: false })`, ids and titles only | all four statuses; Read books with and without a date; an empty library; one status only |
| `shelf-label` | `bookShelfLabel` | reading at 0, 41.2, 99.6; read with 7 stars, with none, with no author |
| `usernames` | `usernameSchema`, `displayNameSchema` (allowed or not) | "ab", 3, 24 and 25 letters, "Ana_1", "ana-1", "é", spaces around; names of 0, 60 and 61 letters |
| `emails` | `emailSchema` (allowed or not) | plain, plus sign, two dots, no ending, a space, "a@b" |
| `sign-in-words` | `authErrorMessage` | every branch: no status, 429, `over_email_send_rate_limit`, both bad-email codes, 500 for each action, 400 for each action |
| `starter-picture` | `starterPicture` | eight ids, one in capitals |

- [ ] **Step 2:** `npm run cases`; write one `replay` test per file; run `./gradlew :rules:test`. Expected: compile failure.
- [ ] **Step 3:** Write the six files until it passes. `Usernames.problem` answers in the iPhone's words (`WelcomeRules`), in its order: "Add a name.", "Keep your name under 60 characters.", "Use 3 to 24 lowercase letters, numbers or underscores for your username."
- [ ] **Step 4:** Write `android-words.test.ts`: every string in the Kotlin `SignInWords`, `Usernames` and `HeardFrom` equals its twin in `ios/Aurora/Auth/SignInErrors.swift`, `WelcomeView.swift` and `HeardFrom.swift`, and `HeardFrom`'s keys keep the order of `HEARD_FROM`. Run it: PASS. Change one letter: FAIL. Put it back.
- [ ] **Step 5:** Commit: `Android: words, days, shelves, names and sign-in rules, checked against the website's`.

### Task 3: Colors and themes

**Files:**
- Modify: `src/design/tokens.ts`, `src/design/contrast.test.ts`, `src/domain/shared-cases.ts`, `package.json` (`"tokens": "vitest run --project unit src/design/android-tokens.test.ts -u"`)
- Create: `src/design/android-tokens.test.ts`; `Tokens.kt` (generated), `ColorMath.kt`, `PageTheme.kt`, `AppTheme.kt` in `rules`; generated `android/app/src/main/res/raw/profile_pictures.json` (from `PROFILE_PICTURE_ART` and `PICTURE_PAINTS`)
- Test: `AppThemeTest.kt`, `ContrastTest.kt` in `rules`

**Interfaces:**
- Produces:
  - `tokens.color.washed.{light,dark}` = `surfaceSunken, fieldEdge, inkMuted, inkFaint, success, warning, danger, focus`; `tokens.color.highContrast.{light,dark}` = `line, lineStrong, fieldEdge, inkMuted, inkFaint`; `tokens.color.light.glow`
  - Kotlin `object Tokens { val night: Palette; val paper: Palette; val washedNight/washedPaper: WashedPalette; val highContrastNight/highContrastPaper: HighContrastPalette; … }`, each color a `Long` as 0xAARRGGBB
  - `data class PageTheme(backdrop, accent, font, accentColor, backdropColor, cards, cardColor)` with `PageTheme.parse(…raw strings…)`, which has `parseTheme`'s fallbacks
  - `object AppTheme` with the names and results of `src/domain/app-theme.ts`: `pageColors`, `pagePlain`, `cardFill`, `isWashed`, `textMode`, `textTones`, `resolveAccent`, `isCustomized`, `softColor`, `soft`; modes `enum Mode { Night, Paper }`, places `enum Place { Night, Paper, Page }`

- [ ] **Step 1:** In `contrast.test.ts`, extend "the three copies of the palette agree": `tokens.color.washed` equals the `--washed-*` values, `highContrast` the `prefers-contrast: more` values and `light.glow` `--glow-1` to `-3` of Paper in `globals.css`. Run: FAIL. Add the values to `tokens.ts`, copied from `globals.css` lines 224 to 238 and 735 to 758. PASS.
- [ ] **Step 2:** Write `android-tokens.test.ts` in the shape of `reads.test.ts`, with the same "Don't edit this file by hand" header. Run `npm run tokens`. `Tokens.night.ink == 0xFFF4EFE4`, and `0.05` of white is `0x0DFFFFFF`.
- [ ] **Step 3:** Add case file `app-theme`: for each of the seven presets, and these five of your own, in both modes: accent `#5b8def` alone; backdrop `#2f6f73`; backdrop `#808080` (the hardest middle gray) with accent `#808080`; backdrop `#ffff00` with cards `accent`; cards `custom` `#6b4a7a`. Answers: every function in the list above. Add `page-theme`: unknown words, Custom with no color, `RRGGBB` without the `#`.
- [ ] **Step 4:** Write `AppThemeTest` as replays. FAIL to compile. Port `color.ts` and the needed half of `app-theme.ts` line by line, leaving out the shelf-back functions (next stage). PASS.
- [ ] **Step 5:** Write `ContrastTest` over `Tokens`: ink, muted, faint, accent, success and danger reach 4.5:1 on page, card, raised and sunken in Night and Paper, also with high contrast; washed tones on every preset's page; field edges reach 3:1. PASS, and FAIL when `inkFaint` of Paper is lightened to `#7e766d`.
- [ ] **Step 6:** Commit: `Android: colors and themes made from the website's`.

### Task 4: What Android asks the database for

**Files:**
- Modify: `src/lib/reads.test.ts`, `src/lib/shared-reads.ts`, `src/lib/shared-reads.test.ts`
- Create: `Reads.kt` (generated)

**Interfaces:**
- Produces: `object Reads { const val MY_SHELF_COLUMNS = "…" … }`, same names as `reads.ts`; `notYetOnAndroid(iphone: Reads, android: Reads): { columns: string[]; functions: string[] }`.

- [ ] **Step 1:** In `reads.test.ts` add "Android's copy says what reads.ts says" with `toMatchFileSnapshot` on `Reads.kt`, and that every list can be written as a Kotlin string (no `$`, no `"`). FAIL; `npm run reads`; PASS.
- [ ] **Step 2:** Teach `readsOf` Kotlin: `from("table")`, `.select(Columns.raw(…))`, `rpc("name")`, and `const val` in its constants pattern. Test it on a six-line Kotlin sample in the test file: it finds `user_books.status` through `Reads.MY_SHELF_COLUMNS`, and `sign_in_method`.
- [ ] **Step 3:** Add "what the iPhone reads and Android doesn't yet": while `ANDROID_PUBLIC` is false it prints one line with the two counts, and passes. When true it fails with the names. Test both ways with made-up sets.
- [ ] **Step 4:** Commit: `Android: one list of what to ask the database for, and what is still missing`.

### Task 5: The list of features

**Files:**
- Create: `src/domain/app-features.ts`, `src/domain/app-features.test.ts`
- Modify: `src/domain/whats-new.ts` (type only: `feature?: string | readonly string[]`)

**Interfaces:**
- Produces:

```ts
export const ANDROID_PUBLIC = false;
export const FEATURE_STAGES = ["base", "books", "people", "reader", "comics", "sound", "surfaces", "release"] as const;
export interface AppFeature {
  id: string;            // "log-progress": lowercase, dashes, never changed later
  name: string;          // what a reader can do: "Log a page, a percent or a time"
  area: "Account" | "Home" | "Library" | "Books" | "Find books" | "Reader" | "Comics" | "Audiobooks" | "Friends" | "Clubs" | "Messages" | "Your page" | "Stats and goals" | "Settings" | "Outside the app";
  stage: FeatureStage;
  android: boolean;
  instead?: string;      // Android's closest match, where it can't do the same
  screens?: readonly ScreenName[];
}
export const APP_FEATURES: readonly AppFeature[];
export const WEBSITE_ONLY_SCREENS: readonly ScreenName[];
```

- [ ] **Step 1:** Write the tests: ids are unique; each of `SCREENS` belongs to a feature or to `WEBSITE_ONLY_SCREENS`, not both; every What's new release with an id after `2026-12-28z` names existing features in each item that is on iPhone; a stage is all or nothing: a feature is `android: true` only when every feature of the stages before its own is; with `ANDROID_PUBLIC` true, any `android: false` fails and is named. FAIL.
- [ ] **Step 2:** Fill the list in from the code, area by area: each folder in `ios/Aurora`, every menu (`BookMenu`, `StackMenu`, `KeepsakeMenu`, the reader's), each row in `Settings`, the widgets, Shortcuts, share and Live Activity targets, then all 57 What's new releases. One line for one thing a person would say they can do. Every What's new item for iPhone must be findable in the list: go through them one at a time and add what's missing.
- [ ] **Step 3:** Set `instead` for what the plan document already settled (iCloud library, Lock Screen widgets, Live Activity, Apple Intelligence recaps, Shortcuts). Where the answer is open (club lending, Listening, recaps on older phones) write "Open: decided in its stage".
- [ ] **Step 4:** PASS. Commit: `The list of everything the iPhone app does`.
- [ ] **Step 5:** Open pull request 1.

**GATE: Connor's yes to the pictures.**

### Task 6: The backend, and a sign-in that stays safe

**Files:**
- Create: `data/Backend.kt`, `data/Rows.kt`, `data/SupabaseBackend.kt`, `auth/SealedSession.kt`, `data/SavedCopies.kt`, `src/debug/res/xml/network_security_config.xml` (plain http to `10.0.2.2` only, debug builds only)
- Test: `SupabaseBackendTest.kt` (Ktor `MockEngine`), `SealedSessionTest.kt`, `SavedCopiesTest.kt`, `FakeBackend.kt`

**Interfaces:**
- Produces:

```kotlin
interface Backend {
    val session: StateFlow<Session>                          // Loading, SignedOut(ended: Boolean), SignedIn(userId, email, hasPassword)
    suspend fun signInMethod(email: String): SignInMethod    // Password, Code
    suspend fun signIn(email: String, password: String)
    suspend fun sendCode(email: String)
    suspend fun verify(email: String, code: String)
    suspend fun setPassword(password: String)
    suspend fun providers(): Providers                       // apple, google
    suspend fun openProvider(provider: Provider)             // browser; returns by aurora://auth-callback
    suspend fun returned(link: Uri)
    suspend fun signOut()
    suspend fun isOnboarded(): Boolean
    suspend fun me(): Me?                                    // displayName, username, avatarUrl
    suspend fun completeProfile(username: String, displayName: String)   // throws UsernameTaken on 23505
    suspend fun saveHeardFrom(answer: HeardFrom)
    suspend fun setAvatar(name: String, png: ByteArray)
    suspend fun library(): List<ShelfRow>
    suspend fun look(): Look                                 // theme, backdropStyle, backdropIntensity
    suspend fun pageTheme(): SavedTheme?                     // PageTheme, appWide
    suspend fun glowBooks(userId: String): List<GlowBook>    // theme book, then Top 8, from rpc profile_space
}
class BackendError(val status: Int?, val code: String, message: String) : Exception(message)
class SavedCopies(root: File) { fun <T> read(userId: String, name: String, s: KSerializer<T>): T?; fun <T> write(…); fun clear() }
```

- [ ] **Step 1:** `SealedSessionTest`: what is written to disk doesn't contain the refresh token; it reads back the same; a file changed by one byte, or a key the phone no longer has, reads as signed out and deletes the file, without a crash. Implement `SealedSession : SessionManager` with AES-GCM under an Android Keystore key, in `noBackupFilesDir`.
- [ ] **Step 2:** `SavedCopiesTest`: one user's copy is never given for another id; a broken file reads as null; `clear()` leaves no file. Kept in `noBackupFilesDir` too, one folder for each user, written to a temporary file and renamed.
- [ ] **Step 3:** `SupabaseBackendTest` with recorded answers: `library()` asks `user_books` for `Reads.MY_SHELF_COLUMNS` with `book:books(Reads.SHELF_BOOK_COLUMNS)`, `user_id=eq.<me>`, newest `updated_at` first; the copy's own cover wins over the book's; a row with an unknown status or a missing optional is kept or skipped alone, never failing the list; 23505 becomes `UsernameTaken`; no network becomes `BackendError(null, …)`; a refresh answered 400 becomes `SignedOut(ended = true)`, and a refresh with no network stays `SignedIn`.
- [ ] **Step 4:** Implement. PKCE, scheme `aurora`, host `auth-callback`, custom tab. `setAvatar` uploads to `avatars/<user id>/<name>`, points `profiles.avatar_url` at it and removes older files, as `AccountAPI.setAvatar` does.
- [ ] **Step 5:** Commit: `Android: talking to Supabase in one place, with the sign-in kept encrypted`.

### Task 7: Sign in

**Files:**
- Create: `auth/AuthModel.kt`, `auth/SignInScreen.kt`, `auth/SetPasswordSheet.kt`, `design/Theme.kt` and `design/Parts.kt` (`PillButton`, `GlassField`, `GlassPanel`, `Wordmark`), `design/Backdrop.kt` (the app's own glow only); Fraunces in `res/font` with its license in `android/THIRD-PARTY.md`
- Test: `AuthModelTest.kt`, `SignInScreenTest.kt`, `SignInPictures.kt`, `ProviderReturnTest.kt`

**Interfaces:**
- Consumes: `Backend`, `SignInWords`, `Tokens`.
- Produces: `AuthModel(backend)` with `state: StateFlow<SignInState>` (`step: Email | Password(address) | Code(address)`, `working`, `error`, `providers`, `offersPassword`, `reason`); `@Composable BookWormsTheme(look: Look, theme: PageTheme?, content)`; `Theme.colors`, `Theme.display(size)`; `Modifier.page()`; `picture(name) { … }`, the picture-test helper: Night and Paper, text at 1.0 and 2.0, at 411x891, 600x960, 841x701 and 1280x800 dp.

- [ ] **Step 1:** `AuthModelTest`: an address is trimmed and lowercased; a bad one says "Enter a valid email address." and asks nothing; the lookup failing once is tried again; failing twice says "Couldn't check that email. Try again in a moment." and sends no code; a password account gets the password step; others are sent a code; six digits send themselves, once; a wrong code empties the box; a wrong password empties it and keeps the step; after a code, an account without a password is offered one and one with a password isn't; "Not now" isn't asked again for that sign-in; a second tap while working does nothing.
- [ ] **Step 2:** Implement `AuthModel`. PASS.
- [ ] **Step 3:** `ProviderReturnTest`: a pretend answer (`aurora://auth-callback?code=abc` into `MainActivity`, `MockEngine` for the exchange) signs in; the same after the activity and process were made again (the verifier is on disk); `?error=access_denied` returns to sign-in saying "Sign-in was canceled."; a link while already signed in is ignored.
- [ ] **Step 4:** `SignInScreenTest` and the screen, with `SignInView`'s words, order and fields: autofill (`EmailAddress`, `Password`, `NewPassword`, `SmsOtpCode`), email and number keyboards, links to `/terms` and `/privacy`, Google and Apple only when `providers` says so. At 2.0 text on 360x640 dp with a 300 dp keyboard, the field and its button can both be scrolled into view on each step. Errors are announced (`liveRegion`). `reason` shows "You were signed out. Sign in again to go on." after `SignedOut(ended = true)`.
- [ ] **Step 5:** Record pictures (`./gradlew :app:recordRoborazziDebug`), look at each one beside the approved mock-up, commit them in `src/test/pictures`. Add `:app:verifyRoborazziDebug` to `android.yml`, and the difference pictures to its artifacts.
- [ ] **Step 6:** Commit: `Android: sign in`.

### Task 8: Your theme

**Files:**
- Create: `design/AppThemeStore.kt`, `design/BookCover.kt`
- Modify: `design/Theme.kt`, `design/Backdrop.kt`
- Test: `AppThemeStoreTest.kt`, `BookCoverTest.kt`, `ThemePictures.kt`

**Interfaces:**
- Consumes: `AppTheme`, `SavedCopies`, `Backend.look/pageTheme/glowBooks`.
- Produces: `class AppThemeStore(backend, copies)` with `shown: StateFlow<Shown>` (`look`, `theme?`, `glow: List<GlowBook>`), `restore(userId)`, `suspend refresh(userId)`, `clear()`; `@Composable BookCover(title: String, author: String?, url: String?, modifier: Modifier)`; `coverTone(title: String): Pair<Color, Color>`.

- [ ] **Step 1:** `AppThemeStoreTest`: `restore` gives the saved look before any request; a theme not app-wide shows the app's own; a failed refresh keeps what was there; `restore` of another user shows nothing of the first; an answer that lands after `clear()` is dropped; no saved look means Night, 100, "cover".
- [ ] **Step 2:** Implement, and let `BookWormsTheme` fill every color from `AppTheme`, high contrast from `UiModeManager.contrast` (Android 14 and later) and the headings' font from `PageFont`: Fraunces, the phone's sans, Nunito for rounded, the phone's monospace. The page is drawn by `Backdrop`: wash, top cover glow, bottom glow of three (six from 640 dp), at `ShelfGlow`'s and `CoverGlow`'s strengths. Below Android 12, which has no blur, the covers are drawn scaled down to 24 px and up again.
- [ ] **Step 3:** `BookCoverTest`: 2:3 always; a wide scan shows its right side; square art is shown whole over its own blur; no address, or one that fails, gives the title on `coverTone`, whose hue for "Piranesi" is the iPhone's (`CoverArt.tone`: `h = (h * 31 + scalar) & 0xFFFF`, then `% 360`).
- [ ] **Step 4:** Pictures of one sample page in the app's own look, Rainy window, and backdrop `#808080`. Commit: `Android: your theme and covers`.

### Task 9: Set up your profile

**Files:**
- Create: `auth/WelcomeModel.kt`, `auth/WelcomeScreen.kt`, `design/PictureView.kt`
- Test: `WelcomeModelTest.kt`, `WelcomeScreenTest.kt`, `WelcomePictures.kt`

**Interfaces:**
- Consumes: `Usernames`, `HeardFrom`, `StarterPicture`, `Backend`, `picture`.
- Produces: `WelcomeModel(backend, userId, email)`; `@Composable PictureView(picture: ReadyPicture, modifier)`; `PictureFile.png(picture: ReadyPicture): ByteArray` (512 px).

- [ ] **Step 1:** `WelcomeModelTest`: a name copied from the address starts empty; each `problem` shows and saves nothing; a taken username says the iPhone's words (`AccountError.usernameTaken`) and keeps what was typed; the picture or the answer failing doesn't hold anyone up; the starter is saved as `ready-<picture>-<color>-<time>.png` only when there is no picture yet; tapping the chosen answer again clears it.
- [ ] **Step 2:** Implement model and screen with `WelcomeView`'s words and order, without "Change picture" (it comes with profiles). Sign out is at the foot. The keyboard check of Task 7 Step 4 holds here too.
- [ ] **Step 3:** Pictures; one of all twelve drawings, looked at beside the iPhone's. Commit: `Android: set up your profile`.

### Task 10: Moving around

**Files:**
- Create: `shell/Places.kt`, `shell/MainScreen.kt`, `shell/ComingPage.kt`, `BookWormsApp.kt`
- Modify: `MainActivity.kt`
- Test: `PlacesTest.kt`, `MainScreenTest.kt`, `PhaseTest.kt`, `ShellPictures.kt`

**Interfaces:**
- Produces: `enum class Tab { Home, Library, Social, You, Search }`; `class Places` with `tab`, `stack(tab): SnapshotStateList<NavKey>`, `select(tab)`, `back(): Boolean`, a `Saver`, and `restore(owner)`/`forget()`; `@Composable ComingPage(title: String, line: String)`.

- [ ] **Step 1:** `PlacesTest`: each tab keeps its own pages; tapping the open tab goes to its first page; Back closes the top page, then goes to Home, then leaves the app; the tab comes back for the same account after the process ended, not for another account or after signing out.
- [ ] **Step 2:** `PhaseTest`: while the session loads the launch color holds and no sign-in flashes; signed in and not set up shows Welcome; when `isOnboarded` can't be asked, the app opens (as on iPhone) and asks again next time; `SignedOut` clears saved copies, theme and places before the sign-in screen draws; signing out with no connection still does all of that.
- [ ] **Step 3:** Implement. Below 600 dp: a bar with four tabs and Search as its own round button at the end; from 600 dp a rail at the side. Edge to edge, predictive Back. The five pages have a heading; four of them use `ComingPage`:
  - Home: "What you're reading, your streak and your friends' news will be here."
  - Social: "Your friends, clubs and messages will be here."
  - Search: "Finding books, people and clubs will be here."
  - You: "Your page will be here.", with your name, picture and **Sign out**, which asks "Sign out of Book Worms?" first.
- [ ] **Step 4:** TalkBack: tabs say "Home, tab, 1 of 4, selected"; every target is at least 48 dp (a test walks the tree and measures). Pictures at all four sizes. Commit: `Android: tabs, Back and signing out`.

### Task 11: Your books

**Files:**
- Create: `library/ShelfModel.kt`, `library/LibraryScreen.kt`
- Test: `ShelfModelTest.kt`, `LibraryScreenTest.kt`, `LibraryPictures.kt`

**Interfaces:**
- Consumes: `Backend.library`, `SavedCopies`, `Bookcase`, `Percent`, `BookCover`.
- Produces: `ShelfModel(backend, copies, userId)` with `state: StateFlow<ShelfState>`: `Loading`, `Books(sections, count, old: Boolean)`, `Empty`, `Failed(firstTime: Boolean)`; `suspend load(force: Boolean = false)`.

- [ ] **Step 1:** `ShelfModelTest`: the saved copy shows first, then the fresh one; with no connection and a copy, `Books(old = true)`; with none, `Failed(firstTime = true)`; a server error is `Failed`, never `Empty`; `Empty` only after an answer with no rows; an older load that ends last is dropped; an answer after sign-out writes nothing; two loads at once ask once; within 60 seconds it doesn't ask again unless forced.
- [ ] **Step 2:** `LibraryScreenTest`: sections are headed "Reading now", "Read", "Want to read", "Didn't finish" with `countLabel`; reading books show `Percent.text`; a rated book its stars; a 300-character title, no author and no percent draw without pushing the grid; covers say "Piranesi by Susanna Clarke, 41%" to TalkBack and offer no tap. Old copy: "These may be out of date. You're not connected." Failed: "Couldn't load your library." with "Try again". First start: "You're not connected. Connect to see your books." with "Try again". Empty: "Your library is empty." and "Books you add on the website or iPhone app show up here."
- [ ] **Step 3:** Implement as a lazy grid, pull down to refresh, 1,000 books scroll without a dropped section. Pictures with twelve made-up books. Commit: `Android: your books`.

### Task 12: Clicked through on a simulated phone, and written down

**Files:**
- Create: `android/app/src/androidTest/kotlin/live/bookworms/app/MainPathTest.kt`, `android/phone-test.sh`, `android/README.md`
- Modify: `.github/workflows/android.yml`, `AGENTS.md`, `docs/architecture.md`, `docs/sign-in.md`, `src/domain/app-features.ts`

- [ ] **Step 1:** `phone-test.sh` starts the local Supabase as `e2e/run.sh` does, makes one account that has books in all four statuses and a Rainy window theme (as `makeReader` in `e2e/readers.ts`), and runs the tests with the local address and keys as arguments.
- [ ] **Step 2:** `MainPathTest`: **a new reader** gets the code from Mailpit, sets a password, sets up a profile, sees Home, opens Library ("Your library is empty."), signs out. **An existing one** signs in with a password, sees four sections with the right percents and the theme's page color, goes through all tabs and Back, is closed and reopened on Library, turns the network off and still sees the books with the line about it, signs out, and nothing of theirs is left in the app's files.
- [ ] **Step 3:** A second job, `phone`, in `android.yml`: Ubuntu with KVM, Android 16 (`system-images;android-36;google_apis;x86_64`), `ANDROID_AVD_HOME: /home/runner/avd`, fail at once when the emulator doesn't start, 25 minutes at most, pictures and logs kept on failure. Green twice in a row before it counts.
- [ ] **Step 4:** Documents. `AGENTS.md`: a feature gets a line in `app-features.ts`; after `reads.ts`, `tokens.ts` or a shared rule run `npm run reads`, `tokens` or `cases`; "iPhone and website together" now also says what to do about Android before and after it is public. `architecture.md`: the Android part. `sign-in.md`: an Android column, and that Android's Apple button stops with the website's when the six-month key lapses. `android/README.md`: building, tests, pictures, the phone run.
- [ ] **Step 5:** Set `android: true` for the base's features. Run the whole website suite and all Android checks. Put the pictures beside the iPhone's for Connor. Open pull request 2.
- [ ] **Step 6:** Before "done": a person with an Android phone signs in once with Google and once with Apple.

## Execution

One session does the tasks in order, test first, because each screen leans on names from the task before it; one fresh reviewer reads each pull request before it is handed over.

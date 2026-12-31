# Android: Settings and your account (part 1a) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A gear on every tab opens Settings on Android, where you change your profile, privacy, reading choices, finish moment, icon size and password, take your data with you, write to us, read the credits, and delete your account.

**Architecture:** `SettingsModel` holds what's on your account (`user_settings`) and saves each choice by itself, one column at a time, shown at once and put back when it wasn't saved. `ProfileModel` holds what you type about yourself. Settings is a page like any other (`SettingsKey`), made of cards, one per section of the iPhone's. Everything asked of the service is in one new area, `AccountBackend`.

**Tech Stack:** Kotlin, Jetpack Compose, supabase-kt, Robolectric and Roborazzi, UiAutomator, one Postgres migration.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 1). The iPhone app is the second authority: `ios/Aurora/Settings/*.swift`, `ios/Aurora/Services/AccountAPI.swift`, `ios/Aurora/Design/IconMetrics.swift`.

Part 1 is two pull requests. This is the first. **1b**: theme and colors, What's new, the notice about a newer version, usage stats and crash reports.

## Global Constraints

- No changes to the iPhone app or the website's pages, except that the operators' inbox says "Android" for a note that came from there. The only database change is one new migration that lets `feedback.platform` be `android`. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- `minSdk` 29. Colors from `Theme`/`Tokens`. Touch targets 48 dp, text 4.5:1, text grows with the phone.
- Words are the iPhone app's, in US English, with "phone" for "iPhone" where it means this device. ✕ closes a sheet, a back arrow only goes back.
- Nothing looks saved until the database said yes or is visibly put back. Double taps do nothing. After a lost answer, reload before trying again.
- No dead rows. Left out until their part: theme and colors, What's new, usage stats (1b), logging from Audible by screenshot (2), Make it yours, public page, the picture (3), league (6), notifications (7), and with the reader: syncing marks, places. Widgets, the app's icon and Home's "Listening to…" come with Android's own surfaces.
- Each choice saves only its own column, so a phone that hasn't heard of a change made elsewhere never undoes it.
- Nothing personal in a log. The repository is public.

## Review Focus

- A choice is changed twice quickly, or on a bad connection: the last one stands on the account and on the screen.
- A new username is typed and the page is left, the phone turns, or Android closes the app: nothing is lost without a question, and a half-typed username is never saved.
- Deleting: a wrong username, no connection halfway, a second tap, and an answer that was lost after the account was gone.
- Settings opened without a connection, first time and later: never defaults shown as if they were yours.
- The largest text on a small phone, and TalkBack: every question reads with its answer.

---

### Task 1: The choices, and the account at the database

**Files:** Create `rules/.../AccountChoices.kt`, `src/domain/shared-cases-account.ts`, `app/.../data/AccountBackend.kt`, `app/.../data/SupabaseAccount.kt`; modify `src/domain/shared-cases.ts`, `Backend.kt`, `SupabaseBackend.kt`, tests' `FakeBackend.kt`; test `AccountChoicesTest.kt`, `SupabaseAccountTest.kt`.

**Produces:**
- Enums with `key: String?` and `label`, each with `of(key)` that falls back to the default: `UsualFormat` (Mix = null, Paper, Ebook, Audiobook), `ProgressUnit`, `WhoSees` (also `hint`, `audience`), `RequestsFrom`, `MessagesFrom`, `IconSize`, `ShelfAudience` (`library`, `private`, `link`; `label`, `hint`). `object FavoriteGenres { MOST = 12; SUGGESTED; of(typed: List<String>): List<String> }`.
- `@Serializable data class AccountSettings(iconSize, defaultFormat: String?, progressUnit, spoilerShield, shelfVisibility, friendRequestsFrom, messagesFrom, showReadingNow, weeklyPicks)`; `@Serializable data class Profile(username, displayName, bio: String?, avatarUrl, genres, filterProfanity)`.
- `interface AccountBackend { suspend fun profile(): Profile; suspend fun saveProfile(changes: ProfileChanges); suspend fun settings(): AccountSettings?; suspend fun saveSetting(column: String, value: JsonPrimitive); suspend fun saveFinishMoment(key: String); suspend fun myData(): ByteArray; suspend fun sendFeedback(words, screen, version, device); suspend fun joinedWithApple(): Boolean; suspend fun openReports(): Int?; suspend fun deleteAccount() }`. `ProfileChanges` has a nullable for each column; `bio = ""` clears it. `UsernameTaken` as at sign-up.

- [ ] **Step 1:** Cases `account-choices` (every list of `LABELS` with its keys, labels, hints and what an unknown key gives), `favorite-genres` (`parseGenres`: spaces, commas, another spelling, 33 characters, 13 genres). `SupabaseAccountTest` against the fake server: `settings()` is null when there's no row; `saveSetting` upserts only `user_id` and that column; `defaultFormat` null is sent as null; a profile sends only what changed; `23505` is `UsernameTaken`; deleting lists and empties `avatars/<me>` and `covers/<me>` first, goes on when that fails, then calls `delete_my_account`; `myData` asks `me/export`. Run `/tmp/g.sh :rules:test --tests '*AccountChoicesTest*'` and `/tmp/t.sh .SupabaseAccountTest`. Expected: doesn't compile.
- [ ] **Step 2:** Write them and the fake. Expected: PASS. Commit.

### Task 2: Changing a setting

**Files:** Create `app/.../settings/SettingsModel.kt`; test `SettingsModelTest.kt`; modify `MainScreen.kt` (made with the account, loaded when the app comes back).

**Produces:** `enum class Setting(val column: String)`; `class SettingsModel(backend, copies, userId, notes) : ViewModel` with `now: StateFlow<AccountSettings?>` (null until known), `state: StateFlow<Known>` (Asking, Known, OutOfDate(offline), Failed(offline)), `problem: StateFlow<Pair<Setting, String>?>`, `load()`, `set(setting: Setting, value: JsonPrimitive)`, `filterWords(on)`.

- Kept on the phone, so the page and the icon size open as they were. Null from the database means the defaults.
- A change shows at once and is kept over an older answer. One setting's changes go one after the other and those passed over aren't sent. A failure puts that setting back to what the account has and says "Couldn't save that. Check your connection and try again." (or "Try again." when online) under its section. A lost answer asks first.
- When the page is gone and a save fails, a note says "Couldn't save your settings. …".

- [ ] **Step 1:** Tests for each line, and two different settings where one fails. Expected: FAIL. **Step 2:** Write it. Expected: PASS. Commit.

### Task 3: The page, the gear and the simple sections

**Files:** Create `app/.../settings/SettingsPage.kt`, `SettingsRows.kt` (`PickRow(question, answer, choices)`: the question, the answer under it in the accent color, a menu), `SettingsGear.kt` (`LocalSettingsDoor: (() -> Unit)?`, `SettingsGear()`), `app/.../design/IconMetrics.kt` (`LocalLargeIcons`), drawable `gear.xml`; modify `Places.kt` (`SettingsKey`), `MainScreen.kt`, `HomeScreen.kt`, `LibraryHead.kt`, `SearchScreen.kt`, `ComingPage.kt`, `YouPage.kt`, `Tabs.kt`, `Rows.kt` (`RoundButton`), `log/LogForm.kt`, `rules/LogEntry.kt`; test `SettingsPageTest.kt`, `LogFormTest.kt`.

- Sections in the iPhone's order: Profile (4), Appearance (Icon size: Standard, Large. "Large icons make the round buttons and the tabs bigger, and the website's too."), Finishing a book (5), Reading, Privacy, Account (6), Help improve Book Worms (7), About (7).
- Reading: I usually read, Log progress in, Spoiler shield on new books, Filter strong language, Import from Goodreads and more. Privacy: Who can see my reading, Friend requests and club invites from, Who can message me, Show when I'm reading, Picked for you each week, with the iPhone's lines under them, each under its own row.
- "Percent" opens the log at Percent for anything but audio. On the iPhone the choice does nothing yet; that goes in the message to Connor.
- Large icons: round buttons 54 dp with a 28 dp drawing, tabs 30 dp.
- Without an answer and without a copy: "Couldn't load your settings." and Try again, no rows. With a copy that may be old, a line says so.

- [ ] **Step 1:** Tests: the gear on all five tabs opens Settings and Back returns there; each choice by TalkBack's words; the three states; a failed save under its section; large icons; the log form's first way for each format and unit; `everyTargetIsBigEnough` at the largest text. Expected: FAIL. **Step 2:** Write them. Expected: PASS. Commit.

### Task 4: Your profile

**Files:** Create `app/.../settings/ProfileModel.kt`, `ProfileCard.kt`, `GenresPage.kt`; modify `Places.kt` (`GenresKey`), `YouPage.kt` (`YouModel.saw(me)`), `MainScreen.kt`; test `ProfileModelTest.kt`, additions to `SettingsPageTest.kt`.

**Produces:** `class ProfileModel(backend, copies, userId, saved: (Me) -> Unit, notes) : ViewModel` with `name`, `username`, `bio: TextFieldState`, `genres: StateFlow<List<String>?>`, `problem`, `busy`, `unsaved: Boolean`, `load()`, `typed()`, `pick(genre)`, `left()`, `suspend save(): Outcome`, `discard()`.

- Name and bio save 700 ms after you stop, or as soon as the page is left; genres 400 ms after the last tap, also while a username waits. While the username differs, Save shows at the top and everything waits for it. An empty name isn't saved: "Add a name." Bio 500 at most. The username's rule and words are `Usernames`'.
- Leaving with an unsaved username or a failed save asks "Save your changes?" (Save, Discard, Keep editing).
- A failure keeps what was typed: "Couldn't save your profile. Tap Save to try again."; "That username is taken."
- Genres page: the twelve suggested and your own as chips, a field to add one, "They show on your profile, and Discover looks for more like them.", at 12 the others can't be picked and it says so.
- The new name shows on Home and You at once.

- [ ] **Step 1:** Tests of each line, a load that comes in while you type, and typed text after the phone turned. Expected: FAIL. **Step 2:** Write them. Expected: PASS. Commit.

### Task 5: Finishing a book

**Files:** Modify `FinishStyle.kt`, `Notes.kt`, `FinishOverlay.kt`; create `app/.../settings/FinishCard.kt`; test `FinishStyleTest.kt`, `SettingsPageTest.kt`.

**Produces:** `FinishStyle.style: StateFlow<FinishMoment>`, `.buzzes: StateFlow<Boolean>` (this phone only, on at first), `.pick(moment)`, `.buzz(on)`, `.problem`.

- "Celebrate with", its hint, "Buzz as it lands" and "See it again" (both gone at Nothing). A pick plays it once with today's date and goes back when it can't be saved: "Couldn't save that. Check your connection and pick it again."

- [ ] **Step 1:** Tests; the overlay is quiet without the buzz. Expected: FAIL. **Step 2:** Write it. Expected: PASS. Commit.

### Task 6: Your account

**Files:** Create `app/.../settings/AccountCard.kt`, `PasswordSheet.kt` (the sheet of `SetPasswordSheet` and this one share `PasswordForm`), `DeleteAccountSheet.kt`, `AccountModel.kt`; modify `LibraryFile.kt` (one class for both files: `SavedFile(backend call, name, words)`), `YouPage.kt` (the file button and Sign out move here), `SetPasswordSheet.kt`; test `AccountModelTest.kt`, `AccountCardTest.kt`, `LibraryFileTest.kt`.

- Signed in as; Change password or Set a password, with the iPhone's line under it; Download my data (`book-worms-<day>.json`, "Saved. It holds everything Book Worms has about you."); Library for Goodreads (CSV); Sign out, which asks; Delete account….
- Deleting: the iPhone's lines, without the one about book files, and for someone who joined with Apple the website's line and its link. "Type sam to confirm"; an @ and capitals are fine. "Delete my account" can't be stopped once tapped. After it the phone is signed out and empty. No connection: "Couldn't delete your account. Check your connection and try again." After a lost answer the account is asked for once: gone means signed out.

- [ ] **Step 1:** Tests of each. Expected: FAIL. **Step 2:** Write them. Expected: PASS. Commit.

### Task 7: Help, feedback and credits

**Files:** Create `app/.../settings/{HelpCards,FeedbackPage,CreditsPage,AcknowledgementsPage}.kt`, `scripts/android-notices.mjs`, `android/app/src/main/assets/acknowledgements.json`, `supabase/migrations/<next>_feedback_from_android.sql`; modify `Places.kt`, `Links.kt` (`writeTo`), `src/app/(app)/reports/page.tsx`, `src/lib/data.ts` (type), `package.json` (`notices:android`), `.github/workflows/android.yml` only if the check needs it; test `HelpPagesTest.kt`, `AcknowledgementsTest.kt`, `supabase/tests` for the migration.

- Feedback: 2,000 characters, the iPhone's words with "phone model", "Thanks! We read every note.", asks before typed words are lost. Sends `android`, "Settings", the version and "Pixel 9, Android 16".
- About: Reports inbox for operators, Contact support, on the web, Help and support, How it's paid for, Terms of Use, Privacy Policy, Book data credits, Acknowledgements, "Book Worms 0.1.0".
- Acknowledgements: every library in the release build with its license in full, the fonts and drawings. The test fails when a library of the build isn't in the file.

- [ ] **Step 1:** Tests. Expected: FAIL. **Step 2:** Write them; `npm run -s test:db` or its equal for the migration. Expected: PASS. Commit.

### Task 8: Who sees one of your shelves

**Files:** Modify `ShelvesBackend.kt`, `SupabaseShelves.kt`, `MyShelves.kt`, `ShelfMenu.kt`; create `app/.../library/ShelfAudienceSheet.kt`; test `MyShelvesTest.kt`, `OwnShelvesScreenTest.kt`, `SupabaseShelvesTest.kt`.

**Produces:** `MyShelf.audience: String = "library"`; `changeAudience(id, key)`; `MyShelves.show(id, to: ShelfAudience): Outcome`.

- "Who can see it…" in the open shelf's menu opens a sheet: "Same as my library (friends and clubmates)", "Only me", each with its line. "Anyone with the link" shows only on a shelf that is so already, until part 6 can send the link. Saves with a tap, goes back when it can't. The naming sheet's line follows it.

- [ ] **Step 1:** Tests. Expected: FAIL. **Step 2:** Write it. Expected: PASS. Commit.

### Task 9: Pictures, the phone run, the list of features

- [ ] **Step 1:** `SettingsPictures.kt`: the page from top to end (small phone, normal and largest text, both themes; open foldable), genres, feedback, deleting, large icons on Home. Look at each beside the iPhone's.
- [ ] **Step 2:** `SettingsPathTest.kt` on the phone: open from the gear, change the name, who sees my reading and the finish moment, close and open the app, all still there; write feedback; delete the made-up account and land on sign-in.
- [ ] **Step 3:** `android: true` for `settings`, `privacy`, `strong-language`, `finish-moment-choice`, `icon-size`, `edit-profile`, `feedback`, `help`, `credits`, `change-password`, `download-my-data`, `delete-account`. README, architecture note.
- [ ] **Step 4:** `/tmp/full.sh`, the website's checks. Expected: PASS. Commit.

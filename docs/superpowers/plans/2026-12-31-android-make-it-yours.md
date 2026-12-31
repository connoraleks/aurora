# Android library card, public page and Make it yours Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android you open, turn over and share your library card, let anyone open your page from its link, and set the whole look in one walkthrough that comes up once by itself, as on the iPhone.

**Architecture:** The card is two more share pictures the website draws, in the sheet that shows them all. The public page switch is one more of your settings, so it saves, falls back and speaks up like the others. Make it yours holds no copy of your account: what it shows is what `YourPage`, `ThemeModel` and `ShelfLooks` know, with your picks of the last moments on top, and it saves through those three. What opens by itself at a start of the app is decided in one place, so the walkthrough and What's new never come together.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for what comes from the website.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 3: features `library-card`, `public-page`, `make-it-yours`). The iPhone's: `ios/Aurora/Design/SharePictureSheet.swift` (`LibraryCardSheet`), `ios/Aurora/Domain/{ShareCard,CheckoutCard,PublicPage}.swift`, `ios/Aurora/Friends/{PublicPageViews,FavoriteChoices}.swift`, `ios/Aurora/MakeItYours/*.swift`.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English, "phone" where they say "iPhone", and nothing about the App icon, Widgets, Wallet or the reader.
- Nothing looks saved until the database said yes, or is visibly put back. Double taps do nothing. After a lost answer ask before repeating.
- Each pick saves only its own column(s). A theme choice and its color go together. Your picture changes only by the picture sheet's own Save.
- The card names you only while "Show my name" is on. Only the picture's own file is handed out.
- The switch says what the account says. While your reading is "Only me" it's off and can't be turned.
- ✕ when a sheet closes, a back arrow only when going back.
- Nothing about you in a log, a crash report or the usage stats beyond the screen's name.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `app-features.ts` and `whats-new-android.test.ts`; `src/design/android-tokens.test.ts` may write more of the drawings.

## Review Focus

1. A pick made while the one before is being saved, and then ✕ at once: both are saved, and the sheet goes only when they are. (Task 3)
2. No connection: the walkthrough says so, keeps the pick, asks before dropping it, and "Discard" shows what the account has again. (Task 3, Task 4)
3. The walkthrough never lies over something else: a followed link, an open page, somebody typing, or an answer that came late. It doesn't come on a guess when the account can't be asked. (Task 5)
4. The name is off and the card is turned over, or the look changed, while a picture is still being drawn: what's shared is never the one with the name. (Task 1)
5. The switch turned on and off quickly, and your reading set to "Only me" while it's on. (Task 2)

---

### Task 1: The library card

**Files:**
- Modify: `R/SharePictures.kt`, `A/data/SupabasePictures.kt`, `A/share/SharePicture.kt`, `A/share/Offered.kt` (icon), `A/friends/{PersonPage,PageHeader,BookplateStep}.kt`
- Create: `A/share/LibraryCard.kt`
- Test: `RT/SharePicturesTest.kt`, `T/data/SupabaseBackendTest.kt`'s pictures test, `T/share/LibraryCardTest.kt` (new), `T/friends/YourPageTest.kt` (or the class that tests your own header)

**Interfaces:**
- `Moment.LibraryCard(username: String, named: Boolean = true)` kind `library_card`, file `library-card.png`; `Moment.CheckoutCard(username: String, named: Boolean = true)` kind `checkout_card`, file `checkout-card.png`; both send `tz` and `named`; `link` is `/people/<username>` while named, else the website; `plain` of both is `LibraryCard(username, named = false)`, so the last picture stays while the next is drawn.
- `Moment.PlainLink(prompt, label)`: "Or send only the link to your page." / "Share my profile".
- `SharePictureSheet(moment, studio, title, options, start: PictureLook? = null, below: (@Composable () -> Unit)? = null, close)`: `start` is the look this picture opens in and keeps for itself, as a cut-out does with Paper; `below` stands under the note.
- `LibraryCardSheet(username, studio, below, close)`: title "Library card"; `Segments("Side of the card", Front, Back)`, `SwitchRow("Show my name")`, look of the app's own Night or Paper at first; `Share my profile` shares the page's address in words.
- Your own header: "Customize" and "Library card" side by side, one under the other at large text.
- The bookplate step's note says it stamps "the pictures you share, like your library card".

- [ ] **Step 1:** Tests. Rules: words, file, link and `plain` of both, named and not, against `ShareCard.swift`/`CheckoutCard.swift`. Supabase: the body asked for (`{"kind":"library_card","tz":…,"named":false,"shape":…,"theme":…}`). Sheet: opens on the front, named, in the app's own look, and leaves the look of other pictures as it was; turned over it asks for the back; with the name off it asks again and Share is off until that's there; the link alone is shared also when the picture failed. Header: two buttons, and "Library card" opens it; not on somebody else's page.
- [ ] **Step 2:** Run them. Expected: don't compile, then fail.
- [ ] **Step 3:** Build it. Run `SharePicturesTest`, `LibraryCardTest`, `SharePictureTest`, `ReadingMatchTest` and the page's tests. Expected: PASS.
- [ ] **Step 4:** Commit.

### Task 2: Let anyone open my page

**Files:**
- Modify: `A/data/AccountBackend.kt` (`AccountSettings.publicPage`), `A/data/SupabaseAccount.kt` (asks `public_page` with the rest), `A/settings/{SettingsModel,SettingsPage,SettingsRows}.kt`, `A/share/LibraryCard.kt`, `A/shell/MainScreen.kt`
- Create: `R/PublicPageWords.kt`, `A/settings/PublicPageSwitch.kt`
- Test: `RT/PublicPageWordsTest.kt`, `T/data/SupabaseBackendTest.kt` (account), `T/settings/{SettingsModelTest,SettingsPageTest}.kt`, `T/share/LibraryCardTest.kt`

**Interfaces:**
- `object PublicPageWords { const val SWITCH; const val OPEN; const val ONLY_ME; fun hint(shelfVisibility: String): String }`, word for word `src/domain/public-page.ts` (the test reads them out of that file).
- `Setting.PublicPage("public_page", "who can open your page")`.
- `PublicPageSwitch(settings: SettingsModel, modifier)`: on when switched on and not "Only me"; disabled at "Only me"; hint under it; what went wrong under that. Nothing while your settings aren't known. In Settings right under "Who can see my reading", and on the card in a `GlassPanel` under the note.

- [ ] **Step 1:** Tests: reads and saves only `public_page`; shown on both; off and disabled at "Only me" and on again when that changes; a refused save goes back and says so where it was tapped; on, off quickly ends as off with the last save winning.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Build. Run those classes. Expected: PASS.
- [ ] **Step 4:** Commit.

### Task 3: What the walkthrough holds

**Files:**
- Create: `A/making/MakeItYours.kt`, `T/making/MakeItYoursTest.kt`
- Modify: `A/friends/YourPage.kt` only if a save of genres and Top 8 together needs it.

**Interfaces:**
- `data class Picks(genres: List<String>, top: List<SpaceBook>, worn: Worn, shelf: ShelfLook)`
- `class MakeItYours(your: YourPage, dress: ThemeModel, looks: ShelfLooks, pause: Duration = 500.ms) : ViewModel` with `picks: StateFlow<Picks?>` (null until all three are known), `failed: StateFlow<Boolean>` (couldn't be loaded), `wrong: StateFlow<String?>` (the last save didn't work, and why), `suspend fun load()`, `fun genres(…)`, `fun top(change)`, `fun theme(PageTheme)`, `fun mode(String)`, `fun shelf(style, back, edge)`, `suspend fun save(): Boolean`, `val waits: Boolean` (something isn't saved), `fun drop()`.
- What it shows is what the three know with the picks that aren't saved on top. A pick goes once it's saved and hasn't changed since. So what a sheet over it changed shows by itself.
- One save at a time, 500 ms after the last pick. It goes on after the sheet closed, and says so in a note when it fails then.

- [ ] **Step 1:** Tests: a pick shows at once and is asked for once after the pause; three quick colors are one save; genres and a theme picked together save each by its own; a pick made during a save is saved after it; `save()` doesn't wait out the pause and joins one under way; failing keeps the pick, sets `wrong`, and the next `save()` sends it again; `drop()` shows the account's; a change by another sheet shows; one part failing leaves the others saved.
- [ ] **Step 2:** Run. Expected: doesn't compile.
- [ ] **Step 3:** Write it. Expected: PASS.
- [ ] **Step 4:** Commit.

### Task 4: The walkthrough

**Files:**
- Create: `R/MakeItYoursSteps.kt` (`enum MakeItYoursStep(title, detail)` Genres, Books, Theme, Picture, Bookcase, More; `INTRO`, `INTRO_SHORT`), `A/making/{MakeItYoursSheet,MakingSteps}.kt`, `T/making/{MakeItYoursSheetTest,MakingPictures}.kt`
- Modify: `src/design/android-tokens.test.ts` (each drawing's `shownIn`), `A/design/PictureView.kt`, `A/settings/{PictureChooser,ProfilePictureSheet}.kt` (`first: ReadyPicture?`), `A/friends/{TopStep,FavoriteBookSheet,CustomizePage}.kt` (the finder with what's on its way, and the list of steps, for use here too), `A/library/BookcaseLook.kt` and `A/theme/ThemeSheet.kt` (their parts, for use here too), `A/finish/FinishOverlay.kt` (over a sheet)

**Interfaces:**
- `MakeItYoursSheet(model, parts: MakingParts, byItself: Boolean, close)`: `AppSheet("Make it yours", full = true, way = "Close", foot = the bar)`, dressed in the picks. "Step n of 6", title (heading), detail; the bar: Back (keeps its place on the first), dots (not at large text), Next / Finish. ✕ on any step saves first; when that failed it asks ("Save your changes?"). Each step starts at its top and is announced (`paneTitle`). The step survives turning the phone.
- Genres: `GenreChoices`. Books: eight places in fours, a cover with its ✕ takes it off ("Remove <title>"), the next empty one "Add a book"; "Find a book" under them, or "That's all eight. Remove one to swap it out."
- Theme: modes, ready-made themes and, with none of those, Backdrop and Accent; the sample under them. With "Use these colors across the app" off the detail says so (`detail` in `MakeItYoursView.swift`).
- Picture: yours at 64 dp with "Add a picture" / "Change picture"; "Ready-made pictures, in any of eight colors", twelve each in its own color: a tap opens the picture sheet on it.
- Bookcase: your four latest books (else your Top 8, else drawn spines) on the shelf as picked, `ShelfStyles`, edge and back unless None, "Show books as" Covers / Spines (this phone's `LibraryModel.show`).
- More: "Your page" (the steps of Customize in a sheet), "Keepsakes" (`BookcaseLook`), "Home" (`ArrangeHome`), "When you finish a book" (`FinishCard` in a sheet, and "See it again" plays over it). What's unsaved is saved before any of them opens.

- [ ] **Step 1:** Tests: each step's content against a `FakeBackend`; Next, Back, Finish; ✕ saves first; a failed save stays, says why, "Try again" sends it; the picture is asked for by its own sheet only; removing and adding a favorite; the shelf sample with books, with only a Top 8, with neither; every target 48 dp; pictures of every step (`making-<step>`), Paper, Night, large text, unfolded.
- [ ] **Step 2:** Run. Expected: doesn't compile.
- [ ] **Step 3:** Build. Run them and the classes of every file taken apart. Expected: PASS, and no old picture changed.
- [ ] **Step 4:** Commit.

### Task 5: Where it opens

**Files:**
- Create: `A/making/AtTheStart.kt`, `T/making/AtTheStartTest.kt`
- Modify: `A/data/{AccountBackend,SupabaseAccount}.kt` (`hadMakeItYours(): Boolean`, `sawMakeItYours()`), `A/news/{NewsModel,WhatsNewSheet,WhatsNewPage}.kt`, `R/SearchMatch.kt` (`SearchPlace.MakeItYours`, id `make-it-yours`), `A/shell/{MainScreen,Places}.kt`, `A/settings/SettingsPage.kt` (Appearance: "Make it yours", "A few quick picks: a theme, your picture, a bookcase, and where to find the rest."), `src/domain/{app-features,whats-new-android.test}.ts`
- Test: `T/shell/MainScreenTest.kt`, `T/data/SupabaseBackendTest.kt`, `T/settings/SettingsPageTest.kt`, `RT/FindingTest.kt`

**Interfaces:**
- `class AtTheStart(backend, copies, userId, now) : ViewModel`: `opens: StateFlow<Start>` (`Asking`, `Walkthrough`, `News`, `Nothing`), `look()` once per start, `opened()` whatever way it was opened: notes it on the phone at once, then on the account, and again at the next start when that failed.
- The rules of `MakeItYoursOnce.swift`: the phone's note first; not on a guess; not when the answer took over 6 s; not while something is over the page, somebody types, a page is open on the tab or a link was followed; What's new waits for the next start once the walkthrough was open in this one.
- `signup_answers.make_it_yours_seen_at`; a missing row means it's due.

- [ ] **Step 1:** Tests of each rule, of a start with both waiting (the walkthrough, then no news until the next start), of the four doors (Settings, Search, What's new's button, by itself), of signing out and in as somebody else.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Build. `npx vitest run --project unit src/domain`, those classes, `NewsModelTest`, `NewsScreensTest`. Expected: PASS.
- [ ] **Step 4:** Commit.

### Task 6: On the phone, and the pictures

**Files:**
- Create: `android/phone/src/main/kotlin/live/bookworms/phone/MakeItYoursPathTest.kt`
- Modify: `android/phone/reader.mjs` (a reader who hasn't had it), `android/README.md`, `src/domain/app-features.ts` (the three features `android: true`), recorded pictures

- [ ] **Step 1:** The phone test: a new reader signs in, the walkthrough comes up by itself; pick a genre, a theme and shelves, Finish; the database has them and that it was seen; after a restart it stays away. Then the library card opens, is turned over and shows a picture; the switch is on in the database, a stranger without an account gets the page from `public_page`, and nothing once it's off again.
- [ ] **Step 2:** `:phone:compileDebugKotlin`, record and look at the pictures beside the iPhone's.
- [ ] **Step 3:** The full Android check, website unit tests, `tsc`, eslint on what changed. Expected: PASS.
- [ ] **Step 4:** Commit.

## After the tasks

One fresh review, merge main in, one pull request that merges by itself. Then the pictures of all of part 3 beside the iPhone's for Connor.

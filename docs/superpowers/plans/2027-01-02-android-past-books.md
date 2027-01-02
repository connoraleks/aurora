# Android: the goal card on Home, and a club's past books

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Android asks for the new year's goal on Home in December and January, and who runs a club can add the books it read before Book Worms, say when it read each, and pick its favorite, all as on the iPhone.

**Architecture:** When to ask for a goal is the website's answer (`goalPrompt` in `/api/v1/stats`); closing it is one column on the account. Past books go through the two database functions the iPhone uses (`add_past_club_books`, `set_club_favorite`) behind `ClubBooksBackend`, changed by `ClubReads` as every other change to a club's books. No change to the website, the iPhone app or the database.

**Tech Stack:** Kotlin, Compose, supabase-kt; TypeScript case files (Vitest).

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (its rule that Android gets whatever the iPhone gains meanwhile), and the features themselves on the iPhone: `GoalPromptCard` (HomeView.swift), `PastBooksSheet.swift`, `ClubBooksView.swift`, `ClubPastBooks.swift`.

## Global Constraints

- Nothing looks saved until the database said yes, or it is visibly put back. After a lost answer the club is asked before anything can go twice.
- "Couldn't load" is never shown as "nothing there". Somebody who doesn't run the club has no button to change its books.
- Words are the iPhone's, in US English. Colors from `Theme`; 48 dp targets; text grows with the phone; readable at 320 dp with double text.
- Each save sends only its own columns. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- A book's cover comes from the shared cover answer. A found book goes in the catalog only when it's added.
- Most 50 past books at once; years from this one back to 60 years ago; this year's months only up to now; a month never without a year.

## Review Focus

1. A lost answer after "Add 3 books": the next try mustn't say it failed, or add one twice. (Task 3)
2. Another edition of a book the club has or is already picked: it says "On the shelf", "Reading now" or "Picked", and can't be added a second time. (Tasks 2, 3)
3. A phone kept offline since January opens in March: no card asks for a goal for a year that's under way. (Task 1)
4. Another admin takes the book off, or you stop being an admin, while the sheet is open: it says so and keeps nothing. (Task 4)
5. Half a page of picked books and a turn of the phone, or Back: they're still there, or it asks. (Task 3)

---

### Task 1: The goal card on Home

**Files:**
- Modify: `data/StatsRows.kt`, `data/AccountBackend.kt`, `data/SupabaseAccount.kt`, `home/GettingStarted.kt`, `home/HomeScreen.kt`, `home/WeekCard.kt`, `goals/YearGoal.kt`, `shell/MainScreen.kt`
- Create: `home/GoalPrompt.kt`; rule in `android/rules/.../YearGoals.kt`
- Test: `home/GoalPromptTest.kt`, `data/SupabaseAccountTest.kt`, `rules/.../YearGoalsTest.kt` (or where its cases are), pictures `home-goal-card`

**Interfaces:**
- Produces: `ReadingStats.goalPrompt: Int? = null`; `AccountBackend.closeGoalPrompt(year: Int)` (upserts `user_id`, `goal_prompt_closed_for` in `signup_answers`); `YearGoals.asks(prompt: Int?, today: LocalDate): Int?` (the year, only while `prompt` is this year in January or next year in December); `class GoalPrompt(backend, shelf, userId…)` with `year(today): Int?` and `suspend fun close(year): Outcome`; `YearGoalSheet(years, goals, close)` no longer private.

- [ ] **Step 1:** failing tests: the card shows with a prompt ("Set your 2027 reading goal", the January words and the December words); nothing without one; it comes before the invite and Getting started cards; a prompt kept from January isn't shown in March; "Set a goal" opens the sheet on that year alone, saving sends that year's goal and the card is gone once the stats say so; the ✕ ("Hide reading goal card") puts it away at once and sends the year; when that fails the card is back with the words of a failed save; while it asks the week's card has no "Set a goal" line.
- [ ] **Step 2:** run them, see each fail for what's missing.
- [ ] **Step 3:** build it. The card closes like the invite card: gone at once, back when it didn't save.
- [ ] **Step 4:** tests pass; 3 bent rules caught; pictures looked at in every size. Commit.

### Task 2: The rules and the database's side of past books

**Files:**
- Create: `android/rules/.../ClubPastBooks.kt`, its test
- Modify: `src/domain/shared-cases-clubs.ts`, `data/ClubsBackend.kt` (`ClubBook.read: ReadWhen`), `data/SupabaseClubs.kt`, `data/ClubBooksBackend.kt` (or where it is), `data/SupabaseClubBooks.kt`, `data/FakeBackend.kt` (tests)

**Interfaces:**
- Produces: `ReadWhen(year: Int? = null, month: Int? = null)` with `text(long: Boolean = false): String?` and `inYear(year: Int?, today: String): ReadWhen` (a month that hasn't come goes with it); `ClubPastBooks.years(today): List<Int>`, `.months(year, today): List<Int>`, `.monthName(month)`, `.ideas(shared: List<SharedBook>, has: List<SpaceBook>): List<SharedBook>`, `.readBy(readers: Int): String`, `.add(n): String`, `AT_ONCE = 50`; `PastBook(bookId: String, read: ReadWhen)`; `ClubBooksBackend.addPastBooks(clubId, books: List<PastBook>)`, `.setReadWhen(clubId, clubBookId, read)` (both columns, null written out, only a finished book), `.setFavorite(clubBookId, on)`, `.removeFinished(clubId, clubBookId)`.

- [ ] **Step 1:** case files `club-read-when`, `club-past-years`, `club-past-months`, `club-past-ideas`, `club-past-words` from `src/domain/club-past-books.ts`; failing replays.
- [ ] **Step 2:** rules until they pass. Failing tests for each new question to the database (path, body, filters, nulls written out, no row = refused), then the code. Commit.

### Task 3: "Add past books"

**Files:**
- Create: `clubs/PastBooksSheet.kt`, `clubs/PastBooks.kt` (model of what's picked), `clubs/ReadWhenPick.kt`
- Modify: `clubs/ClubReads.kt`, `clubs/ClubRoomCard.kt`, `clubs/ClubDoors`/`MainScreen.kt` (door `past(clubId)`), `library/PickBook.kt` only to share its finder
- Test: `clubs/PastBooksTest.kt`, pictures `club-past-books`, `club-past-ideas`

**Interfaces:**
- Consumes: Task 2; `Pickers`, `FinderField`, `FoundRow`, `Adding.inClub`.
- Produces: `ClubReads.addPast(books: List<Pair<SpaceBook, ReadWhen>>): Outcome`; `ReadWhenPick(title, read, today, change)`.

- [ ] **Step 1:** failing tests: ideas first ("Several of you have read these. Was it as a club?", "Two of you have read it"); type, pick, the field empties, the book waits under "On their way to the shelf" with Year and Month (Month only once there's a year); "Leave out"; another edition of one that's picked, on the shelf or being read says so and has no button; the 51st says "That's 50 books. Add these first, then pick more."; "Add 2 books" sends ids and dates, a book the catalog doesn't have goes in first, the sheet closes and the shelf has them; a lost answer asks the club before saying it failed; not an admin anymore: says so; Back with picked books asks "Leave without adding these books?"; all of it is there after a turn.
- [ ] **Step 2:** see them fail, build, see them pass. 4 bent rules caught. Pictures. Commit.

### Task 4: One book on the club's shelf, and the Books page

**Files:**
- Create: `clubs/ClubShelfBookSheet.kt`
- Modify: `clubs/ClubBooksPage.kt`, `clubs/ClubReads.kt`
- Test: `clubs/ClubShelfBookTest.kt`, `clubs/ClubBooksPageTest.kt`, pictures `club-shelf-book`, `club-books-past`

**Interfaces:**
- Produces: `ClubReads.setShelfBook(book: ClubBook, read: ReadWhen, favorite: Boolean): Outcome` (each column only when changed), `ClubReads.takeOff(book: ClubBook): Outcome`.

- [ ] **Step 1:** failing tests: a finished book says "Club favorite · Mar 2024" under its authors; who runs the club has "Add past books", and the empty card's words with no finished book (others have no card then); a pencil "Change <title>"; the sheet saves when it was read and the favorite, sends only what changed, a favorite takes the other's star; "Take off the shelf" asks "Take X off the club's shelf?" with "Its discussion goes with it, for everyone."; a refusal or a book that's gone is said in the sheet; Back with a change asks.
- [ ] **Step 2:** see them fail, build, see them pass. 3 bent rules caught. Pictures. Commit.

### Task 5: Ticked, tried on a phone, checks

**Files:**
- Modify: `src/domain/app-features.ts` (`goal-prompt`, `club-past-books`), What's new Android list if its test asks, `android/phone/reader.mjs`, `.github/workflows/android.yml`, `android/README.md`
- Create: `android/phone/.../PastBooksPathTest.kt`

- [ ] **Step 1:** phone test with an admin and a member of one club: the admin adds "The Salt Road" with a year, makes it the favorite; the database has it finished with that year and one favorite; the member sees it, has no "Add past books", and the database refuses both functions to them and to a stranger; nobody got an alert; the goal card is closed and the account has the year (only in December and January: otherwise it's checked that there is none).
- [ ] **Step 2:** whole unit project, types, eslint, full Android check, phone module. Commit, final review, pull request.

## Self-review

- Every word of `ClubPastBooks.swift` has a task; the club page's tabs (`club-tabs`, "since March") are the next plan.
- Names agree: `ReadWhen`, `PastBook`, `ClubReads.addPast/setShelfBook/takeOff`, door `past`.

# Android clubs, third piece: the club's books, its finish day and Home's book-club line Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android a club has its Books page: what it reads now with everyone's place, what's up next and what it finished. Admins choose books, start the next one, mark one finished and set the day it's to be finished by; everybody can share the pick and its ratings as a picture; and Home's Continue reading card says where your club is in the book.

**Architecture:** What changes a club's books is its own interface, `ClubBooksBackend`, beside `ClubsBackend` and `ClubCareBackend`. All open pages of one club share one `ClubModel`, so a change on one is on the others at once. Everyone's place comes from the database's `club_race`, which also knows a week ago. Choosing a book is a sheet over the page you came from, on the finder parts that `FavoriteBookSheet` and `FillShelf` use.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 4). The iPhone's: `ios/Aurora/Clubs/{ClubBooksView,ClubFinishBy,StartClubBook,BookSearchSheet,ClubRoomViews}.swift`, `ios/Aurora/Home/BookCardClub.swift`, `ios/Aurora/Share/ShareCard.swift`; `src/domain/{club-books,club-hub,club-cards,club-finish}.ts`, `src/components/continue-reading-club.tsx`.

This is 4c, on top of `2026-12-31-android-club-care.md` (4b). 4d: discussion and the club's own cover art. 4e: meetings.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- No button, line or switch for what a later piece brings: no Discussion, no quest bars, no vote or Winner step, no "showing" link, no cover art, no meeting tile. So "Nothing lined up. Add a book, or let the club vote on one." reads "Nothing lined up. Add a book." and "The club's vote picks what's next." stays away until part 5.
- Only what your role allows is offered; the database decides, and after a no the page asks again what you are.
- Nothing looks saved until the database said yes. Double taps do nothing. After a lost answer ask before repeating.
- A back arrow when going back, ✕ when a sheet closes. What was typed by hand asks before it's thrown away.
- Your own place is your library's; a private copy of somebody else is never counted, shown or hinted at.
- Nothing about a club or its books in a log, a crash report or the usage stats beyond a screen's name ("Club books", "Find a book").
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.

## Review Focus

1. Two admins at once: the other one started, removed or replaced the book while your question or sheet was open. What you're asked about is what happens, or you're told in words; the club never ends up with two current books or none by accident. (Tasks 2, 3)
2. A lost answer to Start, Replace, Mark finished, Remove or the finish day: nothing is done twice, and the page shows what the database has. (Task 3)
3. The book picked is already in the club: current, up next, or finished long ago. (Tasks 3, 5)
4. The day: one that has passed, today, across midnight and time zones, the last day allowed, and a start with no day when the book had one. (Tasks 1, 3, 4)
5. Home: no club, two clubs on the same book, a club of one, a finished or private copy, places that couldn't be asked, and a club you left since. (Task 7)

---

### Task 1: The rules, from the website

**Files:** modify `src/domain/shared-cases-clubs.ts`, `RT/ClubsTest.kt`, `R/{ClubWords,SharePictures}.kt`, `RT/` test of the pictures; create `R/ClubBooks.kt`, `shared/cases/{start-book,reading-since,club-finish-by,club-books-status,club-reading,book-card-club}.json`.

**Interfaces (produces):** `object ClubBooks`:
- `startQuestion(next: String, current: String?): StartQuestion(question, detail: String?)`, `START_TELLS`, `NOT_YET`, `FINISH_DAYS = 28`
- `readingSince(startedAt: String?, today: String, zone: ZoneId): String?`, `finishBy(day: String?, today: String): String`, `finishByShort(day: String?, today: String): String?`
- `status(upNext: String?, finished: Int): String`, `firstDay(day: String?, today: String): String` (the day a picker starts on: the book's own unless it passed, else today + 28)
- `reading(bookId: String, clubs: List<ClubOn>): ClubOn?` with `ClubOn(clubId, bookId: String?, clubBookId: String?, meetingAt: String?, readers: Int)`, `cardLine(club: String, meetingAt: String?, finishBy: String?, today: String, zone: ZoneId): String`
- `Moment.ClubPick(clubBookId, bookId, clubName, title)` and `Moment.ClubFinish(clubBookId, bookId, clubName)`.

- [ ] **Step 1:** Cases: with and without a current book; started today, in the future, 1, 13, 14, 60, 61, 364, 365 and 800 days ago, in three zones, never; a day 16 days off, tomorrow, today, yesterday, next year, none; 0, 1, 20 and 21 finished with and without one up next; several clubs on the book with equal readers, no meeting, another book, no club book; the line with a meeting near midnight, a day ahead, a day passed, neither. `npm run -s cases`.
- [ ] **Step 2:** Replay them. Run `:rules:test --tests '*ClubsTest*'`. Expected: doesn't compile. **Step 3:** Write the rules. Expected: PASS. Commit.

### Task 2: Asking the database

**Files:** create `A/data/{ClubBooksBackend,SupabaseClubBooks}.kt`, `T/data/SupabaseClubBooksTest.kt`; modify `A/data/{Backend,SupabaseBackend,ClubsBackend,SupabaseClubs,SupabasePictures}.kt`, `R/ClubWords.kt` (`ClubPlace.weekAgo: Double`), `T/data/FakeBackend.kt`, `T/clubs/Clubs.kt`; throwaway `supabase/tests/zz-club-books.test.ts`.

**Interfaces (produces):**
- `ClubsBackend.clubPlaces(clubBookId: String): List<ClubPlace>` instead of by book and members, from `club_race`; who only wants to read it at 0 % is left out, as now.
- `Club.upNext: List<ClubBook>`.
- `interface ClubBooksBackend`: `startClubBook(clubBookId, finishBy: String?)`, `finishClubBook(clubId, clubBookId)`, `chooseClubBook(clubId, bookId, now: Boolean)`, `dropClubBook(clubId, clubBookId)`, `setClubFinishDay(clubBookId, day: String?)`, `clubFinishDay(clubBookId): String?`. A change that found no row throws `NOT_YOURS`.
- `chooseClubBook(now = true)`: first the current ones but this become finished, then this is put in as current, as the iPhone does; `now = false` never takes the current book off its place.

- [ ] **Step 1:** Tests of what's asked and read. Expected: don't compile. **Step 2:** Build. Expected: PASS.
- [ ] **Step 3:** Against the real rules with an owner, an admin, a member and a stranger: each question and change by whoever may and may not; starting one that's current already; choosing one that's current, up next and finished; a finish day two years off; `club_race` with a private copy and a blocked member. Note which refuse with an error and which with no row.
- [ ] **Step 4:** Commit (without the throwaway).

### Task 3: One model per club, and what admins do about its books

**Files:** create `A/clubs/ClubReads.kt`, `T/clubs/ClubReadsTest.kt`; modify `A/clubs/ClubModel.kt`, `A/shell/MainScreen.kt`, `T/clubs/ClubModelTest.kt`.

**Interfaces (produces):** `ClubReads(backend: ClubBooksBackend, clubs: ClubStore, page: ClubModel, clubId, notes)`: `busy: StateFlow<Set<String>>` (club book ids), `suspend start(book: ClubBook, over: String?, day: String?)`, `finish(book)`, `drop(book)`, `choose(bookId, now: Boolean, over: String?)`, `setDay(book, day: String?)`, each an `Outcome`. `over` is the id of the current book the question named.

Behavior: all pages of a club are on one `ClubModel` kept by the account; opening one after you were out of the club starts from nothing. Each change: the database's yes, then `page.changed`, then `clubs.load(force = true)` for the cards. Before `start` and `choose(now)` the club is asked again when `over` isn't what it reads anymore as far as the page knows; when the current book is another one than the question named, nothing is done and it says "The club is reading X now. Try again." After an error the club is asked; what's so already counts as done. Words: "Only club admins can set the club's books." for a no, "Only the owner and admins can change the date." for the day; "Couldn't start that book. Try again.", "Couldn't mark it finished. Try again.", "Couldn't remove that book. Try again.", "Couldn't save that book. Try again.", "Couldn't save the date. Try again." / "Couldn't remove the date. Try again.", each offline as everywhere.

- [ ] **Step 1:** Tests: each change lands on the page at once and on another page of the same club; Review Focus 1 to 4; two taps are one; taken out of the club meanwhile closes its pages. Expected: FAIL. **Step 2:** Build. Expected: PASS. Bend three rules, put them back. Commit.

### Task 4: The Books page

**Files:** create `A/clubs/{ClubBooksPage,StartClubBook,ClubFinishDay}.kt`, `T/clubs/ClubBooksPageTest.kt`; modify `A/shell/{Places,MainScreen}.kt`, `A/clubs/ClubBookCard.kt` (parts shared with it), `A/share/Offered.kt`.

**Interfaces (produces):** `ClubBooksKey(clubId)` "club books" (screen `ClubBooks`), closed by `Places.leaveClub`; `ClubDoors.books: (clubId) -> Unit`, `ClubDoors.choose: (clubId, now: Boolean) -> Unit`; `ClubFinishDaySheet(club, book, reads, close)`; `StartQuestion(book, current, reads, close)`.

Behavior: title "Books"; one column up to 720 dp, from there two. "Reading now" (or "Pick a book"): cover, title, authors, the since line, "Log progress"/"Start reading", "Mark finished" for admins (asks "Mark X finished?" / "It moves to the club's finished books for everyone."); the finish-by row; "Share as picture"; the race line, who passed you this week, and a row per member with their bar, leading to them. "Choose a book ⌄" for admins with a current book: "Add to Up next", "Replace X…". "Up next": rows with ⋯ for admins (share, "Start reading it now", "Remove", which asks) and a share button for members; starting asks in place under the row, with the day. "Finished", "N books", each to its book, the last with "Share how we rated X". A club without books says so. A page that couldn't load says so and never "Nothing lined up".

- [ ] **Step 1:** Tests for owner, member, no current book, nothing up next, twenty finished, large text, targets, the start question kept over a turn, the day's first and last, both pictures offered. Expected: FAIL. **Step 2:** Build. Expected: PASS. Bend three rules, put them back. Commit.

### Task 5: Choosing a book

**Files:** create `A/clubs/ChooseClubBook.kt`, `T/clubs/ChooseClubBookTest.kt`; modify `A/library/FillShelf.kt` (`FinderField` takes the scope), `A/shell/MainScreen.kt`.

**Interfaces:** `ChooseClubBookSheet(clubId, now: Boolean, model: ClubModel, reads: ClubReads, finder: SearchModel, comics, backend, close)`.

Behavior: as the iPhone's `BookSearchSheet` for a club: "Choose the club's book", Books and Comics, your own books when nothing is typed, by hand under the results; then the book with "Reading now" / "Up next" and what that means, "Choose for the club"; Back (the arrow) returns to what was found. "Reading now" over another book asks "Replace X?" unless "Replace X…" was how you got here. A book the club has already says so ("The club is reading this.", "Already up next."), and a finished one may be read again. A found book goes in the catalog only when it's chosen. ✕ with a book typed by hand asks first.

- [ ] **Step 1:** Tests, Review Focus 1 and 3, a turn in each step, no connection, a book that couldn't be added to the catalog. Expected: FAIL. **Step 2:** Build. Expected: PASS. Bend two rules, put them back. Commit.

### Task 6: The club's page leads there

**Files:** modify `A/clubs/{ClubPage,ClubBookCard}.kt`, `T/clubs/ClubPageTest.kt`.

Behavior: under the author "by Jan 8 · 12 days left"; for admins it's a button that opens the day's sheet, or "Set a date"; the standing line has a chevron and leads to Books ("Shows where everyone is"); a row "Books" with `ClubBooks.status`; without a current book "Choose a book" for admins.

- [ ] **Step 1:** Tests for owner and member. Expected: FAIL. **Step 2:** Build. Expected: PASS. Commit.

### Task 7: Home's book-club line

**Files:** create `A/home/CardClub.kt`, `T/home/CardClubTest.kt`; modify `A/home/HomeScreen.kt`, `A/shell/MainScreen.kt`.

**Interfaces (produces):** `CardClubs(backend, copies: none)`: `of: StateFlow<Map<bookId, CardClub>>`, `suspend load(bookId, clubs: YourClubs)`; `CardClub(clubId, line, places, faces)`.

Behavior: on the Continue reading card, under the author beside the cover (under both with large text): the race line when more than one is there, your place as the card shows it, and the line; a tap opens the club. The finish day is asked only without a meeting. Places that couldn't be asked this time stay as they were; who you can't see isn't there. TalkBack: who is where, the line, "Opens the club". The card's own tap still opens the book.

- [ ] **Step 1:** Tests, Review Focus 5. Expected: FAIL. **Step 2:** Build. Expected: PASS. Bend two rules, put them back. Commit.

### Task 8: On a phone, pictures and papers

**Files:** modify `android/phone/.../ClubsPathTest.kt`, `T/clubs/ClubPictures.kt`, `T/home/HomePictures.kt`, `src/domain/app-features.ts` (`club-books`, `club-finish-by`, `home-book-club`), `docs/architecture.md`.

- [ ] **Step 1:** Phone test: the starter chooses the club's book in the app instead of through the API, with a day; puts a second up next; the joiner sees both and the line on Home's card; the starter starts the next one, and the first is in Finished.
- [ ] **Step 2:** Pictures in Paper and Night, one with large text, one wide: the Books page for an owner, the start question, the chooser's two steps, Home's card. Look at each beside the iPhone's.
- [ ] **Step 3:** Everything once: rules, app with pictures, both assembled, website's unit tests, types, lint. Expected: green.
- [ ] **Step 4:** Fresh reviewer, fixes, pull request, auto-merge.

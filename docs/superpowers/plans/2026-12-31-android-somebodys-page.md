# Android friends, second pull request: somebody's page. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** somebody's page shows what they let you see: how much they read, their goal and streak, their bookcase as they arranged it, their books in numbers, and how well your reading matches a friend's.

**Architecture:** `rules/ProfileBookcase.kt` says how somebody's bookcase stands, checked against the website by shared cases. `PeopleBackend.reading(userId)` asks for all of it at once and never fills a gap with a guess. Their books become the Library's own `LibraryView` through the same `Layouter`, so shelves, spines, stacks and keepsakes are drawn by the code that draws yours; what a held book offers is asked of your own library, never of their copy. Stats' numbers pages take a reader.

**Tech stack:** Kotlin, Compose, supabase-kt: what's there already.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md`, part 2 (`view-profile`, `reading-match`). Their page's look, status, Top 8, trophies, guestbook and public page are part 3; Message, Duel and Give to a friend come with parts 7 and 6.

## Global constraints

- What you may see is the database's answer (`profile_access`, `profile_shelf`, `reader_summary`, `reader_goal`), each time the page comes up. When it says less than before, what's left out goes from the screen and from the kept copy.
- Their copy is never changed and never taken for yours: no menu, drag, log or edit works on a row of theirs. A held book of theirs has the menu of your own copy when you have one; without one, holding it does nothing more than a tap.
- Dates they hide never show, also not as a year shelf, "read in" under a cover, or a link to this year's books.
- No button for what a later part brings.
- Without a connection the page shows its last copy with the out-of-date line. Signing out deletes it. Blocking deletes it.
- The iPhone app's words. 48 dp targets, 4.5:1, text that grows, colors from the theme. Only what's on the screen is laid out.
- Nothing about anybody else in a log, a crash report or the usage stats.

## Review focus

- They made their library private, or unfriended you, between two visits: books, numbers, goal and stack pages from before.
- A book of theirs that is also yours: percent, stars, menu and progress must be the right person's in each place.
- 1,500 books, an unknown arrangement or status, a stack without a name, two shelves with one name, a pin that points nowhere.
- A part that failed to load (numbers, goal) must say nothing false: no "0 books", no "isn't shared with you".
- Two people's pages open one over the other, and coming back to the first: folds, open shelf and filter are each page's own.

## Tasks

### Task 1: the rules, with shared cases

**Files:** new `src/domain/shared-cases-profile.ts`; new `rules/ProfileBookcase.kt`; `rules/SharePictures.kt`; tests `ProfileBookcaseTest.kt`, `SharePicturesTest.kt`.

**Produces:**
- `data class ProfileBookcase(by: GroupBy, stackSeries: Boolean, showDates: Boolean, pinned: List<String>)` with `arrangement: LibraryArrangement`, `companion of(arrange, stackSeries, showDates, pinned)`; `fun pinned(sections: List<ShelfSection>): List<ShelfSection>`.
- `data class BigNumber(value: Int, label: String, opens: Opens?)`, `BigNumbers.header(summary, reading: Int, datesShown): List<BigNumber>` (trophies join in part 3); `enum Opens { Books, Year, Reading }`.
- `Moment.Match(friendId: String, named: Boolean)`: request `{"kind":"reading_match","friendId":…,"named":…}`, the words of `READING_MATCH_SHARE`.

- [ ] Cases `profile-arrangement`, `profile-pins`, `match-words`; run `npm run -s cases` and its test.
- [ ] Kotlin tests replay them and fail, then the rules, then they pass. Unknown arrangement: by status. Year with dates hidden: by status.
- [ ] Commit.

### Task 2: asking the database

**Files:** `data/PeopleBackend.kt`, `data/SupabasePeople.kt`, `FakeBackend.kt`; test `SupabasePeopleTest.kt`.

**Produces:** `suspend fun reading(userId: String, zone: ZoneId): TheirReading`; `@Serializable data class TheirReading(books: List<ShelfRow>, shelves: List<MyShelf>, stacks: Map<String, String>, bookcase: TheirBookcase, summary: ReaderSummary?, goal: YearGoalRow?)`; `Someone` gains `canSeeShelf: Boolean`. `StatsBackend.numbers(scope, zone, reader: String? = null)` and `numbersTeaser(zone, reader)`.

- [ ] Tests: one request each of `profile_shelf` (the iPhone's columns, `updated_at` descending, 2,000 at most), `profile_bookcase`, their shelves, `book_stacks`, `reader_summary`, `reader_goal`; `shown_book` becomes the row's book; none of it is asked when `canSeeShelf` is false; one failure fails the answer rather than leaving a gap; no `p_tz` but the zone's name. Fail, build, pass.
- [ ] Commit.

### Task 3: their books on the Library's shelves

**Files:** `library/LibraryView.kt` (`Asked.pinned: List<String>`), `library/BookMenu.kt` (`LocalWhose`), new `friends/TheirBooks.kt`; tests `TheirBooksTest.kt`.

**Produces:** `class TheirBooks { fun view(reading: TheirReading, look: Look): LibraryView }` with `Look(layout, kind, shelf, folded)`; `CompositionLocal LocalOwnCopy: (ShelfRow) -> ShelfRow?` that `Held` and `MoreButton` ask before they build a menu (identity in your own Library, your copy by the book's id on their page, null when you have none).

- [ ] Tests: arranged as they chose, pins first, their stacks in the whole bookcase only, series stacks when they stack series, one shelf in their order, comics alone, an unknown status left out, no year shelf with hidden dates; a held book of theirs offers what your copy offers and names your copy's id; none of yours: no menu. Fail, build, pass.
- [ ] Commit.

### Task 4: the page

**Files:** `friends/PersonModel.kt`, `friends/PersonPage.kt`, new `friends/TheirNumbers.kt`, `friends/TheirBookcase.kt`; `shell/MainScreen.kt`; tests `PersonPageTest.kt`, `PersonModelTest.kt`, `FriendPictures.kt`.

**Consumes:** `shelves(…)`, `shelfRoom`, `coverColumns`, `ShelfMenu`'s look, `LibraryOptions`' look, `GoalRing` of Goals, `NumbersTeaser` rows of Stats.

- [ ] Tests: header numbers (books read, this year, reading now; a zero left out; this year isn't a door with hidden dates); "Reading" with the goal ("12 of 30 books toward their 2026 goal"), "day streak", "days this week", what they read most and "Ana's books in numbers"; "Ana's bookcase" with its shelves; "Ana Reyes's library isn't shared with you."; "Nothing in the library yet."; the open shelf's name over the others, books or comics, covers, spines or list; folds kept on the phone for each reader; what they no longer share goes at the next answer, from the kept copy too; numbers that failed say nothing. Fail, build, pass.
- [ ] Pictures on every size of phone; looked at beside the iPhone's `friend`.
- [ ] Commit.

### Task 5: their stacks, what they read now, and their numbers

**Files:** `shell/Places.kt` (`TheirStackKey(username, stack: StackRef?, kind)`, `NumbersKey(reader)`, `NumbersBooksKey(…, reader)`), new `friends/TheirStackPage.kt`, `stats/{NumbersModel,NumbersPage,NumbersBooksPage}.kt`; tests.

- [ ] Tests: a stack, a series and "Reading now" open with their books and close to the page; a stack that's gone says "This stack is empty."; the numbers' words speak of them ("Ana's books in numbers", "Nothing finished yet"); a kept place from before (no reader) still opens yours; pages open far down (five people deep) don't keep every bookcase in memory: a page's model ends with the page. Fail, build, pass.
- [ ] Commit.

### Task 6: reading match

**Files:** `friends/PersonPage.kt`, `share/SharePicture.kt` (`options`), tests.

- [ ] Tests: "Reading match" shows for a friend whose library you see and for nobody else; the sheet's switch "Show our first names" is off at first and draws again when it changes; the note changes with it; too few books rated by both: the website's words, without a Try again. Fail, build, pass.
- [ ] Commit.

### Task 7: the phone, and the papers

- [ ] `reader.mjs`: the asked reader has a finished and a private book, the stranger keeps their library to friends. `FriendsPathTest`: after accepting, their page shows the finished book and never the private one; the stranger's says it isn't shared.
- [ ] `app-features.ts`: `view-profile`, `reading-match`. `docs/architecture.md`.
- [ ] Full Android check, website tests, both looked at once more; one fresh review; pull request.

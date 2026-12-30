# Android Books in Numbers and Reading Speed Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stats leads to your finished books by rating, genre, author, decade and length, with the books behind every number, and shows your own pages an hour and your quickest reads, as on the iPhone.

**Architecture:** The website counts (`/api/v1/numbers`) and the database measures (`my_reading_speeds`, `my_quickest_reads`), so Android draws their answers. One account-wide model keeps the pages of numbers already seen; the speeds on Stats and on a book's page are asked for again whenever your books come. Only the wording of speeds is a rule here, held to the website's by case files.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, Roborazzi.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 4: `books-in-numbers`, and "Finish times and reading speed (pull request 563) join this part"), `ios/Aurora/Stats/{BookNumbersView,BookNumbersParts,NumbersBooksView,StatsView}.swift`, `ios/Aurora/Services/{BookNumbersAPI,FinishTimesAPI}.swift`, `ios/Aurora/Domain/FinishTimes.swift`, `ios/Aurora/Shelf/{FinishTimesViews,BookDetailView}.swift`, `src/domain/{book-numbers,finish-times}.ts`.

This is the second of part 4's five pull requests.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- Words are the iPhone's in US English. Back arrow on pages. 48 dp targets, 4.5:1 text, text grows with the phone.
- Nothing is counted on the phone: every number, its books, its heading and its line come from the answer.
- No dead buttons. A friend's numbers and everybody else's finish times ("With your people", a club's card, "Priya finished it in 7 days") come with the people stage, where their pages and their readers' profiles are. `finish-times` stays unmarked until then.
- Covers only through `BookCover`; books' rows through `LibraryLine`, with its menu.
- Text is told once by TalkBack: a chart's bar says its name and its count.

## Review Focus

- Nothing finished ever; finished but nothing rated; one year only; all dates unknown (no years, so no choice of year); more than ten genres.
- Picking years quickly: an answer for a year you left mustn't replace the one you picked, and one that failed keeps what shows.
- A book rated or removed while its list is open: the number is gone ("Nothing here now"), or the book stands elsewhere.
- Offline with nothing seen yet, and offline with a page seen before.
- A speed of 0 seconds or without one, an estimate, reading and listening both, a book with a very long title, a bar for one book of many.

---

### Task 1: The words of speed

**Files:** Create `src/domain/shared-cases-finish.ts` (joined in `shared-cases.ts`), `android/rules/.../ReadingSpeed.kt`, `ReadingSpeedTest.kt`.

**Produces:**
- `@Serializable data class BookSpeed(bookId, title, coverUrl: String?, listening: Boolean, pages: Double, seconds: Double, speed: Double?, estimated: Boolean)` and `QuickRead(bookId, title, coverUrl: String?, pages: Int, days: Int)`, with the database's column names.
- `object ReadingSpeed { NOTHING_YET; QUICKEST; BOOKS = 5; pagesAnHour(s): Int; times(speed): String; value(s): String; detail(s): String; label(listening, speed): String; overall(rows): Overall(reading: BookSpeed?, listening: BookSpeed?); aDay(q): String; quick(q): String; courseLine(startedOn, finishOn, today): String? }`
- Cases `speed-book` (`pagesAnHour`, `speedValue`, `speedDetail`, `speedLabel`), `speed-overall`, `speed-quick`, `speed-course` (`courseLine`).

- [ ] Case file, `npm run -s cases`, read the answers. The website's `pagesAnHour` divides by zero seconds; the iPhone says 0, so that stays out of the cases and has a test of its own.
- [ ] Test RED, rule, `/tmp/g.sh :rules:test --tests '*ReadingSpeed*'` PASS, commit.

### Task 2: What's asked

**Files:** Create `data/NumbersRows.kt`; modify `data/StatsBackend.kt`, `data/SupabaseStats.kt`, `FakeBackend.kt`. Test `SupabaseStatsTest.kt`.

**Produces:**
- `NumbersScope(kind, year: Int?)` with `param`, `label`; `NumbersGroup(key, label, books, rated, average: Double?, bar: Double, ids, heading, line)`; `NumbersFact(id, title, detail)`; `NumbersBook(id, title, authors, coverUrl?, rating: Double?, finishedOn?)`; `BookNumbers(scope, years, all, pages, seconds, ratings, genres, authors, decades, length, library)` with `group(chart: NumbersChart, key): NumbersGroup?`; `NumbersTeaser(scope, books, genres, author, average)`; `ReaderNumbers(numbers, datesShown, orders)` with `books(group, order: NumbersOrder): List<NumbersBook>`.
- `StatsBackend.numbers(scope: String?, zone): ReaderNumbers`, `numbersTeaser(zone): NumbersTeaser?`, `readingSpeeds(bookId: String?): List<BookSpeed>`, `quickestReads(): List<QuickRead>`.

- [ ] Tests first, against an answer made by the website's own `bookNumbers()` from its sample shelf (`book-numbers-sample.ts`), written as a case file so it can't drift: it decodes, `group` finds each chart's, `books` follows the website's orders. RED, implement, GREEN, commit.

### Task 3: Your speed and Quickest reads

**Files:** Create `stats/SpeedCards.kt`, `stats/StatsExtras.kt`; modify `stats/StatsPage.kt`, `book/BookModel.kt`, `book/StateCard.kt`, `shell/MainScreen.kt`. Tests `SpeedCardsTest.kt`, `StatsExtrasTest.kt`, `StatsPageTest.kt`, `BookPageTest.kt`, `BookModelTest.kt`.

- `StatsExtras(backend, shelf, zone): ViewModel { speeds: StateFlow<List<BookSpeed>?>; quickest: StateFlow<List<QuickRead>>; teaser: StateFlow<NumbersTeaser?>; suspend fun load() }`: three questions that don't wait for each other; one that fails keeps what was there. Asked when Stats comes on the screen and whenever your books come.
- "Your speed" with "Only you" and a lock: pages an hour reading and listening side by side ("about 62" for an estimate), then five books each under "By book, reading" and "By book, listening", all bars on one scale, each opening its book. Without any: the line that says how to get one. Nothing until it's known.
- "Quickest reads": cover, title, "357 pages in 4 days", "89 a day"; each a `LibraryLine`. Nothing without any.
- On a finished book's page, not a comic's: your pages an hour under where you are with it, "Only you". On one you're reading: "Day 5, on course for 9 days" with a flag, over what's left.

- [ ] Tests first. RED, implement, GREEN, commit.

### Task 4: Books in numbers

**Files:** Create `stats/NumbersModel.kt`, `stats/NumbersPage.kt`, `stats/NumbersParts.kt`; modify `stats/StatsPage.kt`, `shell/Places.kt` (`NumbersKey(scope: String?)`, `NumbersBooksKey(scope, chart, key)`), `shell/MainScreen.kt`. Tests `NumbersModelTest.kt`, `NumbersPageTest.kt`.

- `NumbersModel(backend, shelf, zone): ViewModel` for the account: `page(scope: String?): ReaderNumbers?` from what was seen, `failed(scope)`, `suspend fun load(scope)`. An answer is kept under what was asked and what was answered. Everything is asked again when a page comes back.
- The card on Stats, "Your books in numbers", "See all": up to three genres you read most, your most read author, your average rating.
- The page: the latest year, All time and "Earlier years" (a menu); four tiles; Ratings (ten columns, ½ to 5, the one you give most in the aurora) with "You give most often", "Five stars", "Not rated yet · Rate them"; Genres and Authors, each "Most read" or "Highest rated", five and then all; Decades; Length with formats. Two columns from 600 dp (1,150 at large text). A bar with books opens them.
- The scope picked is kept when the phone turns.

- [ ] Tests first, the five of Review Focus among them. RED, implement, GREEN, commit.

### Task 5: The books behind a number

**Files:** Create `stats/NumbersBooksPage.kt`. Test `NumbersBooksPageTest.kt`.

- The group's heading as the title, its line, "12 books" with the order ("Highest rated", "Latest finish", "Title"), each book as a `LibraryLine` with its stars or "Not rated" and "Finished Mar 2" (with the year in All time), and for an author "Everything by …".
- When the number is gone: "Nothing here now" / "These books are counted somewhere else now. Go back to see where."

- [ ] Tests first. RED, implement, GREEN, commit.

### Task 6: The phone, pictures and lists

- [ ] `BookPathTest`: from Stats to Books in numbers, to the books behind "Books finished", to a book's page and back.
- [ ] `NumbersPictures` (the page, its second half, the books; Stats with the new cards; Night, Paper, largest text, tablet), looked at beside the iPhone's.
- [ ] `app-features.ts`: `reading-speed`, `books-in-numbers` (with a note that a friend's come with the people stage) `android: true`; `android/README.md`.
- [ ] Full Android check, `tsc`, eslint, vitest `src/domain`, unused code. Commit.

# Android: a book and your place in it Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android you can open a book, log where you are, finish it, rate it, read your log, and pick up your current book on Home, with the same result as on the iPhone.

**Architecture:** Rules go in `rules` first, answered by the website's functions where they exist and by ported Swift tests where they don't. One `ShelfModel` for each signed-in person holds the books every screen shows; `BookActions` is the only thing that changes them, shows a change at once and puts it back when it fails. A page's own data (details, log, chapters) lives in a `BookModel` for as long as the page is open.

**Tech Stack:** as the base (`docs/superpowers/plans/2026-12-28-android-base.md`), plus `androidx.lifecycle:lifecycle-viewmodel-navigation3` 2.11.0 (a page's model ends with the page), `androidx.webkit` (last stable), and the website's own reader, `tesseract.js` 7, from npm at build time.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md`, part 1 (approved by Connor, 2026-12-29). The iPhone code named in each task settles what the spec leaves open: words, order, sizes.

## Global Constraints

- Everything in the base plan's Global Constraints still holds: `minSdk` 29, nothing in `ios/`, no website page or migration changes, colors from `Tokens` or the theme, 48 dp targets, 4.5:1 text, text grows with the phone, words are the iPhone app's in US English, no keys committed, nothing personal in a log.
- "Logging takes no more taps than on the iPhone." "Nothing looks saved until the database has said yes, or it is put back visibly."
- "A second tap while a save is running does nothing. When the answer to a save was lost, the app reloads the book before it lets you try again."
- "Progress going backwards: allowed." No queue for logs without a connection: the sheet stays open and keeps what was typed.
- What can be done by holding is also behind a visible button. Back on a form with something typed asks first.
- People, book files, sharing, search, goals and tags are later parts: no dead buttons for them.
- Covers only through `BookCover` with `ShelfRow.coverUrl` or `shown_cover`.

## Review Focus

1. **An answer that never comes back while saving a log.** The book is reloaded; if the log is there, the sheet closes as saved, and it isn't written twice. (Task 6)
2. **Two quick changes to one book** (status twice, stars twice), the first failing after the second was tapped: the page ends on what the database has. (Task 4)
3. **Phone closed by Android with the log sheet or a book's page open:** the page comes back, for the same person only. (Task 5)
4. **A book with nothing known** (no pages, no length, no chapters, no author, no format): every way of logging still explains what it needs. (Tasks 1, 6)
5. **A phone set to German or Arabic:** numbers sent to the database and times typed keep working (`4,5`, Arabic digits), and the app's own numbers stay in US English. (Tasks 1, 6)

## Files

```
src/domain/shared-cases.ts               new cases: durations, log-entry, chapters, chapter-time, timer, finish-moment,
                                         player-text, finish-estimate, series, genres, moods, book-numbers, recent
android/rules/…/rules/
  Durations.kt LogEntry.kt Chapters.kt ReadingTimer.kt FinishMoment.kt PlayerText.kt
  Estimates.kt Series.kt Genres.kt Reviews.kt BookWords.kt Greeting.kt
android/app/…/app/
  data/     BookBackend.kt (interface) BookRows.kt SupabaseBooks.kt SupabaseDoor.kt (shared helpers) Website.kt
  library/  ShelfModel.kt (gains books, stats, change/putBack) BookActions.kt Notes.kt
  book/     BookPage.kt BookHero.kt StateCard.kt AboutBook.kt MoreCard.kt BookModel.kt
            ReviewSheet.kt EditDetailsSheet.kt FinishDateSheet.kt ReadingLog.kt ReaderReviews.kt ChaptersPage.kt ChapterFinder.kt
  log/      LogForm.kt (state) LogSheet.kt PlayerPicture.kt
  timer/    TimerModel.kt TimerBar.kt
  finish/   FinishOverlay.kt
  home/     HomeScreen.kt
  design/   Sheet.kt Rows.kt (switch, menu, select rows) Progress.kt
android/app/src/main/assets/reader/      index.html and reader.js, the page that runs tesseract.js
```

---

### Task 1: Times, places and logs

**Files:** modify `src/domain/shared-cases.ts`; create `Durations.kt`, `LogEntry.kt`, `Chapters.kt`, `ReadingTimer.kt` and a test each. Read: `ios/Aurora/Shelf/LogProgressSheet.swift`, `ios/Aurora/Domain/Chapters.swift`, `src/domain/{progress,chapters,reading-timer}.ts`.

**Interfaces — Produces:**
- `enum class Format(key) { Physical, Ebook, Audiobook }`, `Format.of(key: String?)`
- `object Durations { parse(text): Int?; parseChapterClock(text): Double?; words(seconds): String /* "3h 20m" */; clock(seconds): String /* "14:03" */; hourMinute(seconds): String /* "6:12" */ }`
- `data class Chapter(index, title, startPercent, endPercent, audioStart: Double?, audioEnd: Double?)`; `object Chapters { merge(text, audio, audioSeconds); at(chapters, percent); percentIn(chapter, percent); sameEdition(a, b); percentFromAudio; audioFromPercent; percentFromTime(chapter, ChapterTime, fallback) }`, results as in `chapters.ts`
- `enum class LogMode { Page, Percent, TimeLeft, Listened, Chapter }`; `LogEntry.modes(format): List<LogMode>`, `defaultMode(format, unit)`; `LogEntry.read(input: LogInput): LogResult` (`Ready(LoggedPlace(percent, page, positionSeconds, totalPages, totalSeconds, chapterLabel))` or `Problem(words)`)
- `ReadingTimer.elapsed(startedAt, pausedAt, pausedSeconds, now)`, `minutes(seconds): Int?`, `logFill(minutes): TimerFill(minutes, note)`, `clock(seconds)`, the words of `TIMER_WORDS`

- [ ] Cases from the website's functions, with these inputs in them: durations `"1:02:03"`, `"4:30"`, `"3h 20m"`, `"45m"`, `"3h"`, `"4:75"`, `""`, `"90"`; log entries for each mode with empty, 0, whole, past the end, `"42%"`, 50000 and 50001 pages; chapters for text only, audio only, both of the same count, both different, one chapter, none, and names differing only in "Chapter 1:"; every boundary percent; audio 3% and 3.1% apart; timer paused, running, under 30 s, 240, 241 and 1440 minutes.
- [ ] Replay tests, then the Kotlin. Swift-only rules get tests ported from `LogProgressSheet`'s and `ChaptersTests.swift`: `6:12` is hours and minutes for a whole book and `14:03` minutes and seconds in a chapter; time turns into a percent through the chapters only when `sameEdition`; +10 counts from what's typed, else the last page, and stops at the end.
- [ ] The sentences of `LogProgressSheet.swift` that `LogEntry` says are compared with the file, as `IPhoneWordsTest` does. A typed `4,5` percent is 4.5; Arabic digits read as digits.
- [ ] Commit: `Android: how a log is read, whatever you read in`.

### Task 2: The other rules of a book's page

**Files:** modify `src/domain/shared-cases.ts`; create `Reviews.kt`, `Series.kt`, `Genres.kt`, `Estimates.kt`, `FinishMoment.kt`, `BookWords.kt`, `Greeting.kt`, `PlayerText.kt`; `Bookcase.byRecentActivity`; tests. Read `src/domain/{reviews,series-shelf,genres,stats,finish-moment,book-page,bookcase,shelve,comics,player-screenshot}.ts`, `ios/AuroraTests/{BookPageTests,FinishMomentTests,StatusPicksTests}.swift`.

**Interfaces — Produces:**
- `Reviews.MOODS`, `PACES`, `MOST_MOODS = 5`, `toggle(moods, mood): List<String>`
- `Series.of(SeriesSource): SeriesPlacement?`, `Series.byTitle(entries): Map<String, TitleSeries>`, `Series.edit(source, name, position): SeriesEdit` (`Unchanged`, `Save(name, position)`, `Problem(words)`)
- `Genres.all`, `Genres.of(own, subjects, comicKind)`; `Comics.KINDS`, `kindLabel`, `collectsReadLine`
- `FinishEstimate(remaining, percentPerDay, daysLeft, finishDate)`, `Estimates.finishText(estimate, today)`
- `FinishMoment { Stamp, Confetti, None }` with `ms`, `of(value)`, `plays(...)`, `stampDate(day)`, `confetti(): List<Piece>`
- `BookWords.meta(...)`, `ratingChips`, `headlineRating`, `compactCount`, `readingSpan`, `pagesDelta`, `logSummary`, `moved(status)`, `Greeting.at(LocalDateTime)`
- `PlayerText.rowText(words)`, `PlayerText.read(text, chapters): PlayerReading`
- `StatusPicks` as in `ShelfModel.swift`

- [ ] Cases, replays, then code. The confetti's 36 pieces are the same to four decimals. Commit: `Android: the rules of a book's page`.

### Task 3: Asking for a book, and saving it

**Files:** create `data/BookBackend.kt`, `BookRows.kt`, `SupabaseDoor.kt`, `SupabaseBooks.kt`, `Website.kt`; modify `Backend.kt` (`interface Backend : BookBackend`), `SupabaseBackend.kt`, `Rows.kt`, `FakeBackend.kt`. Test: `SupabaseBooksTest.kt`. Read: `ios/Aurora/Services/{ShelfAPI,SocialAPI,ReadingTimerAPI}.swift`.

**Interfaces — Produces** (all `suspend`, all throw `BackendError`):
- `ShelfRow` gains `bookId, format, totalPages, totalSeconds, spoilerShield, startedOn, review, reviewHasSpoilers, moods, pace, ownSeriesName, ownSeriesPosition, ownGenre, lastActiveAt` and `Book.{subtitle, publishedYear, pageCount, seriesName, seriesPosition, seriesCount, isbn13, comicKind, subjects}`; an old saved copy still reads.
- `BookBackend`: `book(bookId): BookRow?`, `details(bookId)`, `ratings(bookId)`, `stats(zone)`, `chapters(bookId): ChapterLists`, `log(shelfId): List<LogEvent>`, `readerReviews(bookId)`, `privateIds(): Set<String>`, `undoPoint(shelfId): JsonElement`, `undo(shelfId, point)`, `setStatus`, `saveLog(shelfId, NewLog)`, `deleteLog(id)`, `finishEarlier(shelfId, day?)`, `saveCopy(shelfId, CopyChange)`, `removeCopy(shelfId)`, `setPrivate`, `setComicKind`, `addedByMe(bookId)`, `findAudible(bookId, query?)`, `useAudible(bookId, asin)`, `saveChapters(...)`, `timer()`, `startTimer/pauseTimer/resumeTimer/discardTimer`, `logSettings()` (`progress_unit`, `finish_moment`)

- [ ] Tests with recorded answers: each call's method, path, columns and body, `null` written where the iPhone writes it (taking a rating off, moving to Want to read clears `finished_on`); the note trimmed and cut at 1000; minutes 1 to 1440; the website gets the person's own token and never the anonymous one; its 401 renews once; a 404 for a book is `null`, any other failure is an error, never "no book"; one odd row in the log leaves out that row.
- [ ] Implement. `npx vitest run src/lib/shared-reads.test.ts` still passes: every column goes through `Reads`. Commit: `Android: asking for a book and saving it`.

### Task 4: One place that knows and changes your books

**Files:** modify `ShelfModel.kt`; create `BookActions.kt`, `Notes.kt`. Test: `BookActionsTest.kt`, `NotesTest.kt`, `ShelfModelTest.kt`.

**Interfaces — Produces:**
- `ShelfModel.books: StateFlow<List<ShelfRow>?>`, `stats: StateFlow<Stats?>`, `reading`, `upNext`, `byBook(bookId)`, `show(id) { it.copy(…) }`, `gone(id)`, `suspend reload(id)`
- `BookActions(backend, shelf, notes, today)`: `suspend setStatus(row, status)`, `finishToday(row, format, note, minutes)`, `finishEarlier(row, day)`, `log(row, NewLog, change)`, `rate`, `saveReview`, `removeReview`, `setPrivate`, `setSpoilerShield`, `saveDetails`, `remove`, `deleteLog`; each answers `Outcome` (`Saved`, `Failed(words)`, `Busy`)
- `Notes`: `now: StateFlow<Note?>`, `show(text, undo)`, 7 s with Undo and 4 s without; `moment: StateFlow<FinishPlay?>`

- [ ] Tests: a change shows at once and goes back when it fails; two picks on one book where the first or the second fails end on what the database has (`StatusPicks`); a second identical save while one runs is `Busy`; a lost answer reloads the book, and a log found there counts as saved; the undo point is asked for before the move, and a move without one still saves, without Undo; Undo puts the book back and drops the note; changes are written to the phone's copy; an answer after signing out writes nothing; a load that began before a change doesn't bring the old value back; the book's stats are asked again after a log.
- [ ] Commit: `Android: one place that changes your books`.

### Task 5: The book's page

**Files:** create `book/{BookPage,BookHero,StateCard,AboutBook,MoreCard,BookModel}.kt`, `design/{Sheet,Rows,Progress}.kt`; modify `Places.kt`, `MainScreen.kt`, `LibraryScreen.kt`, `BookCover.kt` (small copies: Open Library's `-M` up to 180 px wide), `Tabs.kt` if the bar has to make room. Tests: `PlacesTest`, `BookModelTest`, `BookPageTest`, `BookPagePictures`.

**Interfaces — Produces:** `@Serializable sealed interface OpenedPage : NavKey` with `BookKey(bookId)` and `ChaptersKey(bookId)`; `Places.open(page)`; `BookModel(backend, shelf, bookId)`; `AppSheet(title, close, unsaved, action) { }`; `SwitchRow`, `ActionRow`, `ChoiceMenu`, `AskFirst`.

- [ ] `PlacesTest`: pages opened on a tab are saved and come back for the same person, not for another; a page a newer version wrote is left out; opening the same page twice at once opens it once.
- [ ] `BookModelTest`: the hero and state come from the shelf before any answer; without a connection the page says "Couldn't load the rest of this book." with Try again and keeps what it knows; a slow answer for a page that's closed is dropped; `Book not found`.
- [ ] `BookPageTest`: each status draws its own card and buttons with the iPhone's words; a comic issue says read, not finished; the ⋯ and status menus hold the iPhone's choices, without the later parts'; at 600, 840 and 1150 dp the cards stand as `BookPageLayout` says; at double text nothing is cut and all targets are 48 dp; a cover in the Library opens the page and TalkBack hears a button.
- [ ] Pictures at the four sizes, Night and Paper. Look at each one beside the iPhone's. Commit: `Android: a book's page`.

### Task 6: Log progress

**Files:** create `log/{LogForm,LogSheet}.kt`. Tests: `LogFormTest`, `LogSheetTest`, `LogPictures`.

**Interfaces — Produces:** `class LogForm(row, chapters, settings, lastPage, timed, saved)` (all state, survives rotation), `LogSheet(form, actions, close)`.

- [ ] `LogFormTest`: the format and mode it opens on for each of the four starts; changing format keeps the note; Save without a format says "Pick Paper, Ebook or Audiobook first."; each `Problem` shows on its own field; a page past the end; time left at 0 finishes; the time read as in `ReadingTimer.logFill`; `unsaved` only when something was typed.
- [ ] `LogSheetTest`: opening and saving a page takes three taps and the number; a second tap on Save does nothing; no connection keeps everything typed and says so; a lost answer (Review Focus 1); Back with a typed note asks; the Save button is on screen with the keyboard up at 360x640 and double text.
- [ ] Commit: `Android: log progress`.

### Task 7: The reading timer

**Files:** `timer/{TimerModel,TimerBar}.kt`; `MainScreen.kt`. Tests: `TimerModelTest`, `TimerBarTest`, pictures.

- [ ] Tests: the clock follows the server's times, not when the app was opened; Pause shows at once and goes back on failure; Stop and log pauses, opens the sheet with the minutes, and closing the sheet without saving leaves it paused; a log of that book ends it; starting one on another book follows what `start_reading_timer` answers; coming back to the app asks again; Discard asks first. The bar leaves room under every page's last line. TalkBack isn't told each second.
- [ ] Commit: `Android: the reading timer`.

### Task 8: Finishing

**Files:** `book/FinishDateSheet.kt`, `finish/FinishOverlay.kt`, `library/Notes.kt`'s pill. Tests: `FinishTest`, `FinishPictures`.

- [ ] Tests: "I finished it" plays your style once and offers Undo after it; a date in the past or none plays nothing; today does; a comic issue nothing; with the phone's animations off a still stamp shows; "Finished." is announced; the date picker stops at today; a wrong date changed keeps the rating; the pill never covers the tabs or the timer.
- [ ] Commit: `Android: finishing a book`.

### Task 9: Rate, review, your log, details, private, remove

**Files:** `book/{ReviewSheet,ReadingLog,ReaderReviews,EditDetailsSheet}.kt`, `MoreCard.kt`. Tests per file, pictures.

- [ ] Tests: half a star by the left half and by TalkBack's up and down; the same tap clears; a sixth mood says `MOODS_FULL`; 5000 characters; Remove rating and review asks; a review with spoilers by another reader stays covered until tapped, all of them until you've finished when it's a buddy's; the log's entry shows pages since the one before, percent, chapter, minutes and note, 3 then all, and Delete asks; a private switch that fails goes back with the iPhone's words; Edit details saves only what changed; Remove goes back to where you came from.
- [ ] Commit: `Android: ratings, reviews, your log and a book's details`.

### Task 10: Chapters

**Files:** `book/{ChaptersPage,ChapterFinder}.kt`; `LogSheet` uses the finder. Tests, pictures.

- [ ] Tests: up to four Audible editions with length and narrator; "Use this" while another is saving does nothing; nothing found offers the other search and typing them in; the list editor's saved words with the count the server answers; a server's own error text shows; after a change the page, the log sheet and the place line use the new chapters.
- [ ] Commit: `Android: chapters`.

### Task 11: Home

**Files:** `home/HomeScreen.kt`, `MainScreen.kt`. Tests: `HomeScreenTest`, pictures.

- [ ] Tests: the most recently read book leads (`byRecentActivity`), then Also reading, then ten of Up next; Log progress opens the sheet right there; nothing on the go says so without a dead Add button (the line adds "Books you add on the website or iPhone app show up here." until part 2); the last copy shows without a connection, with the line that says so; two columns from 600 dp; a load that failed isn't an empty Home.
- [ ] Commit: `Android: your current book on Home`.

### Task 12: Read a screenshot of Audible

**Files:** `log/PlayerPicture.kt`, `assets/reader/`, `app/build.gradle.kts` (an Ivy repository for `registry.npmjs.org` limited to `tesseract.js`, `tesseract.js-core` and `@tesseract.js-data/eng`, with checksums; only the smallest engine and the English model are packed). Tests: `PlayerPictureTest`, one in `phone`.

**Approach:** the website's reader itself, in a hidden `WebView` that has only the app's own files: network blocked, no file or content access, a page on `appassets.androidplatform.net`. The picture is made gray, flipped and stretched as in `src/lib/ocr.ts`. So both read alike and nothing leaves the phone.

- [ ] Draw made-up player pictures (light, dark, long titles, 1.5×) with Playwright into `phone`'s assets; the website's reader and Android's give the same `PlayerReading` for each. A picture that isn't one says the iPhone's words; closing the sheet stops the reading; 30 seconds is the most it takes.
- [ ] Correct `audible-screenshot`'s `instead` in `app-features.ts`. Commit: `Android: read a screenshot of Audible`.

### Task 13: On a phone, written down, handed over

- [ ] `MainPathTest` grows: open a book from Library, log page 120 of 310 with a note, see 38% on the page and Home, finish it, undo it, start and stop the timer, read a player screenshot, come back to the open page after Android closed the app. `reader.mjs` gives the reader a book with pages and chapters.
- [ ] The 18 features become `android: true`. `docs/architecture.md`, `android/README.md`, `AGENTS.md` where they say what Android has.
- [ ] All website checks, all Android checks, the phone run twice. Screens beside the iPhone's in one picture. A fresh reviewer reads the branch. Pull request.

## Execution

One session, in order, test first, because each screen leans on names from the task before it; one fresh reviewer at the end.

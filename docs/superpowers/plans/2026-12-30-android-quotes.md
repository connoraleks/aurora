# Android quotes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Save quotes from any book on its page, choose who sees them, see what friends saved without spoilers, post one of yours to a club, and share one as words or as a picture, as on the iPhone.

**Architecture:** The words, a quote's place and what can't be saved are rules in `rules/Quotes.kt`, held to `src/domain/{quotes,quote-card}.ts` by case files. The database decides who sees what (`book_quotes()`), and the app shows what it's sent. A `QuotesModel` per book page asks and changes, and asks again after each change. A quote's picture is one more `Moment`, so it opens in the sheet the other pictures use.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, Roborazzi.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 4: `save-quotes`, `share-quote`), `ios/Aurora/{Shelf/QuoteViews,Services/QuotesAPI,Domain/Quotes}.swift`, `ios/Aurora/Shelf/BookDetailView.swift` (`moreCard`, `quotesRow`), `src/domain/{quotes,quote-card}.ts`, `src/app/api/v1/quote-card/route.ts`, `supabase/migrations/20270112000200_quotes.sql`.

This is the last of part 4's five pull requests.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- Words are the iPhone's in US English. ✕ closes a sheet, a back arrow goes back. 48 dp targets, 4.5:1 text, text grows with the phone.
- Nothing looks saved until the database said yes. Double taps do nothing. A sheet with typed words asks before it closes. After a lost answer the list is asked for again before the same quote is saved twice.
- What's further on than you have read is counted, never shown. What's from a book you haven't started stays covered until you tap.
- Nothing of a quote goes to a log.
- "Your quotes" on your profile comes with profiles in the people stage. "Pin to profile" is there already, since the profile on the iPhone and the website shows it; a quote says "Pinned".
- The iPhone's "Tap the box, then Scan Text" is part of its keyboard. On Android the keyboard has it too where it's Gboard, so the hint says: "Reading on paper? Many keyboards, like Gboard, can scan the passage with the camera."

## Review Focus

- A quote saved when the answer got lost: it must not be there twice after Save is tapped again.
- The place typed three ways (page, percent, chapter), a comma for the decimal, a page past the end, a book whose length isn't known: what's saved is what the fields show, never earlier in the book than that.
- Editing a quote whose place came from the iPhone's reader: its place stays exactly as it is unless you change it.
- The phone turned, or Android closing the app, with the sheet open: every typed word is still there.
- A long quote (1,000 characters, emoji, several paragraphs): the count is the database's, the square picture says it's too long without asking the website, the tall one works.

---

### Task 1: The rules

**Files:** Create `src/domain/shared-cases-quotes.ts` (joined in `shared-cases.ts`), `android/rules/.../Quotes.kt`, `QuotesTest.kt`; modify `SharePictures.kt`.

**Produces:** in `object Quotes`:
- `const val MAX = 1000, NOTE_MAX = 500, LABEL_MAX = 200`; `COVERED = "saved a quote. You haven't started this book."`
- `fun clean(raw: String): String`; `fun length(text: String): Int` (code points)
- `@Serializable data class QuotePlace(val percent: Double?, val label: String?)`; `fun place(percent: Double?, page: Int?, totalPages: Int?, chapter: Chapter?): QuotePlace`; `fun placeText(percent: Double?, label: String?): String?`
- `fun locked(count: Int, next: Double?): String?`; `fun shareText(body, title, authors, link: String? = null): String`; `fun comment(body, note): String`; `fun problem(body: String, percent: Double?, onlyMe: Boolean): String?`
- `fun pageAt(percent: Double, totalPages: Int): Int`; `fun pageIn(label: String?): Int?` (the iPhone's, plain tests)
- `object QuoteCards { fun problem(body: String, shape: PictureShape): String? }`
- `Moment.Quote(body, title, author: String?, coverUrl: String?, bookId: String)` with the iPhone's note, alt, file name and link, and `Moment.problem(shape: PictureShape): String?` (null for the others).

**Cases:** `quote-clean`, `quote-place`, `quote-place-text`, `quote-locked`, `quote-share`, `quote-comment`, `quote-problem`, `quote-card-problem`, `quote-file`.

- [ ] Write the cases and the tests that replay them. RED (no `Quotes`). Implement. `/tmp/g.sh :rules:test --tests '*Quote*'` and the `src/domain` tests pass. Commit.

### Task 2: The database and the picture

**Files:** Create `data/QuotesBackend.kt`, `data/SupabaseQuotes.kt`; modify `Backend.kt`, `SupabaseBackend.kt`, `SupabasePictures.kt`, `FakeBackend.kt`; test `SupabaseQuotesTest.kt`, `SupabasePicturesTest.kt`.

**Produces:**
```kotlin
@Serializable data class SavedQuote(id, userId, body, note: String?, percent: Double?, placeLabel: String?, visibility = "shelf", pinned = false, source = "manual", mine = true, covered = false, username: String?, displayName: String?, avatarUrl: String?)
@Serializable data class BookQuotes(val quotes: List<SavedQuote>, val lockedCount: Int, val nextLockedPercent: Double?)
data class NewQuote(val body: String, val note: String?, val place: QuotePlace, val onlyMe: Boolean)
data class ClubRead(val clubBookId: String, val clubName: String, val status: String)
interface QuotesBackend {
    suspend fun quotes(bookId: String): BookQuotes
    suspend fun addQuote(bookId: String, quote: NewQuote)
    suspend fun changeQuote(id: String, quote: NewQuote)   // GONE when it isn't there
    suspend fun pinQuote(id: String, pinned: Boolean)
    suspend fun deleteQuote(id: String)
    suspend fun reportQuote(id: String, reason: ReportReason, details: String?)
    suspend fun clubsReading(bookId: String): List<ClubRead>
    suspend fun postQuote(clubBookId: String, words: String, percent: Double, label: String?)
}
```
- What each sends: the iPhone's fields, with explicit nulls for a cleared note and place; `book_id` and `source: "manual"` only for a new one; a report twice is the same as once.
- `picture(Moment.Quote)` asks `quote-card` with `{ body, title, author, coverUrl, shape, theme }`.

- [ ] Tests against `PretendService`: every request's path and body, `quotes at most` and pin refusals become `forReader` words, a changed quote that's gone. RED, implement, GREEN, commit.

### Task 3: The model

**Files:** Create `book/QuotesModel.kt`; test `QuotesModelTest.kt`.

**Produces:** `class QuotesModel(backend: Backend, bookId: String) : ViewModel` with `state: StateFlow<QuotesState>` (`mine`, `others` with swear words covered as the reader set, `locked: String?`, `clubs: List<ClubRead>` current first and none upcoming, `known: Boolean`, `failed: Boolean`), `suspend fun load()`, `suspend fun save(id: String?, quote: NewQuote): Outcome`, `pin`, `delete`, `report`, `post`: `Outcome`.
- After an unsure answer (`status == null`) to a new quote the list is asked for first when saving again: when the same words at the same place are among yours and weren't before, that's saved.
- Loads again when your place in the book, its status or its shield changes.

- [ ] Tests for each of these, RED, implement, GREEN, commit.

### Task 4: The sheet that adds or changes one

**Files:** Create `book/QuoteSheet.kt`; test `QuoteSheetTest.kt`.

**Produces:** `QuoteSheet(quote: SavedQuote?, book: QuotedBook, chapters: suspend () -> ChapterLists, save: suspend (NewQuote) -> Outcome, close)`, `data class QuotedBook(title, authors, totalPages: Int?, startPercent: Double?, coverUrl, bookId)`.
- Fields: the passage with its count, Chapter (when the book has any), Page (when its length is known), Percent, note, Only me. Changing one of the three places keeps the others in step as on the iPhone. A place that came with the quote stays as it is until one of them is changed.
- State that has to last stands outside `AppSheet`.

- [ ] Tests: a new one starts where you are; page, percent and chapter in step; a comma; past the end; the kept place; too long; without a place and not Only me; Save off for nothing; closing with typed words asks; turned and closed by Android. RED, implement, GREEN, commit.

### Task 5: The row on the book's page

**Files:** Create `book/QuotesRow.kt`; modify `MoreCard.kt`, `BookPage.kt`, `SharePicture.kt` (a shape that can't hold the passage says so instead of asking), `MainScreen.kt`; test `BookPageTest.kt`, `SharePictureTest.kt`.

**Produces:** the first row of "More", also in a "More" card of its own for a book that isn't in your library: "2 saved", "3 from friends" or "Save a line you love"; yours, "Add a quote", then "From your friends and clubs", covered ones with "Tap to reveal", the locked line. Each quote's menu (its ⋯ and a hold): Share, Share as picture, Copy, Post to a club (asks first), Edit, Pin to profile or Unpin, Delete (asks first), or Report.

- [ ] Tests for the closed row's words, each menu entry, the covered one, a failed load that says so with a way to try again, a private one that can't be pinned. RED, implement, GREEN, commit.

### Task 6: Pictures, the simulated phone and the lists

- [ ] Picture tests of the open row, the sheet and a quote's picture (folded, upright unfolded, large text), looked at beside the iPhone's; the phone test saves a quote, changes it, and has the local website draw it; `save-quotes`, `share-quote` `android: true`; `android/README.md`; `choices.md`; the full check green; commit.

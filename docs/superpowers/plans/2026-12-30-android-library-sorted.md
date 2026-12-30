# Android: your Library, searched, sorted and changed (part 3a) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Android Library can be searched, narrowed, grouped, sorted and folded, shown as covers or a list, and every book in it changed from a menu, alone or several at once.

**Architecture:** The rules (what stands where, in which order, what matches) are plain Kotlin in `rules`, replaying case files made from the website's own functions. One `LibraryModel` holds what you picked and lays your books out by those rules; the screen only draws what it says. All changes go through `BookActions`, which grows bulk changes; tags have a small store of their own.

**Tech Stack:** Kotlin, Jetpack Compose, supabase-kt, Robolectric and Roborazzi, UiAutomator.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 3, lines 60-65 and 98-103). The iPhone app is the second authority: `ios/Aurora/Shelf/{ShelfView,LibrarySheets,Arrangement,Bookcase,BookcaseViews,BookMenu,BookTagsRow,ShelfUndo,SeriesShelf}.swift`.

Part 3 comes as three pull requests. This is the first. **3b**: own shelves (with "My shelves" in Group by and "Add to shelf" in every menu), dragging into your own order, stacks and Stack series. **3c**: spines, shelf styles, keepsakes, cover art. A choice whose half is still missing isn't shown.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- `minSdk` 29. Colors from `Theme`/`Tokens`. Touch targets 48 dp, text 4.5:1, text grows with the phone.
- Words are the iPhone app's, in US English. ✕ closes a menu or sheet, a back arrow only goes back.
- Everything reachable by hold also has a visible button.
- Nothing looks saved until the database said yes or is visibly put back. Double taps do nothing. After a lost answer, reload before trying again.
- People features (Recommend, Lend, Lending and Borrowed shelves) wait for the people stage; "Not tracked yet" for the reader.
- Nothing personal in a log. The repository is public.

## Review Focus

- A library of 2,000 books: typing in the search box and folding stay smooth, nothing is laid out for the whole library at once.
- A filter left on: a tag that no longer has books, a Type when the last comic left. The page must say what's narrowing it and offer Clear, never look like an empty library.
- Books picked for a change that leave the library or the filter meanwhile (another device, an Undo): only books still shown and still there are changed, and the count says so.
- The phone turns, or Android closes the app, while a search, a filter or a selection is open.
- Half of a change to several books fails, or its answer is lost: what's shown is what the database has, and the words say so.

---

### Task 1: The rules of the shelves

**Files:** Create `rules/.../Arrangement.kt`, `rules/.../Sorting.kt`, `rules/.../SeriesShelves.kt`, `src/domain/shared-cases-library.ts`; modify `rules/.../Bookcase.kt`, `src/domain/shared-cases.ts`; test `rules/.../ArrangementTest.kt`.

**Produces:**
- `data class ShelfBook(id, status, updatedAt, finishedOn, title = "", subtitle: String? = null, authors: List<String> = emptyList(), rating: Int? = null, percent: Double = 0.0, libraryPlace: Int = 0, readPlace: Int = 0, comic: Boolean = false, genre: String? = null, series: SeriesPlacement? = null, statedKey: String? = null, seriesName: String? = null)`. `genre` is `Genres.of`'s slug, `seriesName` what a search looks at (your own, else the book's), `statedKey` the series the book names by itself.
- `enum class GroupBy(key, label) { Status, Year, Series, Author, Genre, Shelves }`, `enum class InsideOrder(key, label) { Mine, Recent, Title, Rating }`, `data class LibraryArrangement(by = Status, order = Mine, stackSeries = false)` with `parse(String?)`, `text`, `normalized`, `GroupBy.orders`, `offer(): OrderOffer?` (`why`, `button`, `arrangement`).
- `data class ShelfSection(key, title, ids, series: SeriesNote? = null, count: String? = null)`, `SeriesNote(key, summary, missing: List<MissingBook>)`, `MissingBook(id, title, coverUrl, position)`.
- `Arrangement.sections(books, arrangement, missing: Map<String, List<MissingBook>> = emptyMap(), shelves: List<OwnShelf> = emptyList()): List<ShelfSection>`; `OwnShelf(id, name, bookIds)`.
- `Bookcase.matches(books, query, status, kind): List<ShelfBook>`, `enum class BookKind(key, label) { Books, Comics }`, `Bookcase.offersKind(books, picked)`, `Bookcase.toggleFold(folded: List<String>, key, fold): List<String>` (60 at most), `Bookcase.searchKey(text)`.
- `Sorting.compare(a: String, b: String): Int` and `Sorting.titleKey(title)`: the website's `localeCompare` for what titles and names hold.

- [ ] **Step 1:** Case files from the website's functions: `sorting` (lists of strings through `localeCompare`), `library-arranged` (one library of about 25 odd books through `arrangedSections`, every grouping by every order, with and without `stackSeries`, missing books and shelves), `library-arrangement` (`parseArrangement`, `normalizeArrangement`, `serializeArrangement`, `orderOffer`), `library-filter` (`filterEntries`), `library-kinds` (`offersKindFilter`), `library-folds` (`toggleCollapsed`), `series-summary`. The odd books: accents, leading articles, equal titles and dates, no author, no date, half read places, a series with 2.5, a comic, a genre of your own.
- [ ] **Step 2:** `ArrangementTest` replays them. Run `/tmp/g.sh :rules:test --tests '*ArrangementTest*'`. Expected: doesn't compile, then every case differs.
- [ ] **Step 3:** Write the rules. `byStatus` goes; its callers use `Arrangement.sections`. Unknown statuses are still left out.
- [ ] **Step 4:** Same run. Expected: PASS. `npm run -s cases && git diff --exit-code shared/cases` after committing. Commit.

### Task 2: The rules of tags

**Files:** Create `rules/.../BookTags.kt`; test `rules/.../BookTagsTest.kt`; cases in `shared-cases-library.ts`.

**Produces:** `object BookTags { MAX = 24; PER_BOOK = 10; clean(text); key(tag); problem(typed, onBook): String?; tooLong(typed): Boolean; index(raw: Map<String, List<String>>): TagIndex; knownSpelling(all, typed); suggestions(all, onBook, typed = "", limit = 8); line(tags) }`, `data class TagCount(tag, books)`, `class TagIndex(byBook: Map<String, List<String>>, all: List<TagCount>)` with `with(id, tag, on)`.

- [ ] **Step 1:** Cases `tags-clean`, `tags-problem`, `tags-index`, `tags-suggest`, `tags-spelling` (emoji of several parts, commas, tabs, 24 and 25 characters, two spellings of one tag). Test replays them. Expected: FAIL.
- [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 3: What the service is asked

**Files:** Create `data/LibraryBackend.kt`, `data/SupabaseLibrary.kt`; modify `data/{Backend,Rows,SupabaseBackend}.kt`, test `data/{FakeBackend,SupabaseLibraryTest}.kt`.

**Produces:**
```kotlin
interface LibraryBackend {
    suspend fun tags(): Map<String, List<String>>                      // rpc my_book_tags
    suspend fun addTag(shelfId: String, tag: String)                   // insert book_tags; there already is no failure
    suspend fun removeTag(shelfId: String, tag: String)
    suspend fun seriesBooks(seriesIds: List<String>): List<SeriesBook> // Reads.SERIES_BOOK_COLUMNS, 200 series, 1,000 rows
    suspend fun findGenres(): GenreFill                                // POST me/library/genres
    suspend fun moveBooks(shelfIds: List<String>, status: String): List<MovedBook> // move_books, 100 at a time
    suspend fun undoMoves(moves: List<MovedBook>)                      // the last part first
    suspend fun setFormat(shelfIds: List<String>, format: String?)     // 200 at a time
    suspend fun goodreadsFile(): ByteArray                             // GET me/export/goodreads
}
```
`ShelfRow` gets `libraryPlace`, `readPlace`, `Book.seriesId` (text or number), and `shelfBook(named: TitleSeries?)`.

- [ ] **Step 1:** `SupabaseLibraryTest` against a pretend server, as `SupabaseBooksTest` does: each request's path and body, the parts of 100 and 200, the order of an undo, a failure in the second part (what was moved is returned through `MovedSome(moves, cause)`, so it can be shown and undone). Expected: FAIL.
- [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 4: What the Library shows

**Files:** Create `library/LibraryModel.kt`, `library/TagStore.kt`; modify `library/ShelfModel.kt` (`ShelfState.Books` carries `count`, `read`, `old` only); test `library/{LibraryModelTest,TagStoreTest}.kt`.

**Produces:**
- `class LibraryModel(backend, shelf, tags, copies, userId, kept: SavedStateHandle) : ViewModel()` with `state: StateFlow<LibraryView>`, `search(words)`, `closeSearch()`, `status/kind/tag` setters, `clear()`, `arrange(LibraryArrangement)`, `show(Layout)`, `fold(key)`, `select()/pick(id)/pickAll()/done()`, `shown()` (loads gaps and genres when its grouping needs them), `openTag(tag)`.
- `data class LibraryView(sections: List<SectionView>, query, searching, status, kind, tag, tags: List<TagCount>, offersKind, arrangement, layout, folds: Boolean, total, shown, picked: Set<String>?, findingGenres: Int?, offer: OrderOffer?)`, `SectionView(key, title, count, summary, books: List<ShelfRow>, missing, folded)`, `enum class Layout { Covers, List }`.
- `val LibraryView.filterName: String?` ("Read, Comics"), `fun LibraryView.note(): String` ("“dune”, Read: 1 of 52 books").
- `class TagStore(backend, copies, userId, notes) : ViewModel()`: `index: StateFlow<TagIndex?>`, `load()`, `suspend add(id, tag): Outcome`, `suspend remove(id, tag): Outcome`: shown at once, put back when it didn't save.

How it's grouped, sorted, shown and folded is kept on the phone (`SavedCopies` "library view"); the search, filter and selection come back only after Android closed the app (`SavedStateHandle`). A tag that no book has anymore is let go of. Folding applies to the whole Library only, not in a search or under a status or tag.

- [ ] **Step 1:** Tests: every row of the constraints above; picks that leave the library leave the selection; "Select all" takes what's shown; gaps are asked for once per load of your books and only under Series; genres in turns until `remaining` or `checked` is 0, at most 60, and not again when leaving and coming back while it runs. Expected: FAIL.
- [ ] **Step 2:** Write them. Expected: PASS. Commit.

### Task 5: The Library's page

**Files:** Rewrite `library/LibraryScreen.kt` into `LibraryScreen.kt` (page), `LibraryHead.kt` (rows, notes), `Shelves.kt` (sections as covers and rows), `LibraryOptions.kt` (the sheet); modify `shell/MainScreen.kt`; test `library/{LibraryScreenTest,LibraryOptionsTest}.kt`.

The second row: "All books" and the count, a round search button ("Search your library"), a round options button ("Filter and view", state "Covers, grouped by status", filled while narrowed). Search opens a box in the name's place, with the keyboard up; its ✕ is "Close search", and Back closes it too. Under it the note with Clear, or "Sorted by title" with "Use My order". Section heads fold (state "Collapsed"/"Expanded"). A list row: small cover, title, authors, then your place, stars or the day you finished; it ends in ⋯. The options sheet: Status, Type, Your tags, a line, Show as, Group by, Sort by, Select books; "Clear filter" at the end of its top line; from 560 dp each name beside its choices.

- [ ] **Step 1:** Tests by what TalkBack hears and what a tap does, on a phone, unfolded, and with large text; empty notes: "Nothing in your library matches." with "Try clearing the filter." and "Search everything for “…”" (opens Search with the words). Expected: FAIL.
- [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 6: Series and genres

**Files:** Modify `library/Shelves.kt`; create `library/MissingBook.kt`; test `library/SeriesShelfTest.kt`.

A series' section says "2 of 5 read · Next up: Oathbringer" for its count, numbers its books ("#2"), and ends with a dashed place for each book you don't have: number, title, "Not in your library", "+ Add" (Want to read, through `Adding`). It opens its page and has the adding menu when held. Genre: "Finding genres for 12 books… Shelves fill in as they’re found.", else under "No genre yet" how to set one: "To shelve a book yourself, open it and choose Edit details in its ⋯ menu."

- [ ] **Step 1:** Tests. Expected: FAIL. - [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 7: A book's menu, wherever it stands

**Files:** Create `library/BookMenu.kt`; modify `library/{BooksPage,Shelves}.kt`, `home/HomeScreen.kt`, `search/{SearchRows,SearchScreen,HoldMenu}.kt`, `series/BookSeriesPage.kt`, `author/AuthorScreen.kt`, `book/BookPageLayout.kt` where it says the same, `shell/MainScreen.kt`; test `library/BookMenuTest.kt`.

**Produces:** `LocalBookMenu: ProvidableCompositionLocal<BookMenu?>`; `class BookMenu { fun choices(row: ShelfRow): List<Choice> }`; `@Composable fun Held(row: ShelfRow?, content: @Composable (Hold?) -> Unit)`; `@Composable fun MoreButton(row: ShelfRow)` ("More options for Dune"); `BookMenuSheets(...)` once in `MainScreen`.

The choices, as on the iPhone: Log progress and Finished it today, or for a read book Change finish date…; Move to: the other three (Read… asks when); Share; Remove from library (asks "Remove “X” from your library?" "Its progress history, rating and review go too."). Holding has a long press buzz and its TalkBack action. Search's hold menu for a book that isn't yours gets Share.

- [ ] **Step 1:** Tests: each choice for each status, each place it opens from, the sheet stays when the phone turns, and removing closes the book's open pages. Expected: FAIL. - [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 8: Tags on a book's page

**Files:** Create `book/TagsRow.kt`; modify `book/{MoreCard,BookHero,BookPage}.kt`, `shell/{Places,MainScreen}.kt`; test `book/TagsRowTest.kt`.

Words from `BookTagsRow.swift`. A ribbon or chip opens the Library narrowed to the tag: `Places.tagged(tag)` goes to the Library's first page, at your own books.

- [ ] **Step 1:** Tests. Expected: FAIL. - [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 9: Several books at once

**Files:** Create `library/SelectionBar.kt`; modify `library/{BookActions,LibraryScreen,Shelves}.kt`; test `library/{SelectionTest,BookActionsTest}.kt`.

**Produces:** `BookActions.moveAll(rows, status)`, `setFormats(rows, format: Format?)`, `removeAll(rows)`, each `: Outcome`, each telling a note with Undo where it can go back.

While selecting the head says "Select books" or "3 selected", with "Select all"/"Select none" and ✕ ("Stop selecting"; Back too). The bar floats above the tabs: Move to… (Reading now, Want to read, "Read, date unknown", Didn't finish), ⋯ with Format (each, and "Not set"), and the bin ("Remove 3 books from your library?" "Their progress history, ratings and reviews go too."). Notes: "Moved 3 books to Read", "Set 3 books to Paperback" as the iPhone's format names, "Took the format off 3 books", "Removed 3 books".

- [ ] **Step 1:** Tests, with a part that fails and an answer that's lost. Expected: FAIL. - [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 10: Your library as a file

**Files:** Create `shell/LibraryFile.kt`; modify `shell/YouPage.kt`; test `shell/LibraryFileTest.kt`.

On You: "Library for Goodreads (CSV)", with "Preparing…" while it's made, then the phone's own "save as" page with `book-worms-library-2026-12-30.csv`, then the note "Saved. Goodreads, StoryGraph and Hardcover can import it." The file is made before the page opens, so no connection leaves no empty file: "Couldn't prepare your library. Try again."

- [ ] **Step 1:** Tests. Expected: FAIL. - [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 11: Pictures, the simulated phone, and the list of features

**Files:** `library/LibraryPictures.kt`, `android/phone/reader.mjs`, `phone/.../PhoneTest.kt`, `src/domain/app-features.ts`, `android/README.md`.

- [ ] **Step 1:** Pictures in the four sizes: grouped by series as covers, a list with a filter, the options sheet, a selection, a book's menu, a book page's tags. Look at every one before recording it.
- [ ] **Step 2:** The phone run searches the Library, groups by Series, moves two books at once and undoes it, and tags a book.
- [ ] **Step 3:** `android: true` for `library-search`, `library-sort`, `library-filter`, `library-fold`, `series-shelf`, `library-undo`, `tags`, `export-library`. `library-group`, `library-views`, `library-select` and `book-menu` wait for 3b and 3c.
- [ ] **Step 4:** `/tmp/full.sh`, `npm run cases`, `npx tsc --noEmit`, `npx eslint src/domain`, `npx vitest run src/domain`. Expected: all pass, nothing left changed. Commit.

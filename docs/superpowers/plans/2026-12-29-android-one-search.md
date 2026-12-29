# One Search and Series Pages on Android: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Search on Android becomes what it is on the iPhone since pull request 574: one list with the best of every kind, a pill per kind, series among them, and a page for a series that adds its missing books at once.

**Architecture:** The ranking and the series rules are the website's (`src/domain/top-results.ts`, `src/domain/series-search.ts`), mirrored in `android/rules` and replayed from shared cases. The app asks two routes that exist already (`GET /api/v1/series/search`, `GET /api/v1/series/books`). `SearchScreen` keeps its box, its model and its place, and gets new results; `BookSeriesPage` is new.

**Tech Stack:** Kotlin, Compose, kotlinx.serialization, Roborazzi, the shared case files.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md`, part 2, and the iPhone's `ios/Aurora/Search/{SearchView,SearchRows,SeriesView}.swift` as merged in 574. Rule: nothing can be done in one app that can't be done in the other.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; 48 dp targets; 4.5:1 text; text grows with the phone; words are the iPhone app's in US English.
- No changes to the iPhone app, website pages or database. No dead buttons for later parts.
- Everything reachable by holding also has a visible way.
- Nothing looks saved until the database said yes; double taps do nothing; books are added only through `upsert_book()`.
- A catalog that doesn't answer: the rest shows, with a line naming what's missing.
- Case files come from the website's code before each shared rule's Kotlin.

## Left for later, on purpose

- People and clubs in the list, "Your friends are reading" and "Recommend to a friend": the people stage.
- "Add to a shelf" in the menu, and the whole menu of a book of yours (⋯): part 3, which brings shelves and the book menu. Until then `add-from-search` stays off in the feature list, and a book of yours in the list just opens.
- "Import a book, comic or audiobook" (a file): the reader stage.

## Review Focus

- The order while answers arrive: rows must not jump back to an older answer, and a tap must do what the row under it says.
- A series named by two authors: its page and its key keep them apart.
- Adding many books when some fail or the page is left: what was added counts, and it's said.
- A shelf that hasn't loaded yet: nothing of yours is offered as missing. The button to add the rest waits.
- Large text and a phone on its side: the + and "Reading it now?" stay reachable.

---

### Task 1: The rules

**Files:** Create `android/rules/src/main/kotlin/live/bookworms/rules/{TopResults,SeriesSearch}.kt`; modify `AuthorSearch.kt` (`Author.reads: Int? = null`), `src/domain/shared-cases-find.ts`; test `android/rules/src/test/kotlin/live/bookworms/rules/{TopResultsTest,SeriesSearchTest}.kt`.

**Produces:**
- `enum class TopKind { Library, Series, Book, Author, Comic, Club, Person, Place }`, `data class TopEntry<T>(item, score: Int, own: Boolean = false)`, `data class TopGroup<T>(kind, entries)`
- `object TopResults { fun <T> list(groups): List<T>; fun foundScore(query, title, others): Int; fun authorScore(query, author: Author): Int; fun authorOfTop(fits: List<Int>, titles: List<Pair<Int, String?>>): String?; fun withAuthorOfTop(authors: List<TopEntry<Author>>, name: String?, make: (String) -> Author): List<TopEntry<Author>> }`
- `@Serializable data class BookSeries(key, name, author: String?, count: Int, books: List<Cover>, libraryCount: Int = 0)` with `BookSeries.Cover(title, authors, coverUrl)`
- `object SeriesSearch { const COVERS = 3; ADD_ASKS = 10; ADD_MOST = 60; fun rank(query, list, limit = 8); fun library(query, shelf: List<AuthorCopy>, limit = 12); fun merge(mine, catalog, limit); fun line(series); fun space(name, author: String?, shelf: List<AuthorCopy>, found: List<FoundBook>): SeriesSpace; fun countLine(books: Int, mine: Int); fun addRestLabel(mine: Int, missing: Int): String?; fun numbered(tile: AuthorTile): String }`, `data class SeriesSpace(tiles)` with `mine: Int`, `missing: List<AuthorTile>`

- [ ] Cases `top-results`, `top-found`, `top-author-score`, `top-writer`, `series-rank`, `series-library`, `series-merge`, `series-line`, `series-space`, `series-add-rest` in `shared-cases-find.ts`, each answered by the website's function
- [ ] Kotlin tests that replay them; run, expect "unresolved reference"
- [ ] The Kotlin; `/tmp/g.sh :rules:test` passes; commit

### Task 2: Asking the website

**Files:** Modify `data/FindBackend.kt`, `data/FindRows.kt`, `data/SupabaseFinding.kt`, the tests' `FakeBackend`; test `data/SupabaseFindingTest.kt` (or where the other routes are tested).

**Produces:** `suspend fun searchSeries(query: String): List<BookSeries>`, `suspend fun seriesBooks(name: String, author: String?): SeriesAnswer(name, author, books)`.

- [ ] Tests: each asks its route with its words, reads an answer with fields left out, and turns a 503 into `BackendError`; RED, GREEN, commit

### Task 3: Adding several books at once

**Files:** Modify `library/Adding.kt`; test `library/AddingTest.kt`.

**Produces:** `suspend fun addAll(books: List<FoundBook>): Outcome` to Want to read, four at a time; every one that worked is in `known`; the note says "Added 5 books to Want to read"; with some failed it says "Added 3 of 5 books. Try the rest again."; with none it fails. A second call while it runs is `Busy`. It goes on when the page goes.

- [ ] Tests for each sentence above; RED, GREEN, commit

### Task 4: The model asks for series

**Files:** Modify `search/SearchModel.kt`; test `search/SearchModelTest.kt`.

**Produces:** `SearchScope { Top("Top Results"), Books, Series, Comics, Authors }`; `FoundNow.bookSeries: List<BookSeries>`, `bookSeriesAre: Looking`; the comics' lists are named `comics` and `issues`. Series wait 500 ms, from three letters, in Top and Series. A failure in Top isn't asked again there.

- [ ] Tests, RED, GREEN, commit

### Task 5: The list

**Files:** Create `search/TopList.kt` (`internal sealed interface TopRow`, `internal fun topRows(...)`: pure, tested without Compose); modify `search/SearchScreen.kt`, `search/SearchRows.kt`, `design/BookCover.kt` or a new `design/SeriesStack.kt`; test `search/TopListTest.kt`, `search/SearchScreenTest.kt`, `search/SearchPictures.kt`.

- Top Results: one panel; each row's picture in a column as wide as a cover; the line starts with the kind ("Book · Frank Herbert · 1969", "Series · Frank Herbert · 6 books · 1 in your library"). A book of yours says "In your library". Under it "Can't find it? Add it by hand" and Google's line. Nothing yet: a wait. Nothing at all: "Nothing matches “…”. Try fewer words, or add a book by hand."
- A book added from the list stays where it was.
- When authors, series or comics didn't answer, their own pill says so and asks again.
- Before typing, in Top: Recent, then "Add another way" with import and by hand.
- Search opened from the Library's + starts in Top Results.
- [ ] Tests, RED, GREEN, pictures looked at, commit

### Task 6: Holding a book

**Files:** Create `search/HoldMenu.kt`; modify `search/SearchRows.kt`; test `search/SearchScreenTest.kt`.

- Holding a catalog book that isn't yours opens: Want to read, Reading now, Read, See the book. TalkBack hears "More ways to add". Its page has all of them behind visible buttons.
- [ ] Tests, RED, GREEN, commit

### Task 7: A series' page

**Files:** Create `series/BookSeriesModel.kt`, `series/BookSeriesPage.kt`; modify `shell/Places.kt` (`BookSeriesKey(name, author)`, `@SerialName("book series")`), `shell/MainScreen.kt`; test `series/BookSeriesModelTest.kt`, `series/BookSeriesPageTest.kt`, `series/BookSeriesPictures.kt`.

- Header: three covers, name, "Series · author" (opens the author), "6 books · 1 in your library". Rows: "2. Dune Messiah", its year, your status, +, "Reading it now?".
- "Add the other 4 books" adds up to 60, and asks first above 10. It waits for your shelf and the catalog.
- "Couldn't load the whole series. Try again in a moment." with Try again; "Loading the rest of the series…"; "No books found."
- [ ] Tests, RED, GREEN, pictures looked at, commit

### Task 8: The feature list, the simulated phone, the records

- `src/domain/app-features.ts`: `search` and `series-page` on Android.
- `FindPathTest` finds its book in Top Results, and opens a series and adds the rest (the made-up catalog in `e2e/outside-world.mjs` has one, or gets one).
- [ ] Full Android check, website tests, review, pull request

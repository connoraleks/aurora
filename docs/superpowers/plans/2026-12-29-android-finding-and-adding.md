# Android: finding and adding books Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android you can search for any book, author or comic, add it however you've read it, bring a whole library in from another app, and find what to read next, with the same result as on the iPhone.

**Architecture:** Rules go in `rules` first, answered by the website's functions where they exist and by ported Swift tests where they don't. `FindBackend` joins `BookBackend` behind the one `Backend`. `Adding` is the only thing that puts a book in the library; it works on the same `ShelfModel` and `Notes` as `BookActions`. Each page has a model that lives as long as the page is open; search, Discover and the import live as long as someone is signed in.

**Tech Stack:** as part 1. No new library.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md`, part 2 (approved by Connor, 2026-12-29). The iPhone code named in each task settles what the spec leaves open: words, order, sizes.

## Global Constraints

- Everything in part 1's Global Constraints still holds (`docs/superpowers/plans/2026-12-29-android-book-and-place.md`).
- "Books are added only through `upsert_book()`, `import_book()` or the website's routes, never straight into `books`."
- "A catalog that doesn't answer: the rest of the search shows, with a line that names what's missing."
- "People, clubs and pages of the app that don't exist yet join [search] as their stages arrive": no scope, button or menu entry for them.
- Shop links are behind `Shops.SHOWN = false`: Google Play's rules on links to outside purchases aren't settled for third-party stores. Free and library copies show everywhere. The website is never asked for the US storefront while it's off.
- A free ebook opens its page at Project Gutenberg until Android has a reader (stage 3).

## Review Focus

1. **Typing on while an answer is under way:** an old answer never replaces a newer one, and a quick answer never replaces the full one. (Task 5)
2. **Adding the same book twice,** by two taps, from two places, or after a lost answer: one copy, and a note that says where it is. (Task 4)
3. **An import cut off halfway** (no connection, the phone put away, the app closed by Android): what's in stays in, the page says how far it got, and the same file again adds nothing twice. (Task 12)
4. **A person with nothing:** no books, no tastes, no author found, a book without an author or cover: every page says what to do next. (Tasks 5 to 9, 13)
5. **Leaving a page while it saves** (favorite, tastes, a dismissal): the change lands or is visibly put back when you return. (Tasks 6, 7)

## Files

```
src/domain/shared-cases-find.ts          the cases of this part
android/rules/…/rules/
  SearchMatch.kt AuthorSearch.kt AuthorPage.kt Shelving.kt Comics.kt PickVote.kt
  Discovery.kt Awards.kt GetACopy.kt ImportWords.kt
android/app/…/app/
  data/     FindBackend.kt FindRows.kt SupabaseFinding.kt Website.kt (post a file, repeated questions)
  library/  Adding.kt AlreadyReadSheet.kt AddByHand.kt
  search/   SearchScreen.kt SearchModel.kt SearchRows.kt ComicSheet.kt AuthorPage.kt AuthorModel.kt
  discover/ DiscoverScreen.kt DiscoverModel.kt DiscoverCards.kt TuneSheet.kt MoreLikeThis.kt NextRead.kt
  awards/   AwardsPage.kt AwardPage.kt
  pick/     PickVotePage.kt
  book/     GetACopyCard.kt ComicCard.kt AwardLines.kt
  importing/ ImportPage.kt ImportModel.kt
  home/     GettingStarted.kt
```

---

### Task 1: The rules of searching and shelving

**Files:** create `src/domain/shared-cases-find.ts` (`FIND_CASES`, joined into `SHARED_CASES`), `SearchMatch.kt`, `AuthorSearch.kt`, `Shelving.kt` and tests. Read `src/domain/{search,author-search,shelve}.ts`, `ios/AuroraTests/SearchMatchTests.swift`.

**Interfaces — Produces:** `SearchMatch.{MIN_QUERY, MIN_LOOKUP = 3, words, score, library(books, query), places(query), withoutShown(results, shown), remember(recent, query)}`; `AuthorSearch.{key, match, inLibrary, merge, line, byAuthor, isOpenLibraryKey}`; `Shelving.{notice(was, now), LABELS}`.

- [ ] Cases: accents, punctuation, two words in the other order, a word inside a word, one letter, 101 letters, a query of spaces; authors with initials, the same author twice, an author with 0 and 1 books; every pair of statuses.
- [ ] Replay tests seen failing, then the Kotlin; `SearchMatchTests` ported. Places are the ones Android has: import, discover, awards.
- [ ] Commit: `Android: how search finds and what adding says`.

### Task 2: The other rules of this part

**Files:** add to `shared-cases-find.ts`; create `AuthorPage.kt`, `Comics.kt`, `Discovery.kt`, `PickVote.kt`, `GetACopy.kt`, `Awards.kt`, `ImportWords.kt` and tests. Read `src/domain/{author-page,comics,discovery,pick-vote,get-a-copy,awards,imports}.ts` and `ios/AuroraTests/{AuthorPageTests,DiscoverTests,PickVoteTests,GetACopyTests,ComicSeriesAddTests}.swift`.

**Interfaces — Produces:** `AuthorPage.{space, SORTS, sorted, placeInSeries, tileLabel, upNext, spoken, life}`; `Comics.{label, seriesTitle, addedMessage, collectsReadLine, seriesLine, issuesThrough}`; `Discovery.{LENGTHS, dismissedNote, puttingBack(before, now, key), POPULAR_GENRES}`; `PickVotes.{MIN, MAX, LENGTHS, showsCounts, leaders, votesLabel, timeLeft, result, problem, address}`; `CopyList.shown(purchaseLinks)`; `Awards.readLine`; `ImportWords`.

- [ ] Cases first, with: an author with a series half read, all read, none known; a series with holes and half numbers; a vote with a tie, no votes, one vote, ended; 0, 1 and many issues.
- [ ] Replay and ported tests seen failing, then the Kotlin. Commit: `Android: the rules of authors, comics, picks and awards`.

### Task 3: Asking the database and the website

**Files:** create `FindBackend.kt`, `FindRows.kt`, `SupabaseFinding.kt`; modify `Backend.kt`, `Website.kt`, `FakeBackend.kt`; tests `FindRowsTest`, `WebsiteTest`.

**Interfaces — Produces:** `interface FindBackend` with one function for each route and rpc read for this part, named for what it does: `search(query, quick)`, `searchAuthors`, `searchComics`, `authorBooks(name, key, all)`, `setFavorite`, `portraits(names)`, `upsertBook(FoundBook): String`, `shelve(bookId, status, pages)`, `discover(genre, length, quick)`, `moreLike(title, authors, bookId, workId)`, `dismissals()`, `dismiss(…)`, `bringBack(key)`, `tastes()`, `saveTastes(…)`, `awards()`, `award(slug, …)`, `copies(bookId)`, `pickVote()`, `startPickVote`, `closePickVote`, `deletePickVote`, `addComic`, `comicIssues`, `catchUp`, `imports()`, `readImport(name, bytes)`, `startImport`, `importRows`, `finishImport`, `undoImport`, `settleCheck`, `refreshCovers`.

- [ ] Row tests decode an answer of each route copied from the route's own types, with every field that can be null left out. `WebsiteTest`: a file's bytes go as they are; a question asked twice goes twice; an import has 120 s; a sentence the website sends is the one shown.
- [ ] Commit: `Android: ask for books, authors, awards and imports`.

### Task 4: Adding a book

**Files:** create `Adding.kt`, `AlreadyReadSheet.kt`, `AddByHand.kt`; modify `BookPage.kt`, `ShelfModel.kt`; tests `AddingTest`, `BookPageTest`, `AlreadyReadSheetTest`. Read `SocialAPI.swift` 1770-1940, `AlreadyReadSheet.swift`, `BookDetailView.swift` 490-545.

**Interfaces — Produces:** `class Adding(backend, shelf, actions, notes, scope)` with `add(book: FoundBook, status)`, `addKnown(bookId, title, status)`, `alreadyRead(…, day: LocalDate?, rating)`, `open(book): String?` and `busy: Set<String>`.

- [ ] Tests: a new book is added and noted; the same status says "Already in …"; another status moves it and says so; `finished` moves through `finishEarlier`; two taps make one request; a lost answer reads the library before saying anything; a refusal shows the reason and nothing in the library.
- [ ] The page of a book you don't have shows "Want to read", "Reading now", "Already read"; the sheet with and without a day, and with stars. Back with something chosen asks first.
- [ ] Commit: `Android: add a book, whichever way you've read it`.

### Task 5: Search

**Files:** create `SearchScreen.kt`, `SearchModel.kt`, `SearchRows.kt`; modify `MainScreen.kt`; tests `SearchModelTest`, `SearchScreenTest`. Read `ios/Aurora/Search/{SearchView,SearchRows}.swift`.

- [ ] Model tests with a test clock: 300 ms before books and authors, 700 ms before comics; the quick answer shows, the full one replaces it, never the other way; an older question's answer is dropped; one catalog failing leaves the rest with its line; "Nothing matches" only when all have answered.
- [ ] Screen: scopes All, Books, Authors, Comics; recents kept for each person and cleared on sign-out; places; "Want to read" then "Reading it now?"; add by hand; the catalogs' credit lines.
- [ ] Commit: `Android: search for books, authors and comics`.

### Task 6: An author's page

**Files:** create `AuthorPage.kt`, `AuthorModel.kt`; modify `Places.kt` (`OpenedPage.bookId` can be null), `BookHero.kt` (names open the page), `MainScreen.kt`; tests. Read `ios/Aurora/Search/{AuthorView,AuthorCards}.swift`.

- [ ] Your books show at once, the catalog's as they come, the rest behind "Show all N"; the favorite changes at once and goes back when refused; every note of the iPhone's page; a page kept when Android closes the app.
- [ ] Commit: `Android: an author's page, and favorite authors`.

### Task 7: Discover

**Files:** create `DiscoverScreen.kt`, `DiscoverModel.kt`, `DiscoverCards.kt`, `TuneSheet.kt`, `MoreLikeThis.kt`; modify `LibraryScreen.kt`, `BookPage.kt`, `AboutBook.kt` (a genre opens Discover on it); tests. Read `ios/Aurora/Library/DiscoverViews.swift`, `ios/Aurora/Services/DiscoverAPI.swift`.

- [ ] Rows, strips with "See all N", filter by genre and length, "Tune your picks", new marks, adding from a cover, and the menu with every reason. A dismissed book leaves at once and "Undo" puts it back where it was in every row.
- [ ] "More like this" on a book's page and as its own page.
- [ ] Commit: `Android: Discover, and more like a book you loved`.

### Task 8: Awards

**Files:** create `awards/AwardsPage.kt`, `AwardPage.kt`, `book/AwardLines.kt`; tests. Read `AwardViews.swift`, `AwardsAPI.swift`.

- [ ] The list, an award year by year and all winners, prize and decade; a new prize clears the decade; your own books marked; a book's award opens that year. Commit: `Android: awards, and the ones a book has won`.

### Task 9: Help me pick

**Files:** create `pick/PickVotePage.kt`; tests. Read `PickVoteViews.swift`, `PickVoteAPI.swift`.

- [ ] Two to four of your own books that aren't private, how long, the link to share and copy, the votes, "End it now" and "Delete" that ask first. Commit: `Android: let friends pick your next book`.

### Task 10: Get a copy

**Files:** create `book/GetACopyCard.kt`; modify `BookPage.kt`, `MoreCard.kt`; tests. Read `GetACopyCard.swift`.

- [ ] The card for a book not started and the row in More after; free and library copies; shops only when `Shops.SHOWN`; tests for both settings, and that no `storefront` is sent. Commit: `Android: get a copy, free or from your library`.

### Task 11: Comics

**Files:** create `search/ComicSheet.kt`, `book/ComicCard.kt`; tests. Read `SearchRows.swift` (comics), `ComicPanel.swift`, `ComicsAPI.swift`.

- [ ] A series and an issue open a sheet; the whole series added read or wanted; "Mark earlier issues read"; the book page's card with catch-up through an issue and on a day; what it collects. Commit: `Android: comics, one issue or the whole run`.

### Task 12: Import

**Files:** create `importing/ImportPage.kt`, `ImportModel.kt`; tests. Read `ImportBooksView.swift`, `ImportsAPI.swift`.

- [ ] Model tests: a file read, a file refused with the website's sentence, one too big, batches of 20 in order, one retry after 2 s, stopped halfway and gone on with, undo that asks first, the checks answered.
- [ ] The page keeps the screen on while it runs and lives on when you look at another tab. Commit: `Android: bring your books from another app`.

### Task 13: Getting started, and what's next on Home

**Files:** create `home/GettingStarted.kt`, `discover/NextRead.kt`; modify `HomeScreen.kt`, `LibraryScreen.kt` (My books and Discover, and +); tests. Read `HomeView.swift`.

- [ ] "Add a book you're reading" and the import line while there are no books, the ✕ remembered for each person; "Find your next read" with three; "Nothing on the go" with "Add a book". The line about the website and iPhone goes. Commit: `Android: getting started, and your next read`.

### Task 14: Shown, checked, handed over

- [ ] Pictures of every new screen, light and dark, small and large, 200% text; beside the iPhone's in `/mnt/project-files/android-finding-and-adding/`.
- [ ] Phone run: search a book and add it; import a small file; both seen in the Library.
- [ ] `android: true` on the 16 features; `docs/` and `android/README.md` as they are now.
- [ ] Everything in `AGENTS.md`'s checks; a fresh reviewer; one fix pass; the pull request with auto-merge.

**Execution:** inline, as part 1, with one fresh reviewer at the end.

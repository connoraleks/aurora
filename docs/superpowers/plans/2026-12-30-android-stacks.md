# Android: stacks (part 3c) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android books can be stacked: several of one status under one name, opened on a page of their own, renamed, taken out of and taken apart, and every series can stack by itself.

**Architecture:** The rules lay stacks into the Library's shelves after they're cut (`Stacks.layout`, from `libraryLayout` in `src/domain/bookcase.ts`). Which stack a book is in comes with its row (`stack_id`, `stack_position`), so `ShelfModel` shows changes to it like any other; `StackStore` holds only the names and does the saving. A stack opens as a page on the tab, drawn with the Library's own grid.

**Tech Stack:** Kotlin, Jetpack Compose, supabase-kt, Robolectric and Roborazzi, UiAutomator.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 3). Second authority: `ios/Aurora/Shelf/{StackView,SeriesStackView,StackMenu,BookMenu,BookcaseViews,LibrarySheets,ShelfModel,Bookcase}.swift`, `ios/Aurora/Services/ShelvesAPI.swift`.

Part 3c of the last plan was dragging and stacks together. This is stacks, with a button or menu for everything. **3d**: dragging (your own order, onto a shelf's name or another shelf, onto a book to stack them, out of a stack), and moving a book in your order without dragging. **3e**: spines, shelf styles, keepsakes, cover art.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- `minSdk` 29. Colors from `Theme`/`Tokens`. Touch targets 48 dp, text 4.5:1, text grows with the phone.
- Words are the iPhone app's, in US English. ✕ closes a menu or sheet, a back arrow only goes back.
- Everything reachable by hold also has a visible way in the same place.
- Nothing looks saved until the database said yes or is visibly put back. Double taps do nothing. After a lost answer, reload before trying again.
- No words about dragging until 3d. No dead buttons.
- In the code `shelfId` is a copy's id, `stackId` a stack's, and `mine` a shelf of your own.

## Review Focus

- A stack changed elsewhere (renamed, taken apart, a book removed or finished on another device): the tile, its page and its count never show what isn't there, and a page whose stack is gone closes with a word.
- A stack whose answer is lost: no second stack of the same books.
- A book in a stack changes status, or is removed, by any of the ways the app has (menu, log sheet, finish, selection): it leaves the stack, and one left alone stands by itself again.
- A search, a filter or picking several with stacks there: every match shows, "Select all" and the counts cover the books inside a stack.
- Stacks across years and in "elsewhere" lines, with folded shelves, at the largest text and in the list.

---

### Task 1: The rules of stacks

**Files:** Modify `src/domain/shared-cases-library.ts`, `shared/cases/*` (generated), `rules/.../Arrangement.kt` (`ShelfBook` gets the stack). Create `rules/.../Stacks.kt`, test `rules/.../StacksTest.kt`.

**Interfaces — Produces:**
- `ShelfBook.stackId: String?`, `ShelfBook.stackPlace: Int` (0 is unplaced, as in the database).
- `sealed interface OnShelf { Book(id); Stack(ref: StackRef, name, ids) }`, `sealed interface StackRef { Own(id); OfSeries(key) }`, `data class Elsewhere(ref, name, count, home: String)`.
- `data class StackedShelf(val on: List<OnShelf>, val elsewhere: List<Elsewhere>)`.
- `object Stacks { fun layout(sections: List<ShelfSection>, books: Map<String, ShelfBook>, names: Map<String, String>, stackSeries: Boolean): List<StackedShelf>; fun order(books: List<ShelfBook>): List<ShelfBook>; fun years(books): String?; fun name(books): String; fun sharedSeries(books): String?; fun elsewhere(it: Elsewhere, alone: Boolean, home: String?, kind: BookKind?): String; fun fan(back: Int): Fan(scale, shift, tilt) }`

- [ ] Case files first, from the website's own functions: `stack-layouts` (own stack in one shelf; across two years; one book showing alone; own stack on a non-status shelf stays apart; Stack series on Status, Author, Genre and Shelves; not on Reading now; a stack of your own that is a series gives way; a book whose stack has no name), `stack-orders` (series, read, neither, partly placed), `stack-words` (names, years over a century, elsewhere lines alone and not). Run `npm run -s cases`.
- [ ] `StacksTest` replays them. Expected: doesn't compile, then with stubs FAIL.
- [ ] Implement. Expected: PASS, and every rules test.
- [ ] Commit.

### Task 2: Stacks at the database, and the store

**Files:** Modify `data/{Backend,ShelfRow…,SupabaseShelves}.kt`, `library/ShelfModel.kt`, `library/BookActions.kt`; create `library/StackStore.kt`. Test `data/SupabaseStacksTest.kt`, `library/StackStoreTest.kt`, `library/BookActionsTest.kt`.

**Interfaces — Produces:**
- `Backend.stacks(): Map<String, String>`, `Backend.automaticStackNames(): Map<String, String>` (website `/api/v1/stacks`), `stackBooks(ids, name: String?, into: String?): String`, `unstack(ids)`, `renameStack(id, name: String?)` (null names it after its books again), `deleteStack(id)`, `reorderStack(id, ids)`.
- `ShelfRow.stackId`, `ShelfRow.stackPlace`, mapped to `ShelfBook`.
- `ShelfModel` leaves no stack of one: `leavesStacks(ids)` is part of what a change of status, a removal and `unstack` show at once.
- `StackStore(backend, copies, userId, shelf, notes)`: `names: StateFlow<Map<String, String>?>`, `load()`, `suspend stack(rows): Outcome`, `takeOut(row): Outcome`, `rename(stackId, name): Outcome`, `takeApart(stackId): Outcome`, `busy`.

- [ ] Failing tests: each request's address and body; last time's names first, then the saved, then the automatic ones, and an automatic one never replaces a newer rename; `stack` refuses different statuses ("Stacks hold books with one status, like all Read.") and one stack already ("Those are one stack already."), takes the others into the one that's there, says "Stacked 3 books" or "Added to the stack" with Undo only where no book left another stack; `takeOut` says "Taken out of the stack" and Undo puts the stack back as it stood (made anew with its own name when it came apart, in its order); `takeApart` says "Unstacked 3 books"; a lost answer reloads before anything is asked again and doesn't make a second stack; a change of status drops stack and place at once and is put back when it fails.
- [ ] Implement, run, commit.

### Task 3: Stacks on the Library's shelves

**Files:** Modify `library/{LibraryView,LibraryModel,Shelves,LibraryOptions}.kt`; create `library/StackTile.kt`. Test `LibraryModelTest`, `library/StackShelvesTest.kt`.

**Interfaces — Produces:** `SectionView.on: List<Tile>` with `Tile.One(Standing)` and `Tile.Stack(StackView)`, `StackView(ref, name, rows, years)`, `SectionView.elsewhere: List<ElsewhereLine(ref, words)>`; `books` stays all books of the section.

- [ ] Failing tests: own stacks only on the whole Library without a search or filter; Stack series also with a kind picked; the count of a shelf counts books, not tiles; while picking, a tap on a stack picks all its books and shows when only some are; "Select all" and `allPicked` as before; the tile says "Stack Dune, 3 books, read 2024–26", the row "Stack of 3 books, read 2024–26"; an elsewhere line opens the stack; a shelf with all its books elsewhere shows only the line.
- [ ] `LibraryOptions`: the switch "Stack series", "Each series shows as one stack", under Group by; "Select books" says "Move, shelve or stack several at once".
- [ ] Tile: up to four covers by `Stacks.fan`, name in two lines, "3 books" under it. Row for the list.
- [ ] Implement, run, commit.

### Task 4: A stack's page

**Files:** Create `library/StackPage.kt`; modify `shell/{Places,MainScreen}.kt` (`StackKey(stackId)`, `SeriesStackKey(series, kind)`). Test `library/StackPageTest.kt`, `PlacesTest`.

- [ ] Failing tests: opens from tile, row and elsewhere line; its title, shelf title ("Read 2024–26", "Read in 2025", "Read, date unknown", "Want to read"), the note for a stack read over years ("You read these over 2024–26. The stack sits with the year of your latest finish, and every book still counts in the year you read it."), "#2 · 2025" under a book; ⋯ "Stack options": Rename… and Unstack all, the latter asks "Unstack “Dune”?" / "Every book stays in your library."; an empty name names it after its books; left with one book or taken apart elsewhere it closes, with a note when it wasn't you; a series' page shows "Every book of this series in your library, in reading order. Books you add later join the stack by themselves.", what's missing with +, and closes when the last book left; both come back after Android closed the app.
- [ ] Implement with the Library's own grid (`shelves(...)`), run, commit.

### Task 5: Stacking from the menus

**Files:** Modify `library/{BookMenu,SelectionBar,Shelves}.kt`. Test `BookMenuTest`, `SelectionTest`, `StackShelvesTest`.

- [ ] Failing tests: a book in a stack offers "Take out of “Dune”" after "Add to shelf…"; "Stack" in the selection bar's More, off for fewer than two; the picking ends when it worked and stays when it didn't; hold a stack or its ⋯ in the list: Rename…, Unstack all, and a series stack has neither.
- [ ] Implement, run, commit.

### Task 6: Pictures, the phone run, the list of features

**Files:** `LibraryPictures.kt`, `android/phone/.../OwnShelvesPathTest.kt` or a new `StacksPathTest.kt`, `reader.mjs`, `android/README.md`, `src/domain/app-features.ts` (`stacks`, `stack-series` once every way but dragging is there; `book-menu` only in 3d if anything of it is left).

- [ ] Phone: pick two books, More, Stack; open it, rename it, take one out, Undo, unstack all; Stack series on and off.
- [ ] Pictures: Library with a stack and an elsewhere line, the list, picking, options, a stack's page over years, a series' stack with missing books. Look at each, night, paper, large text, every size.
- [ ] `/tmp/full.sh`, `npx vitest run src/domain`, `npx tsc --noEmit`, `npx eslint src/domain`. Commit.

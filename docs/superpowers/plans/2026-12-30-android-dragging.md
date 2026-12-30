# Android: your own order, by dragging (part 3d) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android a book can be held and moved: to another place in My order, onto a book to stack them, into a stack and out of it, to another section, and onto a shelf of your own. A book is also put in its place without dragging.

**Architecture:** What letting go does is decided by plain functions (`Dragging` in the rules, `LibraryView.drop` in the app) from which book is carried and what the finger is over. One drag layer (`BookDrag`) around a grid follows the finger, brings on more of the page at its edges, and draws the carried cover and the marks over the page, so tiles know nothing of it but where they stand. The orders are saved like every other change: shown at once in `ShelfModel`, `MyShelves` or `StackStore`, and put back when they fail.

**Tech Stack:** Kotlin, Jetpack Compose, supabase-kt, Robolectric and Roborazzi, UiAutomator.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 3). Second authority: `ios/Aurora/Shelf/{BookDrag,ShelfView,BookcaseViews,StackView,LibrarySheets}.swift`, `ios/Aurora/Shelf/{ShelfModel,Arrangement}.swift`, and `src/domain/{bookcase,arrangement}.ts`.

**3e** is next: spines, shelf styles, keepsakes, cover art.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- `minSdk` 29. Colors from `Theme`/`Tokens`. Touch targets 48 dp, text 4.5:1, text grows with the phone.
- Words are the iPhone app's, in US English. ✕ closes a menu or sheet, a back arrow only goes back.
- Everything reachable by dragging also has a visible way without it (menus, the picker's bar, and the new "Move in My order…").
- Nothing looks saved until the database said yes or is visibly put back. Double taps do nothing.
- In the code `shelfId` is a copy's id, `stackId` a stack's, and `mine` a shelf of your own.
- The app's own drag, not Android's between apps: the book isn't handed to other apps. "Share" in its menu does that.

## What letting go does

| The finger is over | It does |
| --- | --- |
| A shelf's pill at the top | Puts the book on it. "Already on X" when it is |
| Another book, middle 30% across and middle half down (a list's row: the middle third), same status, whole Library, not narrowed | Stacks the two, the one that lay there first |
| A stack of yours | Into it. "Stacks hold books with one status, like all Read." when it can't |
| A section it isn't in, anywhere on it | Moves it there: a status with Undo; Read asks the day, starting from `suggested`; no date says "Moved to Read, date unknown" with Undo. A shelf's section puts it on that shelf |
| Another book of its own section, in My order | Before or after it |
| Another book, not in My order | Goes back. The note says why, and its button changes to My order with the book there, then "Now in My order" |
| "Take out of the stack" on a stack's page | Takes it out, with Undo |
| Anything else | Nothing |

Searched or filtered, only pills and sections take a book. While you're picking, nothing can be carried.

## Review Focus

- A reload, or a change made elsewhere, while a book is in the air: the carried book, the target or the whole section is gone when it's let go. Nothing may crash, or save an order without books that are there.
- Two moves right after each other, or one while the first is still saving or fails: the last one stands, and a failed one puts back only what it changed.
- Books inside stacks and books on a shelf that aren't shown keep their place in the order that's sent.
- Holding without moving still opens the menu, a tap still opens the book, and a swipe still scrolls, also right after a drag, and with a finger that leaves the tile, the page or the screen.
- Folded sections, the last row, a one-book section, a long page carried to its end, the fold and tablet, a list, right at the largest text.

---

### Task 1: The rules of letting go

**Files:** Modify `src/domain/shared-cases-library.ts`, `shared/cases/*` (generated). Create `android/rules/.../Dragging.kt`, test `DraggingTest.kt`.

**Interfaces — Produces:**
- `enum class Landing { Stack, Before, After }`
- `sealed interface SectionMove { Status(status: String); Undated; AskDay(suggested: String) }`
- `object Dragging { fun landing(x: Double, y: Double, inList: Boolean, canStack: Boolean): Landing; fun move(section: String, status: String, finishedOn: String?, today: String): SectionMove?; fun beside(order: List<String>, moved: String, target: String, after: Boolean): List<String> }`. `Stacks.standOn` already says which sections take a book.

- [ ] Case files from `dropIntent`, `sectionTakesDrops`, `sectionDrop`: `drag-landings` (each edge of the middle, both ways, with and without stacking), `drag-sections` (every status onto every kind of section; February 29; this year, not later than today; already there).
- [ ] `DraggingTest` replays them, checks `standOn` against `sectionTakesDrops`, and `beside`: before, after, onto its neighbor (unchanged order), a moved or target book that isn't in it (unchanged). RED, then GREEN. Commit.

### Task 2: Saving an order

**Files:** Modify `data/{LibraryBackend,SupabaseLibrary,ShelvesBackend,SupabaseShelves}.kt`, `library/{BookActions,MyShelves,StackStore,ShelfModel}.kt`, the fake. Test `SupabaseLibraryTest`, `SupabaseShelvesTest`, `BookActionsTest`, `MyShelvesTest`, `StackStoreTest`.

**Interfaces — Produces:**
- `LibraryBackend.orderLibrary(shelfIds)` (`reorder_library`), `orderRead(shelfIds)` (`reorder_read_shelf`), `ShelvesBackend.orderBooks(id, shelfIds)` (`reorder_collection_books`), all with `p_entries` as in the migrations.
- `suspend BookActions.arrange(shelfIds: List<String>, read: Boolean): Outcome`, `suspend MyShelves.arrange(shelf: MyShelf, shelfIds: List<String>): Outcome`, `suspend StackStore.arrange(stackId: String, shelfIds: List<String>): Outcome`.

- [ ] Failing tests: each request; places show at once, counting from 1; a later order shows over an earlier one that still saves, and stays when the earlier one fails; a failure puts the last saved order back with the app's usual words; a lost answer reloads and says nothing when it arrived; a Reading book brought to the front gets `lastActiveAt` now, so Home changes with it, not when it was first already or is in a stack; `MyShelves.take`'s Undo puts the book back in its place; the same order again while it saves is `Busy`.
- [ ] Implement, run, commit.

### Task 3: What letting go does, decided and done

**Files:** Create `library/Drops.kt`. Modify `library/{Notes,BookMenu}.kt`, `book/FinishDateSheet.kt`, `shell/NotePill.kt`. Test `library/DropsTest.kt`, `NotesTest`.

**Interfaces — Produces:**
- `sealed interface Spot { InSection(section: SectionView, on: Placed? = null); Pill(shelf: ShelfCount); Out }`
- `sealed interface Drop { Beside(section, target: String, after: Boolean); Together(target: ShelfRow); Into(stack: StackView); Move(section, how: SectionMove); OnShelf(id, name); Refused(words); GoesBack(section, target, after, offer: OrderOffer?); Out }`
- `fun LibraryView.drop(carried: ShelfRow, spot: Spot, x: Double, y: Double, inList: Boolean, today: String): Drop?`, `fun LibraryView.arranges(section: SectionView): Boolean`, `fun stackDrop(...)` for a stack's page.
- `class Drops(library, mine, stacks, actions, notes)` with `suspend fun run(drop: Drop, carried: ShelfRow): Outcome`; a day is asked through `BookMenu.finishOn(row, day)`, and `FinishDateSheet` gets `from: String? = null`.
- `Note(text, undo, button = "Undo")`, `Notes.show(text, button, act)`.

- [ ] Failing tests: the table above, a line each; the order it sends has every book of the section, those in stacks too, and is made from the books as they are when it's let go; a book that's gone meanwhile does nothing; "Finished" sends `orderRead`, the others `orderLibrary`, a shelf's section or an open shelf `orderBooks`; the note's button changes the order, places the book and says "Now in My order", and does only the first when another shelf was opened or a filter set meanwhile.
- [ ] Implement, run, commit.

### Task 4: Carrying a book in the Library

**Files:** Create `library/BookDrag.kt` (state, gesture, marks), `library/DragLayer.kt` (what's drawn). Modify `library/{Shelves,StackTile,BooksPage,BookMenu,LibraryScreen}.kt`, `shell/MainScreen.kt`. Test `library/DraggingScreenTest.kt`.

**Interfaces — Produces:**
- `class BookDrag { val carried: ShelfRow?; val at: Offset; val drop: Drop? }`, `@Composable fun DragArea(on: Boolean, grid: LazyGridState, decide, let: (Drop, ShelfRow) -> Unit, over: @Composable …, content)`, `@Composable fun Modifier.spot(spot: Spot): Modifier`, `LocalBookDrag`.
- The hold is counted beside the tile's own (its menu opens as before). Moving on past the touch slop closes the menu and picks the book up. From then on the layer takes every move before the page does, so nothing scrolls or taps.
- The carried cover floats at the finger, its tile fades. Marks: a bar beside the book, an outline around a cover or stack, a dashed outline around a section. "Add to" and your shelves stand in a bar at the top; it moves on at its ends. The page moves on near its top and bottom.

- [ ] Failing tests, with real touches (`down`, `advanceEventTime`, `moveTo`, `up`): each line of the table once in the Library; holding without moving opens the menu and nothing else; a swipe scrolls; a tap opens; a cancel does nothing; carried to the bottom edge the page goes on, and the book lands there; a tile that scrolled away doesn't end it; while picking nothing is carried; in the list; pills at the largest text.
- [ ] Implement, run, commit.

### Task 5: Shelves of your own, a stack's page, and no dragging

**Files:** Modify `library/{StackPage,Shelves,BookMenu,LibraryScreen}.kt`, `shell/SubPage.kt` (`GridPage` takes its list state and a frame around it). Create `library/PlaceSheet.kt`. Test `library/{StacksScreenTest,OwnShelvesScreenTest,PlaceSheetTest}.kt`.

**Interfaces — Produces:** `BookMenu.choices(row, place: Choice? = null)`; `PlaceSheet(row, among: List<Placed>, put: suspend (before: String?) -> Outcome, close)`.

- [ ] Failing tests: an open shelf in My order is arranged, in another order the book goes back with "Use My order"; a stack's page is arranged, has "Take out of the stack" at the bottom while one is carried, and the hint "Drag a cover onto another to rearrange the stack, or down to “Take out of the stack” to take it out."; a series' stack can't be arranged.
- [ ] "Move in My order…" in a book's menus where My order shows and there's another book: a sheet "Move “Dune”" with the shelf's books and stacks in order, "Pick the one it should come before.", where it is now marked, and "At the end". Picking saves and closes; a failure stays in the sheet. TalkBack does all of it.
- [ ] The options' hint under Sort by says how: the iPhone's words where they fit, plus the menu.
- [ ] Implement, run, commit.

### Task 6: Pictures, the simulated phone, the list

- [ ] `DragPictures`: carried over an edge, a middle, a section, a pill, the stack's bar, and the sheet; phone, large text, fold, tablet, night, paper, list. Look at each.
- [ ] `StacksPathTest` or a new `DraggingPathTest` on the simulated phone: drag one book before another, close and reopen the app, it's still there; stack two by dragging; take one out.
- [ ] `app-features.ts`: `own-order`. `android/README.md`. Full Android check, the slowed layout run, website checks for `src/domain`. Commit.

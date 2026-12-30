# Android: shelves of your own (part 3b) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android you can make shelves of your own, name, describe, reorder and delete them, open one in the Library, group the Library by them, and put books on them from every menu, several at once, or with Add books.

**Architecture:** `MyShelves`, a store beside `TagStore`, holds your shelves (last time's first) and is the only thing that changes them, shown at once and put back when it wasn't saved. `LibraryModel` knows which shelf is open and lays it out by the same rules as the rest. One sheet, "Add to shelf", serves a book of yours, several picked ones and a book from the catalogs.

**Tech Stack:** Kotlin, Jetpack Compose, supabase-kt, Robolectric and Roborazzi, UiAutomator.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 3). The iPhone app is the second authority: `ios/Aurora/Shelf/{ShelfView,LibrarySheets,BookcaseViews,BookMenu,AddToShelfSheet,BookDetailView,ShelfModel}.swift`, `ios/Aurora/Services/ShelvesAPI.swift`.

What was 3b in the last plan is now two pull requests. This is the first. **3c**: dragging into your own order (in the Library, on a shelf, onto a shelf's name) and stacks. **3d**: spines, shelf styles, keepsakes, cover art.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- `minSdk` 29. Colors from `Theme`/`Tokens`. Touch targets 48 dp, text 4.5:1, text grows with the phone.
- Words are the iPhone app's, in US English. ✕ closes a menu or sheet, a back arrow only goes back.
- Everything reachable by hold or by dragging also has another way in the same place.
- Nothing looks saved until the database said yes or is visibly put back. Double taps do nothing. After a lost answer, reload before trying again.
- Sharing a shelf, its page, Lending and Borrowed wait for the people stage. No dead buttons for them.
- Nothing personal in a log. The repository is public.
- In the code a copy's id is `shelfId` already, so a shelf of your own is a `MyShelf` and its id a `mine` or `shelf.id`, never `shelfId`.

## Review Focus

- The open shelf is deleted, renamed or emptied on another device, or a book on it is removed: the page never shows a stale name, a wrong count or an empty Library without a word.
- A new shelf whose answer is lost: no second one of the same name, no "You already have a shelf with that name" for the one that did get made.
- Several books on a shelf at once where some are there already, or half fail: the count and Undo cover only what really changed.
- A library with 100 shelves and long names, at the largest text: every menu and sheet scrolls and stays readable.
- The phone turns or Android closes the app with a shelf open, the naming sheet half typed, or Add books searching.

---

### Task 1: The rules of your own shelves

**Files:** Create `rules/.../OwnShelves.kt`; modify `rules/.../Arrangement.kt` (move `OwnShelf` there), `src/domain/shared-cases-library.ts`; test `rules/.../OwnShelvesTest.kt`.

**Produces:**
- `enum class ShelfOrder(key, label, note: String?) { Mine("custom", "My order", null), Recent, Title, Author, Series, Rating, Finished }` with `of(key: String?): ShelfOrder` (My order for anything else).
- `object OwnShelves { sorted(books: List<ShelfBook>, order: ShelfOrder): List<ShelfBook>; name(typed: String, taken: List<String>): ShelfName; picks(typed, books, opened: Set<String>, fromCatalog: Set<String>, id, item): List<T> }`, `sealed ShelfName { Fine(name), Wrong(words) }`.

- [ ] **Step 1:** Cases made by the website's functions: `own-shelf-sorts` (`sortEntries` over the odd library of `library-arranged`, all seven), `own-shelf-names` (`validateShelfName`: empty, spaces, 60 and 61 characters, another spelling of a taken one, an emoji), `own-shelf-picks` (`libraryPicks`: nothing typed, one letter, words, more than 30, books just added). `OwnShelvesTest` replays them. Run `/tmp/g.sh :rules:test --tests '*OwnShelvesTest*'`. Expected: doesn't compile, then differs.
- [ ] **Step 2:** Write the rules; series keys come from `Series`, titles from `Sorting`. Expected: PASS. `npm run -s cases` changes nothing more. Commit.

### Task 2: Your shelves at the database

**Files:** Create `app/.../data/ShelvesBackend.kt`, `app/.../data/SupabaseShelves.kt`; modify `Backend.kt`, `SupabaseBackend.kt`, `rules/Reads.kt` only if a column list is missing, tests' `FakeBackend.kt`; test `SupabaseShelvesTest.kt`.

**Produces:** `@Serializable data class MyShelf(id, name, description: String? = null, books: List<String>)` (`books` are your copies' ids in your order) and
`interface ShelvesBackend { suspend fun shelves(): List<MyShelf>; suspend fun addShelf(name: String): String; suspend fun changeShelf(id, name, description: String?); suspend fun removeShelf(id); suspend fun putOnShelf(id, shelfIds: List<String>); suspend fun takeOffShelf(id, shelfIds: List<String>); suspend fun orderShelves(ids: List<String>) }`.

- [ ] **Step 1:** `SupabaseShelvesTest`, against the fake server the other `Supabase*Test`s use: shelves come by position then the day they were made, their books by position (0 first) and then the latest added; only yours are asked for; a book goes on with `on_conflict=collection_id,user_book_id` and duplicates ignored; many ids go in parts of 200; the order goes to `reorder_collections`. Expected: FAIL.
- [ ] **Step 2:** Write it, and the fake. Expected: PASS. Commit.

### Task 3: The store of your shelves

**Files:** Create `app/.../library/MyShelves.kt`; test `MyShelvesTest.kt`; modify `MainScreen.kt` (made with the account, loaded with your books).

**Produces:** `class MyShelves(backend, copies, userId, notes) : ViewModel` with `all: StateFlow<List<MyShelf>?>` (null until known), `load()`, `holding(shelfId): List<MyShelf>`, `gone(shelfIds)`, and, each answering an `Outcome`: `make(name, with: List<String> = emptyList(), tell: Boolean, made: (MyShelf) -> Unit = {})`, `change(shelf, name, description)`, `remove(shelf)`, `put(shelf, shelfIds, tell)`, `take(shelf, shelfIds, tell)`, `order(ids)`.

What it says: one book "Added to Cozy" / "Taken off Cozy", several "Added 3 books to Cozy", all with Undo; nothing new to add "Already on Cozy". A shelf that got made without its books: "The shelf is made, but the books aren't on it yet. Try again." A shelf that isn't there anymore: "That shelf isn't there anymore." 100 shelves: "You can have up to 100 shelves." A taken name: "You already have a shelf with that name." Else "Couldn't save that shelf. <why>".

- [ ] **Step 1:** `MyShelvesTest`: last time's first; a change shows before it's saved and goes back when it wasn't; a load that asked before a save doesn't undo it; changes to one shelf go one after the other; double calls are `Busy`; a lost answer for each kind, arrived and not; `make` with a lost answer finds the new shelf by its name and doesn't make another; Undo takes off only what was put on; a book that left your library leaves the counts. Expected: FAIL.
- [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 4: One shelf open in the Library, and the Library by your shelves

**Files:** Modify `LibraryModel.kt`, `LibraryView.kt`; test `LibraryModelTest.kt`.

**Produces:** `LibraryView.shelves: List<ShelfCount(id, name, books)>`, `.shelf: OpenShelf?(id, name, description, order: ShelfOrder)`; `LibraryModel.openShelf(id: String?)`, `.sortShelf(order)`, `.offer` for an open shelf that isn't in My order. `GroupBy.Shelves` lays out your shelves.

- An open shelf is one section without a fold, its books by its `ShelfOrder` (kept on the phone, one for all shelves, as the iPhone does). Search and filters narrow it, and `note` counts out of its books. `openTag` leaves it.
- Which one is open comes back after Android closed the app, not after you did.
- When your shelves are known and the open one isn't among them, the whole Library shows.

- [ ] **Step 1:** Tests for each line above, for counts that skip a removed book, and for grouping by shelves with a book on two of them. Expected: FAIL.
- [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 5: The shelf's name, and what can be done with it

**Files:** Create `app/.../library/ShelfMenu.kt`, `ShelfNameSheet.kt`, `ArrangeShelves.kt`; modify `LibraryHead.kt`, `LibraryOptions.kt`, `LibraryScreen.kt`, `design/Rows.kt` (`Choice` can be `picked`); test `OwnShelvesScreenTest.kt`.

- The name in the tools row is a pill with up and down arrows (`PickOneLabel`): "All books", 214 books. It opens "All books (214)", each shelf with its count and a check at the open one, New shelf, Reorder shelves (from two on), and with one open Rename this shelf and Delete this shelf. TalkBack: "Shelf. Cozy, 12 books".
- Naming: "New shelf" / "Rename shelf", placeholder "Favorites, Cozy fantasy…", "Friends who can see your library see your shelves too.", a Description (300 at most) when renaming. A new shelf opens. Typed text asks before it's lost.
- Deleting asks: "Delete “Cozy”?", "Its books stay in your library.", "Delete shelf".
- Reorder: rows with a handle to drag, and TalkBack's own "Move up"/"Move down"; "Drag the handles. Friends see your shelves in this order too." Save keeps it.
- With a shelf open: its description under the tools, "No books on this shelf yet.", "Nothing on this shelf matches.", search says "Search Cozy", the options offer its seven sorts in place of Group by, + and "Add books" at the end lead to Task 7's sheet (left out until that task).
- Group by offers My shelves.

- [ ] **Step 1:** Tests of each, by the words above, on a small phone at the largest text too, and after a rotation with a name half typed. Expected: FAIL.
- [ ] **Step 2:** Write them. Expected: PASS. Commit.

### Task 6: Add to shelf, everywhere a book has a menu

**Files:** Create `app/.../library/AddToShelf.kt`, `app/.../book/ShelvesRow.kt`; modify `BookMenu.kt`, `SelectionBar.kt`, `book/MoreCard.kt`, `book/BookPage.kt`, `search/HoldMenu.kt`, `search/SearchRows.kt` and its callers, `Adding.kt`, `MainScreen.kt`; test `AddToShelfTest.kt`, additions to `BookMenuTest`, `SelectionTest`, `AddingTest`, `SearchScreenTest`.

- A book of yours: "Add to shelf…" in its menu (under it "On 2 shelves"). The sheet lists your shelves, each on or off with a tap, and "New shelf"; it stays open.
- Several picked: "Add to shelf…" beside "Move to…". A tap puts them on and ends the picking.
- A found book: "Add to a shelf…" while you have one, on Want to read too. `Adding.addTo(book, shelf, shelves): Outcome`. One you have already keeps its status.
- A book's page: a "Shelves" row in More naming its shelves ("Add to a shelf" when none), open it has a chip for each and New shelf. Without shelves: "Group books your way, like Favorites or Cozy fantasy. Friends see them on your profile."
- A new shelf made from any of these starts with the book, or books.

- [ ] **Step 1:** Tests of each. Expected: FAIL.
- [ ] **Step 2:** Write them. Expected: PASS. Commit.

### Task 7: Add books to the open shelf

**Files:** Create `app/.../library/FillShelf.kt`; modify `LibraryScreen.kt`, `MainScreen.kt`; test `FillShelfTest.kt`.

- "Add to Cozy": a search field ("Title, author or ISBN"), "In your library", "More books" (12 at most, without those already listed), each row with Add or Added, which takes it off again. "On Want to read too" on a book that just came in. "Every book in your library is on this shelf. Search for a new one.", "No books match. Try fewer words.", "Book search isn't responding. Try again in a moment." Google's credit where its books show.
- The catalogs are searched with a `SearchModel` of its own, which keeps nothing in recent searches.
- What fails is said in the sheet, and its row shows what the shelf holds.

- [ ] **Step 1:** Tests of each, of adding and taking straight off again, and of turning the phone mid-search. Expected: FAIL.
- [ ] **Step 2:** Write it. Expected: PASS. Commit.

### Task 8: Pictures, the phone run, the list of features

**Files:** `LibraryPictures.kt`, `BookPictures` (More open), `phone/.../LibraryPathTest.kt`, `phone/reader.mjs` if it needs more, `android/README.md`, `src/domain/app-features.ts`.

- [ ] **Step 1:** Pictures: a shelf open (covers, small phone at normal and largest text, both themes), its menu, the naming sheet, reorder, Add to shelf, Add books, the Library by My shelves on an open foldable. Look at each one beside the iPhone's code and fix what's off.
- [ ] **Step 2:** The phone run: make a shelf, put two books on it from the selection bar, open it, add a third with Add books, rename it, delete it.
- [ ] **Step 3:** `android: true` for `library-group`, `own-shelves`, `shelf-add-books`, `library-select`, `add-from-search`. README. `npx vitest run src/domain`, `npx tsc --noEmit`, `npx eslint src/domain`.
- [ ] **Step 4:** `/tmp/full.sh`. Expected: PASS. Commit.

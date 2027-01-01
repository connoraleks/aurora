# Android clubs, eighth piece: the club library Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android a club has its books on one shelf: what it's reading, with everyone's own place, and free classics anyone in it can open, add and take off.

**Architecture:** One more interface of the backend and one model per club, as for polls and the vote. The page is made of the Library's own shelf parts (`OnShelf`, `UnderCover`), on your bookcase's boards. A book opens a sheet with how to read it and who is where. What it all says comes from `src/domain/club-library.ts` through case files.

**Tech Stack:** Kotlin, Compose, supabase-kt, ktor, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 5, `club-library`). The iPhone's: `ios/Aurora/Clubs/{ClubLibraryView,ClubLibraryBookSheet,AddFreeBookSheet,ClubLibraryModel}.swift`, `ios/Aurora/Services/ClubLibraryAPI.swift`; `src/domain/{club-library,club-hub}.ts`, `src/app/api/v1/{books/free,clubs/[clubId]/library}/route.ts`.

This is 5c of five pieces of part 5. Lending books and a shared file (`club-lending`, `club-share-file`) and opening an ebook in the app come with the reader. Until then a free book opens at the free library itself, as on the website.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- Nothing looks saved until the database said yes. Double taps do nothing. After a lost answer look before repeating.
- No words about what this app can't do yet: nothing says an ebook "opens from here".
- "What someone may see is always asked from the database." Who is where comes from `user_books` as the database lets you see it. Who you blocked and who left isn't in it. Your own place is your library's.
- The club never learns which books you have, and the page says so.
- ✕ when a sheet closes, and a question before a book is taken off. What a hold does, the sheet or the book's page does too.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts`, `app-features.ts` and the What's new tests.

## Facts about the database and the website

Members see the library, nobody else any row. Any member adds a book with a Standard Ebooks or LibriVox edition, through the website, which finds the editions: 422 `not_free`/`full`, 503 `unreachable`, 500 `failed`, each with words; one that's there already is a yes. Who isn't in the club gets 500 `failed`. Whoever added it and who runs the club take one off with a delete by club and book; for others no row goes. 200 books at most. `GET api/v1/books/free?club=&q=` needs two letters, with fewer it answers classics the club doesn't have.

## Review Focus

1. A book two members add or take off at once, a lost answer about either, and the same book tapped twice. (Tasks 2, 3)
2. Who you blocked, who left, a private book, somebody whose library is hidden: none of them by name or count on a label or in the sheet. (Task 3)
3. A book that's both the club's read and free; one that leaves the library while its sheet is open; you leave the club then. (Tasks 3, 4)
4. Odd sizes: 200 books, a title of four lines, thin and labeled shelf edges, no shelf at all in your own bookcase, the largest text at 320 dp, a tablet. (Tasks 4, 6)
5. Typing quickly in the search, clearing it, an answer that comes late or not at all, with what you added still marked. (Task 5)

---

### Task 1: What it says

**Files:** create `src/domain/shared-cases-library.ts` (and its line in `shared-cases.ts`), `R/ClubLibrary.kt`, `RT/ClubLibraryTest.kt`, `shared/cases/club-library-*.json` by `npm run -s cases`; modify `src/domain/shared-cases-clubs.ts` or the file with `club-vote-tile` for `club-library-tile`, `R/ClubWords.kt`.

**Produces:** `object ClubLibrary { data class Editions(ebook, audiobook) { text; openText }; data class Copy(userId, bookId, status, percent, rating: Int?); clubReadLabel(title, mine: Copy?): ShelfLabel; freeBookLabel(title, mine: Copy?, readers: List<String>, editions): ShelfLabel; places(bookId, copies): List<Copy>; placeText(copy); yourPlaceText(copy?): String?; FREE_NOTE; ADD_NOTE; standardEbooksPage(id); librivoxPage(id) }`, `ClubWords.library(count: Int): String`.

- [ ] Case files: every status with and without a rating, 0 to 3 readers, both, one and no edition, percents that round down (12.6, 99.9), a tie in places, tile counts 0, 1, 2. The two pages' addresses are cases too. Replay (doesn't compile), write, PASS, commit.

### Task 2: Asking the database and the website

**Files:** create `A/data/{ClubLibraryBackend,SupabaseClubLibrary}.kt`, `T/data/SupabaseClubLibraryTest.kt`, `T/clubs/Libraries.kt` (`withLibrary()`); modify `A/data/{Backend,SupabaseBackend}.kt`, `T/data/FakeBackend.kt`.

**Produces:**
```kotlin
data class LibraryBook(val book: SpaceBook, val year: Int?, val ebookId: String?, val audiobookId: String?, val addedBy: String?, val addedAt: String) { val editions: ClubLibrary.Editions }
data class FreeBook(val bookId: String?, val title: String, val authors: List<String>, val coverUrl: String?, val publishedYear: Int?, val ebook: Boolean, val audiobook: Boolean, val inLibrary: Boolean, val candidate: JsonObject?) { val key: String; val editions }
interface ClubLibraryBackend {
    suspend fun clubLibrary(clubId: String): List<LibraryBook>      // newest first, 200; a row without its book is left out
    suspend fun libraryCount(clubId: String): Int                   // head request, exact count
    suspend fun libraryCopies(bookIds: Collection<String>, userIds: Collection<String>): List<ClubLibrary.Copy> // none asked for none; 1000
    suspend fun freeBooks(clubId: String, words: String): List<FreeBook>
    suspend fun addToLibrary(clubId: String, book: FreeBook)        // { bookId } or { candidate }, the website's words in forReader
    suspend fun removeFromLibrary(clubId: String, bookId: String)   // no row: notYours
}
```

- [ ] Tests of each request (path, columns, filters, order, body) and answer, a refusal with words, an unknown candidate passed back as it came. Write, PASS, commit.

### Task 3: What the page knows

**Files:** create `A/clubs/LibraryModel.kt`, `T/clubs/LibraryModelTest.kt`.

**Produces:** `data class KnownLibrary(val free: List<LibraryBook>? = null, val copies: List<ClubLibrary.Copy> = emptyList(), val old: Old? = null) { readers(bookId): List<String> ids, places(bookId, mine: ShelfRow?, me) }`; `class LibraryModel(backend, club: ClubModel, friends: FriendStore, clubId, me, notes) : ViewModel { page: StateFlow<KnownLibrary>; suspend load(); suspend remove(book: LibraryBook): Outcome; suspend add(book: FreeBook): Outcome; suspend find(words): List<FreeBook> }`.

Rules: copies are asked for the books of the page and its members without who you blocked, after the club and its library are there, and a failure there keeps the old ones and says nothing. `page` leaves out copies of who isn't a member or is blocked at once. `remove`: after no or a lost answer it looks; gone is Saved, "Only whoever added a book or an admin can remove it." for 42501, else "Couldn't remove that book. Try again." `add`: the same book only once at a time; after a lost answer it looks for the book's id, or for a new one you added with the same title; a refusal says the website's words. Out of the club: nothing stays.

- [ ] Tests of each rule, each watched to fail; PASS, commit.

### Task 4: The page and a book's sheet

**Files:** create `A/clubs/{LibraryPage,LibraryBookSheet}.kt`, `T/clubs/{LibraryPageTest,OnLibrary}.kt`; modify `A/library/Shelves.kt` only to share what both pages draw.

**Produces:** `LibraryPage(model: LibraryModel, club: ClubModel, shelf: ShelfModel, me: String, doors: ClubDoors, back: () -> Unit)`.

- `GridPage`, title "Club library", + "Add a free book" at the top. Sections "The club is reading" (current, then up next; empty "No book picked yet" / "The club's next read stands here once an admin chooses it.") and "Free for everyone" with their counts (empty "Nothing here yet" / "Classics with a free ebook or audiobook that everyone in the club can open." and "Add a free book"). Your own bookcase's look, walnut boards with a plain back when yours has none. What you're reading glows. TalkBack: title, author, second line.
- A tile opens the sheet; holding it is for a copy of yours (`Held(row)`).
- Sheet, titled "The club is reading", "Up next" or "Free for everyone", ✕ "Close": cover and title lead to the book's page, and the sheet is still there when you come back; "Author · year · You're at 42%" (no year for the club's read); a free one's rows "Ebook" "Standard Ebooks · download it there" "Get it" and "Audiobook" "LibriVox · read by volunteers" "Listen", which count `storeOpened` and open the browser; the club's read that isn't free "You need a copy"/"Your copy" with "Get a copy" (the book's page), "Start reading", or "Log progress" once begun; "In the club" with everyone's place, "Nobody has started it yet.", "Ana added it Dec 20" and "Remove" for who may, which asks "Take X out of the club library?" / "Anyone reading it keeps their copy and their place."; its note. It closes by itself when the book is gone from the page.

- [ ] Tests of each line and way, both edges of a shelf, a plain bookcase, the largest text (`everyTargetIsBigEnough`), offline with and without a page; PASS, commit.

### Task 5: Adding a free book

**Files:** create `A/clubs/AddFreeBookSheet.kt`, `A/clubs/FreeBooksModel.kt`, `T/clubs/AddFreeBookTest.kt`.

**Produces:** `AddFreeBookSheet(library: LibraryModel, known: KnownLibrary, close)`. Field "Search for a free book", "Title or author", from two letters after 350 ms; before that "Try one of these", asked once and kept, so one that's added is marked in its place; "No free edition found" / "Try fewer words, or the original title."; the website's or "You're offline…" words when it can't; rows with cover, "Ebook and audiobook" and "Add" (named "Add X"), "In the library" once it is; several in a row, each on its own; the sheet stays open; `ADD_NOTE`. Counted as empty searches of books (`CountEmpty`).

- [ ] Tests: typing fast asks once, a late answer to older words is dropped, two added at the same time, a refusal beside its row, turning the phone keeps the words; PASS, commit.

### Task 6: The ways in, and how it looks

**Files:** modify `A/clubs/{ClubModel,ClubPage,ClubTiles,ClubCard}.kt`, `A/shell/{Places,MainScreen}.kt`, `T/friends/OnPeople.kt`, `T/book/Crowd.kt`, `T/home/HomeScreenTest.kt`, `T/clubs/{ClubPageTest,ClubModelTest}.kt`, `T/shell/MainScreenTest.kt`; create `T/clubs/LibraryPictures.kt`, pictures.

**Produces:** `ClubNumbers.free: Int?`, `LibraryKey(clubId)` → `Screen.ClubLibrary`, `ClubDoors.library(clubId)`. Tile "Library" (`R.drawable.shelves`) after "Vote": six tiles, three across. Adding and removing changes the tile's number. Leaving the club closes the page.

- [ ] Tests, pictures of the page (labels, thin edge, empty), a free book's sheet, the club's read's, adding; beside the iPhone's; PASS, commit.

### Task 7: With two people on a phone

**Files:** create `android/phone/src/main/kotlin/live/bookworms/phone/ClubLibraryPathTest.kt`; modify `android/phone/reader.mjs`, `e2e/outside-world.mjs` only if "The Time Machine" isn't enough, `.github/workflows/android.yml`, `src/domain/app-features.ts` (`club-library` → `android: true`), `android/README.md`, `docs/architecture.md`.

- [ ] One adds "The Time Machine" from the search and sees it on the shelf; the other sees who added it, starts it, and can't take it off (the button isn't there, and asking the database takes nothing off); the first sees them in it, and takes it off; a stranger sees no row and can't add. Phone module compiles, website tests, full Android check; PASS, commit.

# Android Cover Art Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Someone picks the cover their copy of a book shows, from any edition or their own picture, on Android as on the iPhone.

**Architecture:** The website already lists the editions and takes the pick (`/api/v1/books/:id/covers`), and pictures go to the `covers` bucket. `BookActions` changes the copy's cover like every other change to a copy: shown at once, put back when it isn't saved. One sheet, `CoverSheet`, opens from the book's page and from a held book.

**Tech Stack:** Kotlin, Compose, supabase-kt Storage, Coil, Robolectric, Roborazzi.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 3, `cover-art`), `ios/Aurora/Shelf/CoverPickerSheet.swift`, `ios/Aurora/Services/CoversAPI.swift`, `src/domain/uploaded-covers.ts`.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- Words are the iPhone's in US English. ✕ closes. 48 dp targets, 4.5:1 text, text grows with the phone.
- Nothing looks saved until the database said yes, or it's visibly put back. A lost answer is looked up before it's called a failure. Double taps do nothing.
- Covers only through the shared `BookCover` / `coverAddress` (AGENTS.md, covers).
- A picture is made smaller on the phone before it's sent: 1,800 pixels on its longer side, JPEG, quality 88. Nothing else of it goes along (no place, no time).
- Not in this part: a club's cover art (people stage), the cover inside your own file (reader stage), bigger art for widgets and the reader.

## Review Focus

- A picture with a place in it (EXIF), one lying on its side, a huge one, one that can't be opened, one in a cloud album that takes long or fails.
- Closing the sheet, turning the phone or leaving the page while a picture is on its way.
- Picking twice quickly, picking while offline, a lost answer; the cover shown is always the one that ends up saved, or a note says why not.
- A book with no other editions, Open Library not answering, a book removed on another device while the sheet is open.
- Largest text and TalkBack: each edition is said once, which one is current, and what a tap does.

---

### Task 1: The rules, and what's asked and saved

**Files:** Modify `src/domain/shared-cases-library.ts`, `BookBackend.kt`, `SupabaseBooks.kt`, `FakeBackend.kt`. Create `android/rules/.../UploadedCovers.kt` and its test. Test `SupabaseBooksTest.kt`.

**Produces:**
- `object UploadedCovers { MOST = 1800; path(me, bookId, now: Long): String; fit(width, height): Pair<Int, Int>; stale(files: List<String>, used: List<String?>, prefix: String): List<String> }`, replaying cases `cover-path`, `cover-fit`, `cover-stale` made by `uploadedCoverPath`, `fitWithin`, `staleUploads`
- `data class CoverOption(coverUrl, label, language: String?, recommended, current)`, `says(): String` = label and, unless English or unknown, " · Spanish" (the website's twelve names, else the code)
- `data class CoverOptions(options: List<CoverOption>, custom: Boolean)`
- Backend: `coverOptions(bookId): CoverOptions`, `chooseCover(bookId, coverUrl: String?)`, `uploadCover(bookId, jpeg: ByteArray): String` (its public address; doesn't choose it), `tidyCovers()` (removes your pictures no book uses)

- [ ] Tests first: each rule against its cases; GET with the options read (an option without `current`, a missing `custom`); POST body `{"coverUrl":null}` keeps the null; upload goes to `storage/v1/object/covers/<me>/<book>-<time>.jpg` as image/jpeg; tidying removes only files no copy of yours uses, asks nothing more when there are none, and never the one just chosen.
- [ ] See them fail, implement, see them pass, commit.

### Task 2: Changing it

**Files:** Modify `BookActions.kt`, `BookCover.kt`. Test `BookActionsTest.kt`, `BookCoverTest.kt`.

**Produces:** `BookActions.chooseCover(row, coverUrl: String?): Outcome` (shown at once), `BookActions.uploadCover(row, jpeg: ByteArray): Outcome` (shown once it's saved). Both tidy afterwards, quietly, when the copy had a picture of yours.

- [ ] Tests first: shown at once and kept; put back with "Couldn't change the cover. Try again." (offline: the usual words); a lost answer that arrived counts; a second pick while the first is being saved ends with the second; the same pick twice is `Busy`; an upload that fails says "Couldn't upload that picture. Try again." and leaves the cover; one whose choosing fails is tidied away; tidying that fails says nothing.
- [ ] A cover shows its small file while the large one is on its way (Coil's `placeholderMemoryCacheKey`), so a pick never flashes the stand-in.
- [ ] See them fail, implement, see them pass, commit.

### Task 3: The sheet

**Files:** Create `book/CoverSheet.kt`, `book/CoverPhoto.kt`. Modify `PlayerPicture.kt` (share opening a picture), `BookHero.kt` (pencil on your cover, "Choose cover art"), `BookPage.kt` (`Over.Cover`, ⋯), `BookMenu.kt` (`Asks.Cover`, above Share). Test `CoverSheetTest.kt`, `CoverPhotoTest.kt`, pictures in `BookPictures.kt`.

**Produces:** `CoverSheet(row, actions, options: suspend () -> CoverOptions, close)`, `interface CoverPhotos { suspend fun jpeg(picture: Uri): ByteArray? }`, `LocalCoverPhotos` for tests.

Words: title "Choose cover art"; "Show off the edition you own. Your pick appears in your library, on your profile and in what friends see you reading."; "Upload your own" / "Uploading…"; "A photo of your copy, or art for an edition that isn't listed. Friends see it too; clubs keep the standard cover."; "Go back to the standard cover" (only with a pick of yours); "Current", "Suggested"; "Open Library doesn't list other editions of this book with covers."; "Open Library didn't answer. Try again in a minute." with "Try again"; "Couldn't read that picture. Try another one."

- [ ] Tests first: options in order with their words; the current one can't be tapped and is told as picked; a tap closes the sheet, shows the cover at once and saves it; a failed save puts it back and a note says so; going back to the standard; an upload keeps the sheet open until it's saved, then closes; its failure is said in the sheet; closing meanwhile lets it finish and a note tells a failure; none / not answered / again; a book removed meanwhile closes it; the pencil only on a book of yours; both menus offer it; state kept when the phone turns.
- [ ] `CoverPhotoTest` with real files: 4000 × 3000 becomes 1800 × 1350, one lying on its side stands up, no EXIF is left, a text file gives null.
- [ ] Pictures: the sheet (Night, Paper, largest text, tablet), loading, none; the page's cover with its pencil. Look at them beside the iPhone's.
- [ ] Commit.

### Task 4: On the phone, and the lists

**Files:** `BookPathTest.kt`, `reader.mjs`, `src/domain/app-features.ts` (`cover-art` android), README.

- [ ] The simulated phone opens a book, "Upload your own", picks a picture, sees the sheet close, and the database has the address in the reader's own folder; "Go back to the standard cover" clears it and the bucket is empty again.
- [ ] `npm run -s cases`, full Android check, website checks, commit.

## Closing

Full check, slowed run of the new classes, review by one fresh reviewer, one fix pass, `choices.md`, side by side with the iPhone.

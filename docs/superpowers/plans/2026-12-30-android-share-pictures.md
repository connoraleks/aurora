# Android share pictures Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Share your reading as a picture from Stats and a finished book from its page, save it to the phone's photos, and put today's bookmark over a photo of your own, as on the iPhone.

**Architecture:** The website draws every picture (`POST /api/v1/share-card`) and works out the months (`GET /api/v1/month-wrap`), so Android asks for the same ones and holds only which to offer, their words and a month's choices, as rules held to the website's by case files. One sheet shows a picture, whatever it is of. A drawn picture is a file in the app's cache, handed to other apps through a `FileProvider`, and copied into the phone's photos through `MediaStore`, which needs no permission.

**Tech Stack:** Kotlin, Compose, Ktor, `androidx.core.content.FileProvider`, MediaStore, Robolectric, Roborazzi.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 4: `share-stats`, `share-book`, `save-share-picture`), `ios/Aurora/{Services/ShareCardAPI,Domain/ShareCard,Domain/ReadingPictures,Domain/YearColor,Domain/MonthWrap,Design/SharePictureSheet,Stats/MonthWrapSheet}.swift`, `ios/Aurora/Stats/StatsView.swift` (`sharePanel`), `ios/Aurora/Shelf/BookDetailView.swift` ("Share as picture"), `src/domain/{share-card,share-card-files,reading-pictures,year-color,month-wrap,quote-card}.ts`.

This is the fourth of part 4's five pull requests. Quotes, the fifth, show their cards in the same sheet.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- Words are the iPhone's in US English. ✕ closes a sheet, a back arrow goes back. 48 dp targets, 4.5:1 text, text grows with the phone.
- A private book is never offered as a picture, nor one that isn't known yet to be private or not.
- Only the picture's own file is handed out: the provider shows the folder `share-pictures` in the cache and nothing else, isn't exported, and grants reading for the one file. No permission is asked for.
- Pictures of clubs, a friend's match, a vote, the portrait and the library card come with the people stage. No dead buttons for them.
- Not translated from the iPhone: "Photos" is an app of Google's on most phones but not all, so the button says "Save to your photos".

## Review Focus

- The shape or look changed while a picture is being drawn: only the last one asked for shows, and Share never sends the one before.
- The phone turned while drawing, or Android closing the app with the sheet open: the same picture is there, not a second kind.
- Pasting the bookmark, or an app that reads the shared file, after the sheet closed or another look was drawn: the file it was given must still be there and unchanged.
- Nothing to draw (a streak that ended since, a year emptied, no connection, an answer that isn't a picture): the website's own sentence, and no Share.
- No app to share with, no room on the phone, the photo album refusing: said on the sheet, the picture stays.

---

### Task 1: The rules

**Files:** Create `src/domain/shared-cases-pictures.ts` (joined in `shared-cases.ts`), `android/rules/.../{SharePictures,MonthWraps}.kt` with a test each.

**Produces:**
- `enum PictureShape(key, label, aspect: Float) { Square("square", "Square", 1f), Tall("tall", "Tall (stories)", 1080f / 1920) }`, `enum PictureLook(key, label) { Night, Paper }`, each with `of(key: String?)` (null for one it doesn't know).
- `enum ReadingPicture(key, label, note, alt, file) { Bookmark, Stack, TopShelf }`.
- `@Serializable sealed interface Moment { Finished(bookId, title); Streak(days); Year(year); YearColor(year); Reading(picture); Month(month, title, show: List<String>, covers) }` with `kind`, `label` (on its button), `fileName`, `note`, `alt`, `cutOut` as in `ShareCard.Request`, and `link(website): String` (a finished book's page, else the website).
- `SharePictures.offered(today: String, last: DayRead?, streak: Int, year: Counted, all: Counted): List<Moment>` in the iPhone's order (pictures, streak, years, years in color) with `Counted(activeDays, booksFinished)` and `DayRead(pages, listenedPages, seconds, percent, minutes)`; `SharePictures.years(today, finished)`; `SharePictures.fileSlug(text, or)`.
- `@Serializable WrapLine(stat, text)`, `@Serializable WrapMonth(month, title, stats: List<WrapLine>, hasCovers)`; `MonthWraps.MOST = 4`, `.of(months: List<WrapMonth>)` (leaves out numbers this version doesn't know), `.first(months: List<String>, today): String?`, `.picks(available)`, `.toggle(picked, stat)`, `.canToggle(picked, stat)`.
- Cases `share-reading-pictures`, `share-years-in-color`, `share-files`, `wrap-first-month`, `wrap-toggle`, and the words of `READING_PICTURES` and `YEAR_COLOR` in `share-words`.

- [ ] Case file, `npm run -s cases`, read the answers.
- [ ] Tests RED (`SharePicturesTest`, `MonthWrapsTest`; the notes the website doesn't have are checked against `ShareCard.swift` in the test's own words), rules, `/tmp/g.sh :rules:test` PASS, commit.

### Task 2: Asking for a picture

**Files:** Create `data/PicturesBackend.kt`, `data/SupabasePictures.kt`; modify `data/Website.kt`, `data/Backend.kt`, `data/SupabaseBackend.kt`, `FakeBackend.kt`. Test `SupabasePicturesTest.kt`, `WebsiteTest` additions.

**Produces:**
- `interface PicturesBackend { suspend fun picture(moment: Moment, shape: PictureShape, look: PictureLook, zone: ZoneId): ByteArray; suspend fun monthWraps(zone: ZoneId): List<WrapMonth> }`.
- `Website.picture(path, body): ByteArray`, and a refusal's `message` read before its `error` as what the reader is told.

- [ ] Tests first: the body of each kind (`year` a number, `show` and `covers` for a month, `tz` where the website takes one), 422's sentence arriving as `forReader`, an old month-wrap answer without `hasCovers`. RED, implement, GREEN, commit.

### Task 3: The file

**Files:** Create `share/PictureFiles.kt`, `res/xml/share_pictures.xml`, `drawable/{copy,share,save}` where missing; modify `AndroidManifest.xml`, `design/Links.kt`. Test `PictureFilesTest.kt`.

**Produces:**
- `class PictureFiles(context) { suspend fun keep(name: String, png: ByteArray): File; suspend fun open(file: File): Bitmap?; suspend fun toPhotos(file: File): Boolean; fun address(file: File): Uri }`. Each picture gets a folder of its own under `cacheDir/share-pictures`, and `keep` removes those older than a day.
- `Context.sharePicture(address: Uri, link: String?, title: String): Boolean`, `Context.copyPicture(address: Uri)`.

- [ ] Tests first: two pictures of one name stay two files; yesterday's goes and today's stays; the shared intent carries type `image/png`, the stream, the link, the clip and the read grant, and nothing to write with; `toPhotos` leaves a finished entry (`IS_PENDING` 0) in `Pictures/Book Worms` and removes it when writing fails. RED, implement, GREEN, commit.

### Task 4: The sheet

**Files:** Create `share/SharePicture.kt` (`PictureStudio` model and `SharePictureSheet`), `share/PictureChoice.kt`. Test `SharePictureTest.kt`.

**Produces:**
- `class PictureStudio(backend, files, copies, userId, zone) : ViewModel { val shape, look: StateFlow; fun pick(shape); fun pick(look); val drawing: StateFlow<Drawing>; fun draw(moment) }`; `Drawing(moment, shape, look, file: File?, image: Bitmap?, wrong: String?, busy: Boolean)`. The last shape and look are kept on the phone for the next picture. A cut-out opens in Paper, has no shape and doesn't change what's kept. The newest ask wins; one that's drawn already for the same choice is shown again without asking.
- `@Composable SharePictureSheet(moment, studio, close)`: the picture (tall ones no higher than 440 dp, dimmed with a turning circle while the next is drawn), Shape, Look, for a cut-out Copy, then Share and Save to your photos, the note.

- [ ] Tests first, one for each line of Review Focus, plus: the words of each kind; Copy only for the bookmark; "Saved to your photos" said to TalkBack; large text and targets. RED, implement, GREEN, commit.

### Task 5: A month in books

**Files:** Create `share/MonthWrap.kt` (`MonthWrapModel`, `MonthWrapSheet`). Test `MonthWrapTest.kt`.

**Produces:** `MonthWrapSheet(model, studio, close)`: the month (a menu), up to four numbers and the covers as switches, See the picture, which shows the picture in the same sheet with a back arrow to the choices. What was switched on is kept for each month.

- [ ] Tests first: opens on last month in a month's first week; a full picture takes no more and says so; the last number stays on; going to another month and back; nothing to wrap; couldn't load, Try again; the picture's request carries `show` and `covers`; back from the picture finds the choices. RED, implement, GREEN, commit.

### Task 6: Where they're offered

**Files:** Modify `stats/StatsPage.kt` (card "Share as a picture" after the streak fix, as on the iPhone), `book/StateCard.kt` ("Share as picture" under a finished book that's known not to be private), `book/BookPage.kt`, `shell/MainScreen.kt`. Tests in `StatsPageTest`, `BookPageTest`.

- [ ] Tests first: which pills show with what's read; none for a private book, for one not known, for one being read; a finished book's sheet. RED, implement, GREEN, commit.

### Task 7: Pictures, the simulated phone and the lists

- [ ] `SharePictures` picture tests (folded, upright unfolded, large text), looked at beside the iPhone's; `SharePathTest.kt` on the phone (Stats → a picture drawn by the local website → saved, found in the phone's photos; a finished book → Android's share sheet); `share-stats`, `share-book`, `save-share-picture` `android: true`; `android/README.md`; the full check green; commit.

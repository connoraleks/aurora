# Android reader, the page on screen Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An open book shows on Android as one page or two, turns with the iPhone's curl, and has the iPhone's controls.

**Architecture:** Everything that decides something lives in `android/reader` with no Compose in it: what a page measures (`PageMetrics`), a book being read with its chapters laid out ahead (`OpenBook`), which sheets follow each other (`PageFlow`), the turn as a machine that is told the time (`PageTurner`), and the picture of a turn (`Curl`, `CurlPainter`). `android/app/.../reader` holds thin Compose on top: fingers, frames, TalkBack, controls, and `ReaderModel`. Rules shared with the iPhone that need no Android go to `android/rules`. Nothing in the app leads here until the third pull request adds files.

**Tech Stack:** Kotlin, coroutines, Android `Canvas.drawVertices` (drawn by the phone's graphics chip since Android 10, our oldest), Compose, Robolectric, Roborazzi.

**Spec:** docs/superpowers/specs/2027-01-02-android-reader-design.md (part 1)

## Global Constraints

- One way of drawing the curl for every phone from Android 10 (minSdk 29).
- Numbers are in points (dp) like the iPhone's; only `CurlPainter` and the page pictures know pixels.
- "a tap turns in about a third of a second, a drag follows the finger, and a tap during a turn finishes that turn and starts the next."
- "Two pages show side by side when the screen is wider than it is tall, with the gap on the fold of a folding phone."
- "Phones with "Remove animations" switched on turn pages without the curl": a tap changes the page in place, a swipe slides it.
- "Buttons for later parts stay out until their part": no contents, search, bookmark, settings or Story So Far button.
- Every control is a button with a name, at least 48 dp; text at least 4.5:1.
- Words are the iPhone's. Nothing about a book goes to a log.
- "Throw away a page's picture and forget that it was drawn in one step."

## Review Focus

- The screen turns, or the phone folds, in the middle of a turn or while a chapter is being laid out: the same words stay in view and no page of the old size is shown.
- Somebody taps faster than chapters are laid out, across a chapter's edge: no tap turns two pages or none, and nothing crashes.
- A book with one page, with an empty chapter, or with a chapter that can't be read: it can be turned through from end to end.
- A second finger comes down, or Android's back gesture takes the finger away, in the middle of a drag: the page goes back flat.
- TalkBack: the page's words are read in order, a page can be turned, and the focus lands on the new page.

---

### Task 1: What a page measures

**Files:** Create `android/reader/src/main/kotlin/live/bookworms/reader/page/PageMetrics.kt`; Test `.../test/.../page/PageMetricsTest.kt`

**Interfaces:**
- Produces: `data class Insets(val left: Float, val top: Float, val right: Float, val bottom: Float)`; `data class PageMetrics(val spread: Boolean, val width: Float, val height: Float, val insets: Insets)` with `fun insets(page: Int): Insets` (a right-hand page is mirrored) and `companion fun of(screenWidth: Float, screenHeight: Float, safe: Insets, style: TextStyle, spreads: Boolean = true, hinge: Float = 0f): PageMetrics?` (null under 80 points either way).

- [ ] **Step 1:** Failing tests: upright 400x800, safe top 30, bottom 20 → one page, side 34, top 44, bottom 36, width 332; margins 1.5 scale the side; 800x600 → spread, side 34, inner 31, each page `400-34-31`; 700x900 → one page; 1400x900 → each page capped at `floor(bodySize*36/sqrt(margins))`, spare shared; safe left 40 counts sideways only (`max(left,right)+8`); right-hand page mirrored; hinge 40 → inner at least 28; 70x70 → null.
- [ ] **Step 2:** `/tmp/r.sh '*PageMetricsTest'` Expected: FAIL (unresolved reference)
- [ ] **Step 3:** Implement with `PagedReaderController.metrics`'s formulas.
- [ ] **Step 4:** Same command. Expected: PASS
- [ ] **Step 5:** Commit "Measure a reader's page on Android"

### Task 2: A book being read

**Files:** Create `.../page/OpenBook.kt`; Test `.../page/OpenBookTest.kt`

**Interfaces:**
- Consumes: `Book`, `ChapterParser`, `Typesetter`, `ChapterPages`, `BookProgress`, `PageMetrics`
- Produces: `class OpenBook(book: Book, scope: CoroutineScope, work: CoroutineDispatcher, density: Float, locale: Locale)`; `data class Look(val style: TextStyle, val width: Float, val height: Float)`; `suspend fun prepare()`; `val progress: BookProgress?`; `suspend fun content(chapter: Int): ChapterContent`; `suspend fun pages(chapter: Int, look: Look): ChapterPages`; `fun ready(chapter: Int, look: Look): ChapterPages?`; `fun ahead(chapter: Int, look: Look)`; `fun keep(chapter: Int, look: Look)`; `fun charactersPerPage(look: Look): Double?`; `suspend fun place(link: String): Position?`

- [ ] **Step 1:** Failing tests on a made-up book of four chapters: two callers asking for one chapter at once get the same pages and it is laid out once; a chapter that can't be parsed is one paragraph "This chapter couldn't be displayed."; `keep(0)` drops chapter 3 and other looks, holds chapter 2; `ahead(1)` makes 0 and 2 ready; characters per page is the sum of both; `place("text/two.xhtml#b")` is that anchor's offset, a link to nowhere is null; `prepare()` gives the same total as adding `canonicalLength`; a closed scope leaves nobody waiting.
- [ ] **Step 2-4:** Red, implement (a `Mutex`-free cache of `Deferred`, main-thread confined), green. Page colors aren't part of the look: `ChapterPages.draw` takes them.
- [ ] **Step 5:** Commit "Keep an open book's chapters laid out ahead"

### Task 3: Which pages follow which

**Files:** Create `.../page/PageFlow.kt`; Test `.../page/PageFlowTest.kt`

**Interfaces:**
- Consumes: `OpenBook`, `PageMetrics`
- Produces: `data class Leaf(val chapter: Int, val page: Int)`; `data class Sheet(val first: Leaf, val second: Leaf?)`; `data class Shown(val position: Position, val sheet: Sheet, val pageInChapter: Int, val pagesInChapter: Int, val visible: IntRange, val bookPage: Int?, val bookPages: Int?, val isJump: Boolean)`; `class PageFlow(book: OpenBook, style: TextStyle)` with `val shown: Shown?`, `var onShown: ((Shown) -> Unit)?`, `suspend fun measure(metrics: PageMetrics, style: TextStyle)`, `suspend fun open(position)`, `suspend fun jump(position)`, `fun next(forward: Boolean): Sheet?`, `suspend fun waitFor(forward: Boolean): Sheet?`, `fun land(sheet: Sheet)`, `fun isBlank(leaf: Leaf): Boolean`.

- [ ] **Step 1:** Failing tests: pages in order through all chapters and back give every page once; on a spread a chapter of three pages takes two sheets, the last with a blank right page, and every chapter opens on the left; `next` at an edge not laid out is null and `waitFor` answers once it is; at the book's ends both are null; the last page's position is the chapter's whole length (100%); a jump into the middle of a page keeps the exact place, and a new measure after it shows that place; turning the page lets go of it; `measure` during `open` ends with the newest measure and one `onShown`; `isJump` only for `jump`; a one-page book has neither neighbour.
- [ ] **Step 2-4:** Red, implement after `settle`, `page(from:)` and `slots`, green.
- [ ] **Step 5:** Commit "Know which pages follow which, one at a time or two"

### Task 4: The shape of a curl

**Files:** Create `.../turn/Curl.kt`; Test `.../turn/CurlTest.kt`

**Interfaces:**
- Produces: `data class Spot(val x: Float, val y: Float)`; `data class Curl(val axis: Spot, val normal: Spot, val radius: Float)` with `past(x, y)`, `bend(x, y): Bent(x, y, z)`; `object CurlShape { MAX_TILT; baseRadius(width); of(finger, grabY, width, height): Curl; smooth; tapProgress; releaseProgress(t, startSpeed); releaseSeconds(distance, speed); draggedEdge(startX, fingerX, width, endX, turned); dragGain(startX, width, endX, turned); dragEnd(width, spread); fold(fingerX, width); goesOver(fingerX, velocityX, width) }`

- [ ] **Step 1:** Carry over every test of `ios/AuroraTests/PageCurlTests.swift` that is about `CurlGeometry`, with the same names, numbers and margins.
- [ ] **Step 2-4:** Red, port `CurlGeometry.swift` in `Double` arithmetic, green.
- [ ] **Step 5:** Commit "Bend a page on Android the way the iPhone does"

### Task 5: The picture of a curl

**Files:** Create `.../turn/CurlLight.kt`, `.../turn/CurlPainter.kt`; Test `.../turn/CurlPainterTest.kt`

**Interfaces:**
- Consumes: `Curl`, `PageTheme`
- Produces: `data class CurlLight(sheen, shade, backLift, shadow, seeThrough)` with `of(theme)`; `class CurlScene(val spineX: Float, val direction: Float, val width: Float, val height: Float, val front: Bitmap, val back: Bitmap?, val under: Bitmap, val still: Bitmap?)`; `class CurlPainter(density: Float)` with `fun draw(canvas: Canvas, scene: CurlScene, curl: Curl, theme: PageTheme)`.

How it is drawn, back to front, all in the sheet's space mirrored by `direction`:
1. `under` and `still` flat. The bend's shadow on `under`: a linear gradient across the fold from `radius` on, black at `shadow*exp(-s/shadowWidth)`.
2. The sheet's flat part: `front` clipped to `s <= 0`.
3. The turned-over part's shadow on everything with `s <= 0`, `still` included: the sheet's own rectangle mirrored over the bend, full inside and falling off with the distance to it (`flapShadow`).
4. The bend's front half, its back half and the turned-over part, as strips along the fold cut to the sheet's outline, `drawVertices` with the page as shader and each strip's light as its color. Added on top: sheen and the back's lift.
5. Lines one pixel wide, antialiased, in the edge's own color, along the turned-over part's outline and the bend's silhouette, because a mesh has hard edges.

- [ ] **Step 1:** Failing tests, drawn into bitmaps at density 2: a flat curl draws `front` pixel for pixel; a page turned right over (spread) shows `back` mirrored where `still` was and `under` where the sheet was, pixel for pixel; half-way, a mark drawn on `front` is found within 2 px of where `Curl.bend` puts it, on the flat part and on the bend; backward on a spread is the mirror image of forward; a single page's back shows its own print at `seeThrough` over the page color; Night has no pixel brighter than the page's own ink, Paper's bend has one brighter than the same bend without sheen; the shadow is darkest at the bend and gone at 5 widths; every outline of the sheet keeps a pixel between its neighbours' colors (no jagged edge).
- [ ] **Step 2-4:** Red, implement, green. Reuse arrays from frame to frame.
- [ ] **Step 5:** Draw Paper, Sepia and Night at 10, 50 and 85 percent, one page and two, to `/tmp/rlook` and look at them beside the iPhone's; fix what's off.
- [ ] **Step 6:** Commit "Draw a page curl with the phone's own canvas, from Android 10 on"

### Task 6: The turn

**Files:** Create `.../turn/PageTurner.kt`; Test `.../turn/PageTurnerTest.kt`

**Interfaces:**
- Consumes: `PageFlow`, `CurlShape`, `PageMetrics`
- Produces: `enum class TurnStyle { CURL, SLIDE, STILL }`; `class Turn(val from: Sheet, val to: Sheet, val forward: Boolean, val curl: Curl?, val shift: Float)`; `class PageTurner(flow: PageFlow)` with `var style`, `val turn: Turn?`, `val moving: Boolean`, `fun tap(forward: Boolean, now: Long): Boolean`, `fun dragStarted(x, y, velocityX, now): Boolean`, `fun dragged(x, y)`, `fun letGo(velocityX, now)`, `fun frame(now: Long)`, `fun cancel()`. Times in nanoseconds. `tap` answers false when the next page isn't laid out.

- [ ] **Step 1:** Failing tests: a tap's turn lands 0.34 s after its first frame, whatever the first frame's delay; a second tap mid-turn lands the first and starts the next (two taps, two pages); a drag to the spine and let go turns over; one let go at 300 of 466 falls back and nothing lands; a flick back from -300 falls back; `cancel()` puts a dragged page back and reports nothing; going back on one page starts turned over; on a spread backward has direction -1; `SLIDE` moves `shift` with the finger and settles; `STILL` lands within `tap` with no turn; after landing, `flow.onShown` has been called once; at the book's end `tap` is false and nothing moves; a drag beginning during a tap's turn lands it first.
- [ ] **Step 2-4:** Red, implement after `handlePan`, `turn`, `curlFrame`, green.
- [ ] **Step 5:** Commit "Turn pages by tap, drag and flick"

### Task 7: The page's pictures

**Files:** Create `.../turn/PagePictures.kt`; Test `.../turn/PagePicturesTest.kt`

**Interfaces:**
- Produces: `class PagePictures(flow: PageFlow, density: Float)` with `fun draw(canvas, leaf: Leaf, theme)` (page color, text at its insets, footer "3 of 12"), `fun picture(leaf): Bitmap`, `fun warm(sheets: List<Sheet>)`, `fun clear()`; `val made: Int` for tests.

- [ ] **Step 1:** Failing tests: the footer's ink has 4.5:1 on all three page colors; no footer in a one-page chapter; a blank page is only its color; a picture is the same as `draw`, and is made once until `clear()`; `warm` keeps only what it was given; after `clear()` the next `picture` is a new one (thrown away and forgotten in one step).
- [ ] **Step 2-4:** Red, implement (`Picture` to `Bitmap.Config.HARDWARE` on a phone, `ARGB_8888` under tests), green.
- [ ] **Step 5:** Commit "Keep the next pages' pictures ready"

### Task 8: Place, pace and what is left

**Files:** Create `android/rules/src/main/kotlin/live/bookworms/rules/{BrowsingGuard,JumpBack,Pace,PagesLeft}.kt`; tests beside.

- [ ] **Step 1:** Carry over the iPhone's tests for `BrowsingGuard`, `JumpBack`, `PaceTracker`, `ReaderPagesLeft` and `PageTimer` (`ios/AuroraTests`), same names and numbers. Times as `Instant`/seconds. Reuse `Durations.kt` where its words are the same as `PaceTracker.describe`.
- [ ] **Step 2-4:** Red, port, green.
- [ ] **Step 5:** Commit "Share the iPhone's rules for place, pace and pages left"

### Task 9: The page on screen

**Files:** Create `android/app/src/main/kotlin/live/bookworms/app/reader/BookPage.kt`, `PageTalk.kt`; Modify `android/app/build.gradle.kts` (`implementation(projects.reader)`), Test `.../test/.../reader/BookPageTest.kt`

**Interfaces:**
- Produces: `@Composable fun BookPage(book: OpenBook, state: BookPageState, style: TextStyle, theme: PageTheme, onMiddle: () -> Unit, onLink: (String) -> Unit)`; `class BookPageState(at: Position)` with `shown: Shown?`, `suspend fun jump(position)`, `fun turn(forward)`.

- [ ] **Step 1:** Failing tests in Robolectric with a made-up book: a tap at the right edge shows the next page's words, left the last one's, the middle calls `onMiddle`; a tap on a link calls `onLink` even at the edge; edges are a quarter, a fifth on a spread; a drag and a flick turn; a second finger puts the page back; two quick taps turn two pages across a chapter's edge; arrow keys, Page Up and Down and Space turn; with animations off the page changes at once; TalkBack: each paragraph is a node with its words, headings are headings, links are links, the page scrolls forward and back and has the actions "Next page", "Previous page", "Show reader controls"; rotating keeps the first word; the safe area only shrinks at one size, so showing the bars doesn't move the text.
- [ ] **Step 2-4:** Red, implement (`pointerInput` with `VelocityTracker`, `withFrameNanos` only while `turner.moving`), green.
- [ ] **Step 5:** Commit "Show a book's pages and turn them"

### Task 10: The controls

**Files:** Create `.../app/reader/{ReaderScreen,ReaderControls,BookScrubber,ReaderModel}.kt`; Test `ReaderScreenTest.kt`, pictures with Roborazzi.

**Interfaces:**
- Produces: `interface ReaderPlace { val start: Position?; val percent: Double; fun read(position: Position, percent: Double, chapter: String?); suspend fun set(position: Position, percent: Double, chapter: String?): Boolean }`; `class ReaderModel(title, author, open: suspend () -> Book, place: ReaderPlace, clock)`; `@Composable fun ReaderScreen(model: ReaderModel, onClose: () -> Unit)`. The third pull request gives the real `ReaderPlace`.

- [ ] **Step 1:** Failing tests: the book opens with no controls; a tap in the middle shows "Close book", the title with its chapter, "Page 3 of 12", "3 pages left in chapter" and the bar, and another hides them; the bar drags to a place, says its chapter and page while dragging, and "Back to page 3" takes the reader back; a jump doesn't call `place.read` until three turns later; "Set my place here" calls `place.set`, says "Your place is now …" and offers "Undo, back to …"; when it can't, "Couldn't update your place. Try again when you're online."; "Dark pages" and "Light pages" switch; a file that can't be opened says "Can't open this book" with its reason and can be closed; the system bars come and go with the controls; the screen stays awake while the page is read; there is no button for contents, search, bookmarks or settings; text at 200% doesn't cut a control.
- [ ] **Step 2-4:** Red, implement with the app's own buttons and cards, green.
- [ ] **Step 5:** Pictures: upright, controls shown, two pages, Night, 200% text. Look at each.
- [ ] **Step 6:** Commit "Read a book: the page with its controls"

### Task 11: Hand over

- [ ] `android/README.md` and `docs/architecture.md`: how a turn is drawn and where its rules are. `android/app`'s release stays the size it was plus the module's (no new library).
- [ ] Full Android check, website checks, one fresh reviewer, pull request with auto-merge.

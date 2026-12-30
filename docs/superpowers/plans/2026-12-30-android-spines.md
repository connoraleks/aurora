# Android: books standing spine-out (part 3e, first of four) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android the Library can show as spines: every section but Reading now stands spine-out, drawn from what we know of each book, with the same colors, bindings and lettering as on the iPhone and the website.

**Architecture:** The size, binding, lettering and paint of a spine are plain Kotlin in `rules`, checked against the website's answers. The Library works them out away from the main thread with its sections. The page breaks them into rows as wide as it is, one lazy item each. The covers' colors come from the website (`spine-colors`) and are kept on the phone.

**Tech Stack:** Kotlin, Jetpack Compose, supabase-kt, Robolectric and Roborazzi, UiAutomator.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 3). Second authority: `src/domain/{spines,spine-bindings,spine-advances}.ts`, `ios/Shared/{SpineFace,SpineFont,Spines}.swift`, `ios/Aurora/Shelf/{SpineViews,BookcaseViews}.swift`.

**Next, each its own plan and pull request:** the shelves' style, back and edge; keepsakes; cover art.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- `minSdk` 29. Colors from `Theme`/`Tokens`; a spine's own come from its palette, its lettering 4.5:1.
- Words are the iPhone app's, in US English.
- A spine is a picture of a book, so it doesn't grow with the text. TalkBack says all that's on it, and Covers and List show the same books.
- What a hold opens is also on the book's page (⋯), and in Covers and List.
- In the code `shelfId` is a copy's id, `stackId` a stack's.
- Fonts are the website's (SIL Open Font License), from `src/assets/fonts`.

## Review Focus

- Titles with letters the spine's face doesn't have (Chinese, Arabic, emoji), a very long one, an empty one, one that's only a subtitle: nothing crashes, nothing runs over the edge.
- A palette that's missing, unreadable, or comes later: the spine has its cloth and changes to its colors by itself. Offline they're the ones from last time.
- A page as narrow as a folded phone and as wide as a tablet, turned while it's open; a stack wider than the page.
- Dragging, holding, picking and folding work on spines as on covers, on a spine 16 dp wide too.
- A thousand books: opening the page and scrolling stay smooth; the asks for colors end.

---

### Task 1: A spine's rules

**Files:** Create `src/domain/shared-cases-looks.ts`, `shared/cases/spine-*.json` (generated), `android/rules/.../{Spines,SpineBindings,SpineAdvances}.kt`, test `SpinesTest.kt`. Modify `src/domain/shared-cases.ts`, `android/rules/.../{ColorMath,Series}.kt`.

**Interfaces — Produces:**
- `data class SpineBox(x, y, w, h: Double)`, `enum SpineBinding { Cloth, Bands, Label, Jacket, Block, Stripe }`, `enum MarkKind { Rule, Hairline, Block, Stripe, Band, Label, Diamond, Lozenge, Dot }`, `data class SpineMark(kind, box)`, `enum SpineStyle(upper, scale) { Engraved, Tech, Condensed, Poster, Heavy, Bookish, Rounded, Plain }`
- `data class SpineLayout(width, height, style, binding, marks, title: SpineTitle(box, lines, size), author: SpineAuthor?(box, text, size, across))`, sizes as shares of the shelf's height
- `Spines.layout(title, author, pages: Int, genre, series): SpineLayout`, `Spines.pages(copy: Int?, book: Int?): Int`
- `data class SpinePalette(base, accent, ink)`, `data class SpinePaint(base, accent, ink, plate, plateInk, paper, paperInk)`, `Spines.paint(palette)`, `Spines.fallback(title)`, `Spines.checked(base, accent, ink): SpinePalette?`
- `Series.genres(books: List<Pair<SeriesPlace key: String?, genre: String?>>): Map<String, String>`
- `Spines.rows(widths: List<Double>, room: Double, gap: Double): List<List<Int>>`

- [ ] Case files: `spine-layouts` (the sample's books with their series, every genre and none, thin to thick, no author, other alphabets, accents, emoji, empty, subtitles), `spine-paints` (the sample's palettes, black, white, gray, vivid, middling), `spine-fallbacks`, `spine-palettes` (good, uppercase, unreadable, not a color), `series-genres` (tied, none, one).
- [ ] `SpinesTest` replays them and checks `rows`: as many as fit, one too wide alone, none. RED, then GREEN. Commit.

### Task 2: The covers' colors

**Files:** Modify `data/{LibraryBackend,SupabaseLibrary}.kt`, the fake. Create `library/SpineColors.kt`. Test `SupabaseLibraryTest`, `library/SpineColorsTest.kt`.

**Interfaces — Produces:**
- `LibraryBackend.spineColors(): SpineColorsAnswer(palettes: Map<String, SpinePalette>, pending: Int)` (`POST spine-colors {}`), unreadable ones left out
- `class SpineColors(backend, shelf, copies, userId) : ViewModel { val palettes: StateFlow<Map<String, SpinePalette>>; fun find() }`

- [ ] Failing tests: the request; what was kept shows before anything answers; all known, nothing is asked; asks again while some are pending, a second apart, six times at most; a failure is tried at the next load; covers nobody can read aren't asked for again until your books change; one search at a time; only colors of books you still have are kept.
- [ ] Implement, run, commit.

### Task 3: Spines on the page

**Files:** Create `design/SpineFace.kt` (one spine drawn), `library/SpineShelf.kt` (rows, taps, stacks, missing ones), `res/font/{cinzel_bold,exo2_bold,oswald_semibold,bebas_neue,anton,libre_baskerville_bold,fredoka_semibold}.ttf`. Modify `library/{LibraryView,Shelves,LibraryScreen,StackPage,BookDrag,LibraryOptions}.kt`, `shell/{MainScreen,SubPage}.kt`, `credits` where the fonts are named. Test `library/SpinesScreenTest.kt`, `LibraryModelTest`, `library/SpinePictures.kt`.

**Interfaces — Produces:**
- `Layout.Spines("spines", "Spines")` between Covers and List; `SectionView.spines: Map<String, SpineLayout>` by copy id and missing book's id, empty where covers show (`reading`, and every other layout)
- `class SpineRoom(width: Dp, palettes: Map<String, SpinePalette>)` with `tall: Dp` (150, from a page of 600 dp on 190), passed to `shelves(…)`
- `@Composable SpineFace(layout, palette, tall: Dp, modifier)`

**Looks and behaves:** 2 dp between spines, 4 dp at a row's ends; each row on a ledge 11 dp high that reaches 6 dp past it, 22 dp to the next. A stack's books lean together 1 dp apart, twelve at most and no more than fit the row, and open as one. A missing book is a dashed place at least 0.16 wide with "+" and its title, and opens its page. A picked one is outlined with a mark at its head, the others fade. TalkBack: "#2 Dune by Frank Herbert, 40%", "rated 4.5 of 5", "<name>, stack of 3 books", "#3 Title, not in your library".

- [ ] Failing tests: Reading now shows covers and the rest spines; the choice is kept; a tap opens, a hold shows the menu; picking; a stack opens and is picked as one; a missing one; a section folds; drag one spine before another, onto another to stack them, into another section; rows break by the page's width; colors that come later show; largest text.
- [ ] Implement, run, look at the pictures (phone, fold, tablet, night, paper, picking, missing, a stack, other alphabets) beside `docs/spines/ios-paper-470.jpg`, commit.

### Task 4: The simulated phone and the list

- [ ] `StacksPathTest`: show the Library as spines, close and reopen the app, it still does; open a book from its spine.
- [ ] `app-features.ts`: `library-views`. `android/README.md`. Full Android check, the slowed layout run, website checks for `src/domain`. Commit.

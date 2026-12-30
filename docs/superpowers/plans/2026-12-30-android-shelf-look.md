# Android: the bookcase's look (part 3e, second of four) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android your books stand on the shelves you picked (oak, walnut, white or glass), with what's behind them and the edge you picked, and you can change all three, the same as on the iPhone.

**Architecture:** The choices, their colors and what a label says are plain Kotlin in `rules`, checked against the website's answers. A view model holds your look, kept on the phone. The pages read it from a composition local. The first tile of each row of covers draws what belongs to the whole row behind it (back, shades, glows, board), because it's drawn before its neighbors; a row of spines draws its own. Nothing depends on where the page is scrolled.

**Tech Stack:** Kotlin, Jetpack Compose, supabase-kt, Robolectric and Roborazzi, UiAutomator.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 3). Second authority: `src/domain/{shelf-look,shelf-label,app-theme}.ts`, `ios/Aurora/Design/ShelfLookViews.swift`, `ios/Aurora/Friends/{ShelfLookEditorSection,ShelfChoices}.swift`, `ios/Aurora/Shelf/{BookcaseViews,SpineViews,ShelfView,LibrarySheets}.swift`.

**Next, each its own plan and pull request:** keepsakes; cover art. The rest of "Customize your page" comes with the people stage.

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- `minSdk` 29. A shelf's colors are its own; everything else from `Theme`/`Tokens`. Text 4.5:1, targets 48 dp.
- Words are the iPhone app's, in US English.
- Saving a look leaves your keepsakes and their places alone: only the columns that changed are sent.
- Nothing looks saved until the database said yes, or it's visibly put back.
- Sizes: board 11 (lit top 2, dark foot 1), reaching 6 past the books; label 32 high, growing with the text up to 1.6 times, 7 of board above and 5 below; a back rises 18 (Blur) or 12 (panel); between rows with labels the back's rise or 14, with a thin edge 22, or 30 with a back.
- Without a shelf style nothing changes but the glow behind what you're reading.

## Review Focus

- Text at its largest, long titles, a rating with half stars, a series number and a year at once: a label never grows wider than its cover or higher than its board.
- Every theme and mode with every back: the places of missing books and their words stay readable, pale covers stand out.
- A row that isn't full, a folded shelf, a shelf of only missing books, a page from right to left, 4 or more columns: one board per row, as wide as the page, nothing drawn over a neighbor's cover or the label above.
- Picking styles quickly, offline, or while an older answer is on its way: what shows is the last one that was saved or asked for.
- Dragging, holding, picking and folding work as before on every edge.

---

### Task 1: The choices and their colors

**Files:** Modify `src/domain/shared-cases-looks.ts`, `android/rules/.../AppTheme.kt`, `Bookcase.kt`. Create `android/rules/.../ShelfLook.kt`, `ShelfLabels.kt`, test `ShelfLookTest.kt`; `shared/cases/shelf-*.json` (generated).

**Interfaces — Produces:**
- `enum ShelfStyle(key, label) { None, Oak, Walnut, White, Glass }` with `board: BoardColors?`, `labels: LabelColors?`, `wood: Pair<String, String>?`; `data class Tint(color: String, alpha: Double = 1.0)`; `BoardColors(top, from, to, edge: Tint)`, `LabelColors(fill, ink, quiet, star: Tint)`
- `enum ShelfBack(key, label) { None, Blur, Wood, Color }`, `enum ShelfEdge(key, label) { Labels, Thin, Names }`
- `data class ShelfLook(style = None, back = Blur, edge = Labels)`, `ShelfLook.of(style: String?, back: String?, edge: String?)`
- `AppTheme.shelfBack(theme, mode): String`, `shelfColor(theme, mode): String`, `shelfHaze(theme, mode): Tint?`, `SHELF_INK`, `HAZE = 0.62`
- `data class ShelfLabel(number: String?, title: String, second: SecondLine, end: String?)`; `ShelfLabels.book(title, author, status, percent, rating, number, year)`, `.stack(name, count, years)`, `.missing(title, number)`, `.rating(ratings: List<Int?>): Int?`

- [ ] Cases: `shelf-styles` (label, board, label colors, wood of each), `shelf-look-rows` (good, unknown, missing), `shelf-colors` (every theme, both modes), `shelf-labels`, `shelf-ratings`. `ShelfLookTest` replays them. RED, GREEN. Commit.

### Task 2: Your look, read and saved

**Files:** Modify `data/{LibraryBackend,LibraryRows or Rows,SupabaseLibrary}.kt`, `FakeBackend`. Create `library/ShelfLooks.kt`. Test `SupabaseLibraryTest`, `library/ShelfLooksTest.kt`.

**Interfaces — Produces:**
- `LibraryBackend.shelfLook(): ShelfLook`, `saveShelfStyle(style)`, `saveShelfLook(look)` (three columns)
- `class ShelfLooks(backend, copies, userId) : ViewModel { val look: StateFlow<ShelfLook>; val problem: StateFlow<String?>; fun load(); fun pick(style); suspend fun save(look): Outcome; fun told() }`

- [ ] Failing tests: the requests; the kept one shows before anything answers; somebody who never chose; a pick shows at once and is saved; a failed one goes back to the last saved with "Couldn't change your shelves. Try again."; three quick picks save the first and the last; an answer from before a pick doesn't undo it; a failed save changes nothing.
- [ ] Implement, run, commit.

### Task 3: Shelves drawn

**Files:** Create `design/ShelfFace.kt` (face, back, board, label), `library/ShelfRow.kt` (what a row draws). Modify `design/{Dress,BookCover,Progress}.kt`, `library/{Shelves,SpineShelf,StackTile,MissingBook,StackPage,LibraryScreen}.kt`, `shell/MainScreen.kt`. Test `library/ShelfRowTest.kt`, `library/ShelfLookScreenTest.kt`, `library/ShelfPictures.kt`.

**Interfaces — Produces:**
- `Dress.shelf: ShelfTones(back, backLit, color, colorLit: Color, haze: Color)`
- `class ShelfFace(look, text: Float)` with `board`, `labels`, `height: Dp`, `labelHeight: Dp`, `mirrors`, `rowGap(back)`; `class BackPaint(kind: Haze/Panel/Planks, from, to, haze)` with `rise`; `LocalShelfLook`, `@Composable shelfFace(): ShelfFace?`, `shelfBack(): BackPaint?`
- `Modifier.shelfRow(row: RowOnShelf, face, back, …)`, on the first tile of a row

- [ ] Failing tests: tile and board heights for each edge at text 1, 1.6 and 2; which gap is over the first and the other rows; a label's words for a book, a stack and a missing one; no label where there's no style or in a list; a stack's average stars on a thin edge; TalkBack says the same as before.
- [ ] Pictures: each style with labels; each back; each edge; spines on boards; 4 columns; right to left; largest text; Night and Paper; a picked theme. Look at each beside the iPhone's.
- [ ] Implement, run, commit.

### Task 4: Shade, glow and mirror

**Files:** Create `design/ShelfLight.kt`. Modify `design/Backdrop.kt`, `library/ShelfRow.kt`. Test `design/ShelfLightTest.kt`, the pictures.

- [ ] The Blur back's shade (8 past a cover, blurred 14; a row of spines as one outline, raised 4), the glow behind what you're reading (0.6, Calm 0.34, times the strength; none with Plain), the glass board's mirrored covers. Tests: none with Plain, no glow for a book you aren't reading, pictures.
- [ ] Implement, run, commit.

### Task 5: Changing it

**Files:** Create `library/BookcaseLook.kt`. Modify `library/{LibraryOptions,LibraryScreen}.kt`, `design/{Fields,Sheet}.kt`. Test `library/BookcaseLookTest.kt`, pictures.

- [ ] "Filter and view" has Shelf style (five tiles, three across with large text, none for List) and the row "Bookcase look"; the sheet has a sample, Shelf style, and with one Shelf edge and Shelf back, saved together. Failing tests: a tap changes the shelves behind the sheet; a failed one says so there; the sheet saves once, stays open when that fails, asks before it drops changes, and keeps them when the phone turns.
- [ ] Implement, run, commit.

### Task 6: On the phone, and the lists

- [ ] `StacksPathTest`: pick Oak, see the label's words, close and open the app, still Oak. `android/phone/reader.mjs` keeps `user_settings`.
- [ ] `app-features.ts` `bookcase-look` `android: true` (the test says which words), `android/README.md`, the full Android check, `npx vitest run src/domain`, `npx tsc --noEmit`, the slowed run.
- [ ] Fresh review of the whole branch, one fix pass. Pull request with auto-merge.

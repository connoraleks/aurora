# Android Keepsakes Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The keepsakes your stamps came with stand among your books in Android's Library, can be looked at, moved, put away and set out, as on the iPhone.

**Architecture:** The rules (which exist, where each stands, where one let go lands) and the drawings are Kotlin copies in `android/rules`, checked against cases made by the website's code. `ShelfLook` carries what's set out and where; `ShelfLooks` changes it. The shelves put keepsakes between books as one more kind of thing on them, and the drag layer that carries books carries them too.

**Tech Stack:** Kotlin, Compose, Supabase (`user_settings`, `user_achievements`), Robolectric, Roborazzi.

**Spec:** `docs/superpowers/specs/2026-12-29-android-books-design.md` (part 3), `src/domain/shelf-look.ts`, `ios/Aurora/Shelf/{KeepsakeDrag,KeepsakeMenu,KeepsakeSheet}.swift`, `ios/Aurora/Friends/ShelfLookEditorSection.swift`, `ios/Aurora/Design/ShelfLookViews.swift` (KeepsakeView, KeepsakeTile).

## Global Constraints

- No changes to the iPhone app, the website's pages or the database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- Words are the iPhone's in US English. ✕ closes. 48 dp targets, 4.5:1 text, text grows with the phone.
- Whatever holding or dragging does also has a visible button or menu item.
- Nothing looks saved until the database said yes, or it's visibly put back. A lost answer is looked up before it's called a failure. Double taps do nothing.
- Colors of a keepsake are its own, the same Night and Paper.
- Keepsakes stand only in the whole Library: not while it's narrowed (search, status, type, tag), not on a shelf of your own, a stack's or a series' page, and not in List.

## Review Focus

- A keepsake whose stamp is gone, whose book has left, or whose section isn't there (other grouping, folded, empty): it doesn't show, or finds its own place; nothing crashes and nothing is lost from what's stored.
- Seven keepsakes on one short shelf, two bookends around no books or one book, a shelf with only missing books, right to left, 3 and 4+ columns.
- Moving or putting away offline, twice quickly, while another change is being saved, and after another device changed the look.
- Dragging: from the last row to the first section, onto a folded shelf, beside a spine, while the page scrolls; a book still drags as before, and neither can be dropped as the other.
- Largest text and TalkBack: each keepsake is said once, with what a tap does; the editor's tiles say number and stamp; every action works without dragging.

---

### Task 1: The rules and drawings

**Files:** Create `src/domain/shared-cases-keepsakes.ts`, `android/rules/src/main/kotlin/live/bookworms/rules/{Keepsakes,KeepsakeArt}.kt`, `android/rules/src/test/kotlin/live/bookworms/rules/KeepsakesTest.kt`. Modify `src/domain/shared-cases.ts` (register), `ShelfLook.kt`, `ShelfLabel.kt`.

**Produces:**
- `enum class Keepsake(key, label, stamp, stampName, goal)` with `says` ("Plant, a keepsake from the On a roll stamp"), `art: List<Layer>`, `tall: Double` (keepsakeHeight)
- `data class KeepsakeSpot(section: String, before: String? = null, order: Double? = null)`
- `object Keepsakes { MOST = 7; WIDE = 0.82; clean(JsonElement?): List<Keepsake>; cleanSpots(JsonElement?): Map<Keepsake, KeepsakeSpot>; json(spots): JsonObject; earned(stamps); toggled(out, keepsake, earned): Toggled; standing(sections, out, spots): List<List<Keepsake>>; gaps(section, tiles: List<List<String>>, standing, spots): List<List<Keepsake>>; placed(out, spots, keepsake, section, tiles: List<ShelfTile>, at): KeepsakeSpot?; nearest(boxes: List<TileBox>, x, y): Pair<Int, Boolean>?; stand(keepsakes): Double; stand(index, first, all, columns): Double }`
- `ShelfLook(style, back, edge, keepsakes: List<Keepsake> = emptyList(), spots: Map<Keepsake, KeepsakeSpot> = emptyMap())`, `ShelfLook.moving(keepsake, spot?)`
- `ShelfLabel.keepsake(keepsake)`

**Cases (from the website's code):** `keepsakes` (every one: name, stamp, stamp name, goal, height, art), `keepsakes-clean`, `keepsake-spots-clean` (bad section, 201 letters, uppercase before, order 1001, unknown keepsake, array), `keepsakes-earned`, `keepsake-toggles` (on, off, not earned, an eighth), `keepsakes-standing` (more keepsakes than sections, chosen, chosen section missing, the pair of bookends, no sections), `keepsake-gaps` (before a book in a stack, book gone, left bookend unmoved, order ties), `keepsake-places` (own place gives null, between two keepsakes, first, last, past ±1000), `keepsake-nearest`, `keepsake-stands`. The row-in-a-grid stand is the iPhone's own (`ShelfLook.stand(index:…)`) and gets plain tests with its test file's numbers.

- [ ] Write the case file and `KeepsakesTest`; `npm run -s cases`; run `/tmp/g.sh :rules:test --tests '*KeepsakesTest*'`: fails to compile (no `Keepsake`)
- [ ] Write the rules and the art; the same command: passes. Commit.

### Task 2: The account

**Files:** Modify `data/{LibraryBackend,SupabaseLibrary}.kt`, `library/ShelfLooks.kt`; tests `SupabaseLibraryTest`, `ShelfLooksTest`, `FakeBackend`.

**Produces:**
- `Backend.shelfLook(): Bookcase` where `data class Bookcase(val look: ShelfLook, val earned: List<Keepsake>)`: `user_settings` and `user_achievements` (`key`) side by side; what's set out without its stamp is left out
- `Backend.saveShelfLook(look)` also writes `bookcase_keepsakes`, never the spots; `Backend.moveKeepsake(keepsake, spot?)` reads `bookcase_keepsake_spots`, changes one, writes them; `Backend.putAway(keepsake)` reads `bookcase_keepsakes`, takes it out, writes
- `ShelfLooks.earned: StateFlow<List<Keepsake>>`, `ShelfLooks.move(keepsake, spot?): Outcome`, `ShelfLooks.putAway(keepsake): Outcome`: shown at once; on failure back to where it was, in its old turn; unsure answers are looked up; they wait their turn behind other saves and keep a style picked meanwhile. Words: "Couldn't move the plant. Try again.", "Couldn't put the plant away. Try again.". The kept copy has all of it, and an old copy of three parts still reads.

**Tests:** requests as sent (method, columns, body); another keepsake's spot survives; put away keeps the order; fails → back in its place; unsure and saved → stays; unsure and not → back; two moves quickly → last wins; a pick of a style during a move keeps both; a full save doesn't touch spots; copy round trip and old copy.

- [ ] Tests, watch them fail, code, pass, commit.

### Task 3: Standing among the books

**Files:** Create `design/KeepsakeFace.kt` (draws one), `library/Keepsakes.kt` (what stands where). Modify `library/{Shelves,ShelfRow,SpineShelf}.kt`, `LibraryScreen.kt`; test `library/KeepsakesOnShelvesTest.kt`, `KeepsakeScreenTest.kt`, pictures.

**Produces:**
- `KeepsakeFace(keepsake, modifier)`: a 48 by 72 box standing on its foot, no words
- `sealed interface OnShelfThing { Thing(Placed), Missing(MissingBook), Keep(Keepsake, last: Boolean) }`, `LibraryView.withKeepsakes(look): Map<String, List<OnShelfThing>>` (section key to what stands there in order, by `Keepsakes.standing` over sections that have something and `gaps`)
- `coverRows` and `spineRows` take that list. A row of only keepsakes is as tall as its tallest (`stand`). On boards with labels a keepsake has a label with its name and stamp. Without a style a soft shadow lies under it. Among spines one between books is 0.4 of the shelf's height wide; those after the last book share what's left of the row, 0.15 to 0.5 each.
- TalkBack: `keepsake.says`, button, "Look closer". While you're picking several, a keepsake stands there and does nothing.

**Tests:** order in a section with gaps; folded and narrowed show none; elsewhere none; row heights with only keepsakes; every board one line at 405..420 dp; spines: last ones shrink before a new row; missing-only shelf; right to left.

- [ ] Tests, watch them fail, code, pass, pictures (oak covers with labels, thin, no style, spines, right to left) beside the iPhone's, commit.

### Task 4: Up close, moved and put away

**Files:** Create `library/KeepsakeCard.kt`. Modify `LibraryScreen.kt`; test `KeepsakeScreenTest`.

**Produces:** a tap opens a sheet "Plant" with the drawing on a bit of your shelf in your accent's light, "A keepsake from the On a roll stamp", "Earned by: read 7 days in a row", and rows "Move to" (with where it stands: a shelf's name, or "Automatic, now on Finished 2026"), "Put away" and "Bookcase look". "Move to" shows the shelves with "Automatic" first and the one it was moved to picked. Holding a keepsake opens a menu with the same. After: "Plant moved to Reading now", "Plant finds its own shelf now", "Plant put away". A failure says so over the page.

**Tests:** each path by tap and by hold; what's sent; the note; failure puts it back and says why; the keepsake put away elsewhere closes the card; turned phone keeps the card open.

- [ ] Tests, watch them fail, code, pass, commit.

### Task 5: Carrying one

**Files:** Modify `library/{BookDrag,DragLayer,LibraryScreen}.kt`; tests `BookDragTest`/`DragScreenTest` neighbors, `KeepsakeScreenTest`.

**Produces:** `BookDrag.carried: Carried?` = `Carried.Book(row)` or `Carried.Keep(keepsake)`; for a keepsake `Spot.On(section, placed or keepsake)`, `Drop.Stand(section, keepsake, spot)`; where between two things is by `Keepsakes.nearest` over the section's places and `Keepsakes.placed`; a bar shows it, a dashed frame around the shelf when it goes to its end (on its name, or folded). Your shelves' names don't come up for a keepsake, and a book can't be dropped on one as on a book: it counts as the shelf.

**Tests:** between two books, at the end, before a stack, onto a name, onto a folded shelf, back to its own place (nothing sent), on another section after scrolling; a book over a keepsake; right to left.

- [ ] Tests, watch them fail, code, pass, commit.

### Task 6: Setting them out, and the phone test

**Files:** Modify `library/{BookcaseLook,LibraryOptions}.kt`, `src/domain/app-features.ts` if keepsakes have their own line, `android/README.md`, `android/phone/reader.mjs` (a reader with a stamp), `StacksPathTest`.

**Produces:** in Bookcase look, after the back: "Keepsakes", "2 of 7 set out", two columns (one at large text): drawing (gray and faint without its stamp), name, "On a roll stamp" or "Not yet: read 7 days in a row", a number badge once out; a tap sets it out or puts it away until Save; why a tap did nothing is said there. The sample shows what's out. Words go back to the iPhone's: "Shelf edge, back and keepsakes", "What's behind your books and keepsakes, so pale ones stand out. …". The text under it: "Tap a keepsake to set it out, and again to put it away. Each finds a shelf of its own at the end of a section; tap one on your bookcase to see it up close or move it to another shelf."

**Tests:** set out and saved; an eighth; one not earned; put away and back; kept when the phone turns; nothing to ask when back to how it was. Phone: set the plant out, see it on the shelf, move it, check `user_settings`, open the app again.

- [ ] Tests, watch them fail, code, pass, commit.

### After the tasks

- [ ] `/tmp/full.sh`, the slowed run, `npx eslint src/domain`, `npx vitest run src/domain`, `node scripts/merge-order.mjs`: all pass
- [ ] choices.md section, side-by-side picture, one fresh review, pull request

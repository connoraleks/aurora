# Android, your page, second pull request: Customize your page. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** what your page says and shows is changed on the phone: status, theme, Top 8, favorites, questions, a featured review and shelf, the order of it all, and how others see your bookcase.

**Architecture:** `rules` holds what may be saved, checked against the website by shared cases. `YourPage` (a ViewModel of the account) knows your page as you wrote it and saves one step at a time, only the columns that changed. "Customize your page" is a page of rows that say what's chosen now; a row opens its step's own sheet, and so do Change, Pick and Add on your page. "How others see your bookcase" saves each change at once through `PersonModel`, whose page redraws with it.

**Tech stack:** Kotlin, Compose, supabase-kt: what's there already.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md`, part 3. The bookplate and the profile picture, which are drawings and a photo, come in the next pull request, then the guestbook, achievements and friends' trophies, then the library card, the public page's switch and Make it yours.

## Global constraints

- Each step saves by itself, and only its own columns (the iPhone saves all of them together): what was changed on another device since stays. A book and its note go together, and a theme choice and its color.
- Nothing looks saved until the database said yes, or it's put back in sight. After a lost answer the page is asked before anything is sent again. Double taps do nothing.
- Closing a step with changes asks first. Nothing can be changed before your page is known: a page that didn't load would be saved as an empty one.
- No button for the bookplate, the picture, the library card, the public page, the guestbook or achievements. Their panels can be put in order and hidden, because friends on the iPhone and the website see them already.
- Everything dragged can also be moved by a menu. 48 dp targets, 4.5:1 text, text that grows. The iPhone app's words.

## Review focus

- Two devices: a Top 8 changed on the website while the step is open here, then saved here; an order saved by an app that knows a panel this one doesn't.
- A status older than a week: what the step says, and that saving it again unchanged isn't offered as if it would show.
- A shelf or a review featured and deleted since; a review whose words were emptied.
- The answer lost while Top 8 is saved, whose books are replaced as a whole.
- "How others see it": quick changes one after another, the first failing; hiding dates while grouped by year; a thirteenth pin.

## Tasks

### Task 1: what may be saved, with shared cases

**Files:** new `src/domain/shared-cases-customize.ts`, `shared-cases.ts`; `rules/{ProfileShowcase,ProfileSpace,ProfileBookcase}.kt`, new `rules/FavoritePicks.kt`; tests `ProfileShowcaseTest`, `ProfileSpaceTest`, `ProfileBookcaseTest`, `FavoritePicksTest`.

**Produces:**
- `Panel.label`, `Panel.hint`; `PagePanels.placing(order)`, `showing(panel, on)`, `stored: Stored(order: List<String>, hidden: List<String>)` (the usual order is stored as none).
- `ProfileShowcase.suggested(library: List<String>, chosen, most = 6): List<String>`, `cleanAnswers(answers)`, `MOST_ANSWERS`, `LONGEST_ANSWER`.
- `PageStatus.until(now, zone): String` ("Shows until Jan 7"), `shows(now)`, `MOST = 80`-like limits taken from the website's constants.
- `ProfileBookcase.grouped(by)`, `showingDates(on)`, `pinning(key, on, showing): Pinned` (`Done(bookcase)` or `Refused(words)`), `companion pinnable(key)`, `pinChoices(sections, pinned): List<PinChoice(key, title, pinned)>`.
- `FavoritePicks.adding(books, book)`, `same(title, author, title, author)`, `TOP = 8`.

- [ ] Cases `panels-to-store`, `panel-words`, `suggest-names`, `clean-prompts`, `status-until`, `change-page-bookcase`, `toggle-pin`, `pin-choices`; `npm run -s cases`, the website's case test. Fail, build, pass.
- [ ] Commit.

### Task 2: your page as you wrote it, and saving a step

**Files:** new `data/MyPageBackend.kt`, new `data/SupabaseMyPage.kt`, `FakeBackend.kt`, new `friends/YourPage.kt`, `friends/PersonModel.kt`; tests `SupabaseMyPageTest`, `YourPageTest`, `PersonModelTest`.

**Produces:**
- `data class MyPage(status: String, statusAt: String?, pinned: Boolean, top: List<SpaceBook>, favorites: Favorites, genres: List<String>, answers: List<PromptAnswer>, reviewId: String?, shelfId: String?, panels: PagePanels)`; `internal fun MyPage.changes(to): JsonObject` (status with its pin, order with what's hidden).
- `interface MyPageBackend { suspend fun myPage(): MyPage; suspend fun savePage(from, to); suspend fun saveTop(books: List<String>); suspend fun saveBookcase(from: ProfileBookcase, to: ProfileBookcase) }`.
- `class YourPage(backend, userId, notes) : ViewModel { val page: StateFlow<MyPage?>; suspend fun load(): Boolean; suspend fun save(change: (MyPage) -> MyPage): Outcome }`: one at a time; the change is made to what's known then; a lost answer is settled by asking.
- `PersonModel.arrange(change: (ProfileBookcase) -> ProfileBookcase): Outcome`: shows at once, saves in turn, and puts back what didn't save.

- [ ] Tests: one read of `profile_pages` with `MY_PAGE_COLUMNS`, one of `top_books`, one of `profiles.favorite_genres`; a save sends only what changed, and nothing when nothing did; no row yet is the usual page; a review or shelf that's gone reads as none; genres saved after the page, and the words when only they failed; a lost answer that did arrive counts as saved, one that didn't fails; an account that can't be asked since is asked before the next save. `arrange`: hiding dates sends the grouping with it when that moves; the second of two quick changes survives the first one's failure. Fail, build, pass.
- [ ] Commit.

### Task 3: Customize your page, with its words and its order

**Files:** new `friends/CustomizePage.kt` (the rows), new `friends/PageSteps.kt` (`StepSheet`: the frame every step has), new `friends/StatusStep.kt`, `QuestionsStep.kt`, `ArrangeStep.kt`; `shell/{Places,MainScreen}.kt`; tests `CustomizePageTest`, `PageStepsTest`.

**Produces:** `enum class PageStep { Status, Theme, Look, Top, Favorites, Questions, Featured, Arrange }` in the iPhone's order; `CustomizeKey`; `@Composable PageSteps(step, your, …, saved, close)` which draws the one that's open.

- [ ] Tests: each row says what's chosen now ("None", "3 of 8", "4 picked", "2 answered", "10 of 12 showing", "Oak, 2 keepsakes", "Night, Old library, Dune"); a row is one stop; status stops at its limit, counts, says until when, "It stopped showing on Dec 5. Change it or pin it to show it again."; the pin only with words; a fourth question isn't offered, a question picked twice neither, an empty answer isn't kept; panels in order by drag and by menu, switched off, saved together; not loaded: the words and Try again, no Save; closing with changes asks. Fail, build, pass.
- [ ] Commit.

### Task 4: books, names, a review and a shelf

**Files:** new `friends/TopStep.kt`, `FavoritesStep.kt`, `FeaturedStep.kt`, `FavoriteBookSheet.kt`; `settings/GenresPage.kt` (its chips and field become `GenreChoices(picked, change)`); tests `PageBooksTest`.

- [ ] Tests: numbered books, removed by their own button, moved; "Add a book" finds yours first, then others ("In your library", "More books"), one you don't have is added to the catalog and never to your library, "Added" takes it off again, the eighth closes it; five authors at most, typed or from your library's; genres as in Settings; "Pick one of your reviews" offers only books with a review, with its stars and its first words; the shelf from a menu with how many books; both can be taken off; no review or shelf yet says how to make one. Fail, build, pass.
- [ ] Commit.

### Task 5: how others see your bookcase

**Files:** new `friends/OthersSee.kt`, `friends/{TheirBookcase,TheirBooks}.kt`; tests `OthersSeeTest`.

- [ ] Tests: "How others see it: By author" on your own bookcase only; Bookcase look; the groups with Year read off while dates are hidden and why; Stack series; dates; pins with "Pinned" and "Not pinned" said, first in their order; the thirteenth refused with its words; the page behind changes at once and back when it fails. Fail, build, pass.
- [ ] Commit.

### Task 6: the doors on your page

**Files:** `friends/{PersonPage,PersonPanels,PagePanels,PageHeader,FavoritesCard}.kt`, `theme/ThemeSheet.kt` (`atBook`), `shell/{YouPage,MainScreen}.kt`; tests `YouPageTest`, `PersonPageTest`.

- [ ] Tests: "Customize" in the header; an empty Top 8 with "Pick" and an empty Favorites with "Add" and their words, on your page only; "Change" on the theme book (Theme and colors, at the book), Top 8, favorites, review and shelf opens that step and closing it is back on the page; a hidden panel stays away on your page too; the page shows what was saved right after; nobody else's page has any of it. Fail, build, pass.
- [ ] Pictures: the rows, each step, How others see it and your page with empty panels, at every size of phone, on Night and Paper; looked at beside the iPhone's.
- [ ] Commit.

### Task 7: the phone, and the papers

- [ ] The saves once against the real database: a throwaway `supabase/tests/zz-page.test.ts` saves each step's columns as a reader, as somebody else, and with another's review; then it goes.
- [ ] Phone test: you write a status, pick two books for your Top 8 and hide a panel; the made-up friend's page shows it to a second reader.
- [ ] `app-features.ts`: `customize-page`, `top-8`, `featured`, `page-bookcase`. `docs/architecture.md`.
- [ ] Full Android check, website tests; one fresh review; pull request.

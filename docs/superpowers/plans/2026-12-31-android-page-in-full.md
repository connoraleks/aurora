# Android, your page, first pull request: a page in full. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** somebody's page shows all its owner put on it, in the owner's order and theme, and the You tab becomes your own page as your friends see it.

**Architecture:** `rules` reads what the database sends of a page (`ProfileSpace`), picks the books behind the favorites and the banner (`FavoriteBooks`), and writes the reader portrait, all checked against the website by shared cases. `PersonModel` asks for the page's space right after who it is, and for the portrait and the quotes with the rest of their reading. `PersonPage` dresses itself in the owner's theme and draws one line per panel; the You tab is the same page with your own name.

**Tech stack:** Kotlin, Compose, supabase-kt, ktor, coil: what's there already.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md`, part 3. This is the first of four pull requests: Customize and the profile picture come second, the guestbook, achievements and friends' trophies third, the library card, the public page's switch and Make it yours last.

## Global constraints

- What you may see is the database's answer each time the page comes up. What it leaves out goes from the screen and from the kept copy. Nothing of somebody you blocked stays.
- No button for what a later pull request brings: no Customize, Change, Pick, Add, Library card or "How others see it"; no achievements, guestbook or trophies.
- A theme colors one person's page, not the app: the tabs, sheets and every other page keep yours.
- Until a page's theme is known it wears your app's look, never the default one.
- The iPhone app's words. 48 dp targets, 4.5:1 text on every theme, text that grows. Swear words are covered by your own setting.
- Nothing about anybody else in a log, a crash report or the usage stats.

## Review focus

- The owner took their library away between two visits: Top 8, theme book, review, shelf, portrait, quotes and glow from before.
- A page dressed in a light theme on a phone at night, and the way back: the phone's own bars, the back button, the tabs.
- A page with nothing on it, one with every panel hidden, and one whose stored order holds a panel this version doesn't know.
- A spoiler in a featured review, and a quote from a book you haven't started: covered for TalkBack too, and again on the next visit.
- Your own page: changing a book, a quote or your name elsewhere and coming back; no connection at the first start.

## Tasks

### Task 1: the page's rules, with shared cases

**Files:** `src/domain/shared-cases-profile.ts`; new `rules/ProfileSpace.kt`, `rules/ProfileShowcase.kt`; tests `ProfileSpaceTest.kt`, `ProfileShowcaseTest.kt`.

**Produces:**
- `enum class Panel(val key: String)` in the website's order; `data class PagePanels(order: List<Panel>, hidden: List<Panel>)` with `visible`, `companion of(order, hidden)`.
- `@Serializable data class SpaceBook(id, title, authors, coverUrl)`; `PageStatus(text, setAt, pinned)` with `age(now: Instant)`; `ThemeBook(book, note)`; `Favorites(authors, series)`; `PromptAnswer(prompt: Prompt, answer)` with `enum class Prompt(key, label)`; `FeaturedReview(book, rating: Int?, review, spoilers)`; `FeaturedShelf(id, name, description, count, books)`.
- `@Serializable data class ProfileSpace(status, theme: PageTheme, showsBooks, topBooks, themeBook, panels, favorites, prompts, review, shelf)`, `companion of(raw: JsonElement?)`, `val glow: List<SpaceBook>`.
- `object ProfileShowcase { fun cleanNames(…); fun excerpt(review): Excerpt(text, cut) }`.

- [ ] Cases `page-panels`, `page-space` (null, `{}`, a full one, wrong types everywhere, custom colors without a color, a ninth book, a prompt twice), `page-glow`, `status-age`, `clean-names`, `review-excerpt`; run `npm run -s cases` and `npx vitest run --project unit src/domain/shared-cases.test.ts`.
- [ ] Kotlin tests replay them and fail; build; pass.
- [ ] Commit.

### Task 2: the books behind the favorites, the portrait and the public page

**Files:** new `src/domain/shared-cases-portrait.ts`; `shared-cases-profile.ts`, `shared-cases.ts`; new `rules/FavoriteBooks.kt`, `rules/ReaderPortrait.kt`, `rules/PublicPage.kt`; `rules/SeriesShelves.kt` (a shelf tells its `keys`), `rules/SharePictures.kt` (`Moment.Portrait`); tests.

**Produces:**
- `class FavoriteBooks(authors: List<Stack>, series: List<Stack>, otherAuthors, otherSeries, banner: List<SpaceBook>)`, `Stack(name, books, detail, key: String?)`, `companion of(topBooks, favorites, shelf: List<Shelved>)`; `Shelved(book: ShelfBook, bookId: String, coverUrl: String?)`.
- `@Serializable data class ReaderPortrait(…)`, `companion of(raw: JsonElement?)`; `ready`, `headline`, `formatShares: List<FormatShare>`, `numbers: List<PortraitNumber>`, `lines: List<PortraitFact>`, `CAPTION`, `EMPTY`, `DATES_HIDDEN`.
- `@Serializable data class PublicPage(name, books, topBooks, reading: List<PublicReading>, finished: List<PublicFinished>, datesHidden)`, `companion of(raw)`, `finishedHeading`, `isEmpty`.
- `Moment.Portrait`: request `{"kind":"portrait","tz":…}` with the words of `PORTRAIT_SHARE`.

- [ ] Cases: `favorite-stacks`, `favorite-banner` (four covers: none; fifteen: fourteen; none twice), `portrait` (every branch of headline, when, pace, length, series), `public-page`; the share words. Fail, build, pass.
- [ ] Commit.

### Task 3: asking for a page

**Files:** `data/{PeopleBackend,SupabasePeople,Website}.kt`, `FakeBackend.kt`, `friends/PersonModel.kt`, new `friends/AuthorPhotos.kt`; tests `SupabasePeopleTest.kt`, `PersonModelTest.kt`, `AuthorPhotosTest.kt`.

**Produces:**
- `Someone` gains `genres: List<String>`. `suspend fun space(userId): ProfileSpace`, `suspend fun publicPage(username): PublicPage?`, `suspend fun authorPhotos(names): Map<String, String?>` in `PeopleBackend`; `TheirReading` gains `portrait: ReaderPortrait?` and `quotes: TheirQuotes(quotes: List<BookQuote>, total, locked)`, where `BookQuote(quote: SavedQuote, bookId, title, authors, coverUrl)`.
- `KnownPerson` and `PageCopy` gain `space: ProfileSpace?` and `open: PublicPage?`.
- `class AuthorPhotos(backend) { val known: StateFlow<Map<String, String?>>; suspend fun look(names) }`: asks only for names it has no answer to, keeps "no photo" for as long as the app runs, and asks again for one the website left out.

- [ ] Tests: one request each of `profile_space`, `reader_portrait` with the zone's name, `reader_quotes` with 30; `public_page` only when the library isn't shared, and the other two only when it is; the space comes with who it is, before the reading; what isn't shared goes from screen and copy before anything else is asked; a space that failed keeps the last one and says the page may be out of date; an old kept copy without a space still opens. Fail, build, pass.
- [ ] Commit.

### Task 4: the page in its owner's theme, and its header

**Files:** new `friends/PageLook.kt`, new `friends/PageHeader.kt`; `friends/PersonPage.kt`, `shell/SubPage.kt`, `design/Theme.kt`; tests `PageLookTest.kt`, `PersonPageTest.kt`.

**Produces:**
- `@Composable fun Worn(space: ProfileSpace?, already: Boolean, content)`: dresses `content` in the page's theme and its books' glow, gives the phone's bars their color while it's on the screen and gives them back after; nothing changes while `space` is null or your app wears it `already`.
- `@Composable fun PageHeader(who, space, books: FavoriteBooks, numbers, covers, under: @Composable () -> Unit, open)`; `PageTitle(words, modifier, end)` with the accent's short bar.

- [ ] Tests: a friend's rose accent and typewriter headings color their page and nothing else, also not their options; a friend in the app's own look has the app's own, not yours; before the theme is known, yours; a Paper-light custom backdrop turns the phone's bars dark and leaving turns them back; five covers make a banner and four a line; the picture hangs into it; "Status: …" is one stop, "Set yesterday", a swear word in it covered. Fail, build, pass.
- [ ] Commit.

### Task 5: the panels

**Files:** new `friends/PagePanels.kt`, new `friends/FavoritesCard.kt`, new `friends/PortraitCard.kt`, new `friends/PublicBooks.kt`; `friends/PersonPage.kt`; tests `PagePanelsTest.kt`.

**Consumes:** Tasks 1 to 4. **Produces:** `LazyGridScope.panels(…)`, one line per visible panel in the owner's order.

- [ ] Tests: the owner's order, a hidden panel stays away and adds nothing to the banner; "Ana's Top 8" with "Number 1: Dune"; "THEME BOOK" with its note; "Favorites" with "12 read", "4 in library", a name without books, "Favorite genres: …", authors lead to the author, a series to its books only when the bookcase is on the page; two prompts beside each other from 600 dp; "Contains spoilers. Show review" first, then "Read the full review" and "Report review"; "See all 14" opens that shelf in the bookcase and scrolls there; the portrait's ring says "Format: Print 60%, …"; a library that isn't shared shows "Reading now", their Top 8 and "Latest books" when they let anyone open their page, else "isn't shared with you". A held cover has your own copy's menu. Fail, build, pass.
- [ ] Pictures at every size of phone, on Night and Paper, in three themes; looked at beside the iPhone's `friend` and `profile`.
- [ ] Commit.

### Task 6: their quotes

**Files:** `book/QuotesRow.kt` (the one quote's drawing becomes its own `book/QuoteLine.kt`), new `friends/PageQuotes.kt`, `friends/PersonModel.kt`; tests `PageQuotesTest.kt`, `BookPageTest` stays green.

- [ ] Tests: "Ana's quotes" with how many; "A quote from a book you haven't started." until revealed; the locked line and "2 more on their books' pages."; a book's name leads to the book; Share, Share as picture, Copy and Report on theirs, Edit, Pin, Delete on your own, saved as on the book's page; no section for somebody who has none. Fail, build, pass.
- [ ] Commit.

### Task 7: the You tab

**Files:** `shell/{YouPage,MainScreen,Places}.kt`, `friends/PersonPage.kt`; tests `YouPageTest.kt`, `MainScreenTest.kt`, `PlacesTest.kt`.

- [ ] Tests: your page has the settings gear and no More, no friend buttons; "Your Top 8" and the other empty panels stay away until they can be filled; "Your bookcase" with "This is what people who can see your library see." and "Change who can see it", which opens Settings at Privacy; "Goals" and "All stats"; "Share as picture" on the portrait, and "Finish three books and the app writes your reader portrait here."; numbers open your own books; a changed book, quote or name shows when you come back; before your name is known your email and the gear; your theme "only on your page" colors this page and no other; a second tap on the tab goes to the top. Fail, build, pass.
- [ ] Commit.

### Task 8: the phone, and the papers

- [ ] The rules once against the real database: a throwaway `supabase/tests/zz-page.test.ts` asks as a friend, as a stranger and after a block; then it goes.
- [ ] `reader.mjs`: the asked reader has a theme, a status, a Top 8, a review with a spoiler. `FriendsPathTest`: their page shows them, the spoiler only after the tap; the stranger's page shows neither review nor Top 8. `MainPathTest`: You shows your name, your bookcase and your numbers.
- [ ] `app-features.ts`: `your-page`, `reader-portrait`. `docs/architecture.md`, `docs/google-play.md` if a row changes.
- [ ] Full Android check, website tests; one fresh review; pull request.

# Android print book, giving a book, and links Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On a phone set to the United States, Android's "Get a copy" has one "Print book" row at Bookshop.org, and a friend's want-to-read book can be given the same way; every Book Worms link the iPhone opens counts as opened on Android.

**Architecture:** The website finds the ISBN of one print edition through Open Library and sends a `print` group or gift choice only when asked with `print=1`. Android asks only on US phones, checks each address once more itself, and shows nothing else for sale. A book on somebody else's page that isn't yours gets the iPhone's short menu, and there "Give to Priya" has its place.

**Tech Stack:** Next.js route handlers and `src/domain` TypeScript (vitest), Kotlin/Compose app over the `Backend` interface, `shared/cases` replay, UiAutomator phone tests.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` ("Shops", "Books between friends", "Links")

## Global Constraints

- What the iPhone and the website receive doesn't change: without `print=1` both answers are byte for byte what they were.
- Android never gets or shows a link to an ebook, an audiobook or a search: only `https://bookshop.org/book/<isbn13>` or `https://bookshop.org/a/<digits>/<isbn13>`.
- "A book without the ISBN of a print edition gets no shop row, and "Give to" isn't offered for it."
- Only on phones whose region is `US`, with `storefront=USA`, the same referral code and the note under it. `Shops.SHOWN` stays `false`.
- The website can switch the row off: `PRINT_BOOK_LINKS=off`.
- Nobody is told that a gift was looked at; nothing is written.
- Words are US English and the iPhone's where it has them. 48 dp targets, text grows, colors from the theme.
- Counts: `Signal.storeOpened("bookshop")`, screen "Give a book". No book, title or person in a log or a count.

## Decisions

- Bookshop.org has no documented link format. `/book/<isbn13>` opens exactly that edition with its format picked (tried 2027-01-02 with four books); `/p/books/-/<isbn>` opens a wrong book, so never that.
- Bookshop.org has pages for American editions only, and its robots.txt refuses automated visits, so the website never checks a page there. The edition is picked by rule from all that Open Library lists for the work: on paper, in English, sold in the US, at most 25 years old, with the book's title. (Of sixteen well-known books, fourteen get an American edition and two get none.)
- On paper: `physical_format` says hardcover, paperback and so on, and nothing of ebook or audio. Without a format: somebody held it (`promise:bwb_…` or `ia:…` in its sources) and nothing names audio or ebook.
- Not sold in the US: places, company names ("Limited", "Canada") and the ISBN blocks of British, Canadian and Australian houses say so. Never one that Amazon prints and sells alone.
- Order: ordinary before large print, library binding, signed or boxed; then the catalog's own ISBN; then one that says how it's bound; then one known to be American; then the newest.
- No migration: Open Library's answers are kept 30 days by the website's fetch cache.
- While nobody could say (Open Library down), the card has no print row and says nothing of it, and asks again next time. In the menu the choice stays open and its sheet offers "Try again".
- "Give to Priya" is in the menu from the start, so nothing moves under the finger: faded with "Looking for a print edition" while it's asked, faded with "No print edition found" when there is none.
- The iPhone's short menu on books that aren't yours comes with it, in clubs and on friends' pages alike: without it "Give to" would show only for books you own.
- Links: Android opens every address the iPhone claims already, so `links-open-app` only needs ticking.

## Review Focus

1. The catalog's ISBN is an ebook's or an audiobook's (Apple, Kindle and Audible imports): the row must lead to a print edition or not be there. (Task 1)
2. Open Library is slow or down: the rest of "Get a copy" still comes, and the print row comes another day. (Task 1, 2)
3. A newer or wrong answer from the website with a shop, a search or an `http` address in the print group: nothing of it shows. (Task 2)
4. The friend took the book off their list, or unfriended you, after the menu opened: the sheet says so and sells nothing. (Task 4)
5. A phone outside the US, or one whose region changes: no print row, no "Give to", and no question about either. (Tasks 2, 4)

---

### Task 1: The website finds a print edition

**Files:**
- Create: `src/domain/print-edition.ts`, `src/domain/print-edition.test.ts`, `src/lib/print-edition.ts`, `src/lib/print-edition.test.ts`
- Modify: `src/domain/get-a-copy.ts`, `src/domain/give-a-book.ts`, `src/domain/referrals.ts`, `src/lib/book-sources.ts`, `src/lib/give-a-book.ts`, both routes, `.env.example`, their tests

**Interfaces — Produces:**
```ts
// src/domain/print-edition.ts
export interface PrintEdition { isbn: string; title: string; american: boolean; special: boolean; described: boolean; year: number }
export const isPrintFormat: (format: string | null) => boolean
export function printEditions(json: unknown): PrintEdition[]                 // works/<id>/editions.json
export function printIsbn(book: { title: string; isbn13: string | null }, editions: readonly PrintEdition[], thisYear: number): string | null
export function workOfIsbn(json: unknown, isbn: string): string | null       // api/books?jscmd=details
// src/lib/print-edition.ts
export async function findPrintIsbn(book: { title: string; isbn13: string | null; open_library_id: string | null }): Promise<string | null | undefined>  // undefined: couldn't be asked
// src/domain/referrals.ts
export const bookshopPage: (isbn13: string) => string                        // https://bookshop.org/book/<isbn13>
// src/domain/get-a-copy.ts
export function printGroup(isbn13: string, referrals: ReferralContext): CopyGroup // key "print", title "Print book", purchase true, footnote
CopyGroup.key adds "print"; CopyGroup gains `footnote?: string`
loadGetACopy(…, { catalogDownloads?, print?: boolean })
// src/domain/give-a-book.ts
export function printGift(isbn13: string | null, firstName: string, referrals: ReferralContext): BookGift
```

- [ ] **Step 1: failing domain tests.** `isPrintFormat`: true for "Hardcover", "paperback", "Mass Market Paperback", "Trade Paperback", "Softcover", "Library Binding", "Hardcover (Large Print)"; false for null, "", "eBook", "Kindle Edition", "Electronic resource", "Audio CD", "MP3 CD", "Audible Audiobook", "paperback + ebook". `printIsbn`: the catalog's own wins when it's one of them, else one that says how it's bound, an American one, the newest; an ebook, a British or Canadian edition, one in Spanish, another title, one from 978-3, an old one, one Amazon prints and one with a bad check digit are never picked; large print only when nothing else is; none gives null.
- [ ] **Step 2:** `npx vitest run --project unit src/domain/print-edition.test.ts` → FAIL, no such module.
- [ ] **Step 3:** write `src/domain/print-edition.ts`; run → PASS.
- [ ] **Step 4: failing tests of the card and the gift.** `printGroup("9780593135204", none)` has one link `{ id: "bookshop", name: "Bookshop.org", monogram: "B", detail: "Supports local bookshops", url: "https://bookshop.org/book/9780593135204", tagLabel: "Buy", tagTone: "plain" }` and footnote "Book Worms doesn't sell books; you buy from the store."; with a code the address is `/a/<id>/9780593135204`, `referral: true`, and the footnote ends with `REFERRAL_DISCLOSURE`. `printGift` has only the print choice with the footnote "Priya isn't told you looked. You buy from the store." (and the disclosure with a code), and no choices for null. `getACopy` without print gives what it gave.
- [ ] **Step 5:** run → FAIL; implement; run → PASS.
- [ ] **Step 6: failing tests of `findPrintIsbn`** with a made-up `openLibraryJson`: a known work → one question; no work → the work of its ISBN, then that work's editions; neither → null without a question; a failure → undefined; `PRINT_BOOK_LINKS=off` → null without a question. And of `loadGetACopy`/the routes as their existing tests go: `print=1&storefront=USA` adds the group after the library's; `print=1` alone doesn't; couldn't be asked → no group and `no-store`; `gift` with `print=1` answers 503 when it couldn't be asked.
- [ ] **Step 7:** run → FAIL; implement; run the whole unit project, `npx tsc --noEmit`, eslint → PASS.
- [ ] **Step 8:** commit "Find the print edition of a book, for Android's one shop row".

### Task 2: The print book on Android's card

**Files:**
- Modify: `src/domain/shared-cases-find.ts` (cases `print-book`), `R/GetACopy.kt`, `A/data/Backend.kt`, `A/data/SupabaseFinding.kt`, `A/book/BookModel.kt`, `A/book/GetACopyCard.kt`, `A/shell/MainScreen.kt`, `T/data/FakeBackend.kt`
- Create: `R/PrintShop.kt`
- Test: `RT/PickingTest.kt`, `T/data/SupabaseFindingTest.kt`, `T/book/GetACopyTest.kt` (or where the card's tests are), pictures

**Interfaces — Produces:**
```kotlin
object PrintShop { fun sellsIn(country: String): Boolean; fun isPage(url: String): Boolean }
fun GetACopy.shown(shops: Boolean, print: Boolean = false): GetACopy?
Backend.copies(bookId: String, print: Boolean): GetACopy?
MainScreen(…, country: String = Locale.getDefault().country)
```

- [ ] **Step 1: failing rules tests.** From the shared cases: `shown(false, print = true)` keeps the free, library and print groups and the print footnote; `shown(false)` drops print; a print group whose link is a search, `http:`, another host, `/p/books/-/…` or 12 digits goes. `foldPurchases` never folds the print row away. `PrintShop.sellsIn("US")` alone.
- [ ] **Step 2:** `:rules:test` → FAIL. **Step 3:** implement → PASS.
- [ ] **Step 4: failing app tests.** The question is `books/<id>/copies?print=1&storefront=USA` in the US and `books/<id>/copies` elsewhere; the card shows "Print book", "Bookshop.org", "Buy" and the footnote under it; tapping opens that address and counts `bookshop`; a begun book's row under More says "Libraries and the print book" or "Free copies and the print book".
- [ ] **Step 5:** run → FAIL; implement; run → PASS.
- [ ] **Step 6:** pictures: the card with the print row in every size; look at them. Commit "Get a copy has the print book".

### Task 3: A short menu for books that aren't yours

**Files:**
- Modify: `A/library/BookMenu.kt`, `A/search/HoldMenu.kt`, the twelve callers of `Held(bookId)`, `A/shell/MainScreen.kt`, `T/library/…pretendMenu`
- Test: `T/friends/TheirBooksTest.kt`, one test of a club's book

**Interfaces — Produces:**
```kotlin
class Theirs(val own: (bookId: String) -> ShelfRow?, internal val extra: ((ShelfRow) -> BookExtra?)? = null)
internal class BookExtra(val choice: Choice, val opened: () -> Unit)
internal fun Held(book: SpaceBook, …)            // was Held(bookId)
internal fun addingChoices(book: FoundBook, moves: CatalogMoves, extra: Choice? = null, sees: Boolean = true): List<Choice>
BookMenu.catalog: CatalogMoves                   // adds, opens and shares a book that isn't yours
```

- [ ] **Step 1: failing tests.** Holding a friend's book that isn't yours offers, in this order: Want to read, Reading, Read, Add to a shelf… (only with shelves of your own), Recommend to a friend, Share; picking "Want to read" adds it under its id and its menu is the full one from then on; the list's ⋯ "More options for Kim" has the same; your own book keeps the full menu; a stack of theirs still has none; a club's shelf book that isn't yours has the short one.
- [ ] **Step 2:** run → FAIL. **Step 3:** implement: `Held` asks `LocalTheirs.own` first and else `addingChoices(row.found, menu.catalog)`. **Step 4:** run → PASS, with `.friends`, `.clubs`, `.library` test classes.
- [ ] **Step 5:** commit "A book that isn't yours has its own short menu".

### Task 4: Give to a friend

**Files:**
- Create: `R/GiveABook.kt`, `A/friends/Gifts.kt`, `A/friends/GiveBookSheet.kt`, `T/friends/GiveBookTest.kt`, `T/friends/GiveBookPictures.kt`
- Modify: `src/domain/shared-cases-find.ts` (cases `can-give`), `A/data/Backend.kt`, `A/data/SupabaseFinding.kt`, `T/data/FakeBackend.kt`, `A/friends/PersonPage.kt`, `A/friends/TheirStackPage.kt`, `A/shell/MainScreen.kt`, `A/library/BookMenu.kt`, `A/book/GetACopyCard.kt` (share its row)

**Interfaces — Produces:**
```kotlin
@Serializable data class BookGift(val choices: List<Choice> = emptyList(), val footnote: String = "") { fun shown(): BookGift? }
object GiveABook { fun canGive(status: String, comicKind: String?): Boolean }
Backend.gift(bookId: String, username: String): BookGift?      // null: not on their list, or not your friend
class Gifts(backend: Backend) : ViewModel() { sealed interface Ways { Asking, None, Gone, Failed, class Ready(gift) }; val ways: StateFlow<Map<Gift, Ways>>; fun ask(gift: Gift) }
data class Gift(val bookId: String, val username: String)
```

- [ ] **Step 1: failing tests.** A friend's want-to-read book has "Give to Priya" (icon `gift`) before Share, in both menus; not a book they're reading or read, a comic, a stranger's page, your own page, or outside the US (and then `gift` is never asked). Nothing is asked before the menu opens, and once per book. While asking it's faded with "Looking for a print edition"; none: "No print edition found"; gone: "Not on their list anymore"; failed: it opens the sheet with "Couldn't load the stores. Check your connection and try again." and "Try again". The sheet: "Give to Priya", the cover, the title, "Emily Henry · Priya wants to read this", "Pick how to give it", "Print book · Bookshop.org", "Your message is printed on the packing slip", the footnote; a tap opens the address and counts it. An answer with another address than a print page is "No print edition found". The sheet survives turning the phone.
- [ ] **Step 2:** run → FAIL. **Step 3:** implement. **Step 4:** run → PASS.
- [ ] **Step 5:** pictures of the menu and the sheet in every size, beside the iPhone's. Commit "Give a friend a book they want to read".

### Task 5: Ticked, written down, and tried on a phone

**Files:**
- Modify: `src/domain/app-features.ts` (`get-a-copy`, `give-a-book`, `links-open-app`), `docs/google-play.md`, `android/README.md`, `src/domain/whats-new` test list, `e2e/outside-world.mjs`, `android/phone/reader.mjs`, `.github/workflows/android.yml`
- Create: `android/phone/src/main/kotlin/live/bookworms/phone/GiveBookPathTest.kt`

- [ ] **Step 1:** the made-up world answers `api/books` and `works/<id>/editions.json` for The Salt Road: an ebook edition and a paperback with ISBN 9780000000118 (valid check digit to be computed).
- [ ] **Step 2:** the phone test: a reader opens a friend's page, holds The Salt Road on their Want to read, picks "Give to …", sees "Print book · Bookshop.org"; adds the book to their own library from the same menu; a stranger's question is refused. And "Print book" on that book's page. The store itself isn't opened.
- [ ] **Step 3:** tick the features, `npm run -s` checks that read them; docs say which shop shows, where and why.
- [ ] **Step 4:** whole unit project, types, eslint, full Android check, phone module. Commit, final review, pull request.

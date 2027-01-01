# Android, books between friends, fourth piece: lending a paper book Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android you lend your own paper books and comics, ask for them back, and borrow a friend's or join its waitlist, as on the iPhone.

**Architecture:** Plain rules for the words, the shelves and what waits, replayed from the website's own code. One store per account knows what you lend, what you borrow and what friends would lend, and is the only thing that changes any of it. It is read by the book page, the menu behind a book, the Library, Social and two new pages. None of it is kept on the phone.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 6: `lending-shelf`, `lend-a-copy`). The iPhone's: `ios/Aurora/Domain/Lending.swift`, `ios/Aurora/Services/LendingAPI.swift`, `ios/Aurora/Friends/{LendingShelfView,LendingViews}.swift`, `ios/Aurora/Shelf/*`. The website's: `src/domain/{lending,shelf-label}.ts`.

This is 6d. The link `/friends/lending` comes with every other link in 6f; "Message" on a borrowed book and alerts about loans come with part 7.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- Nothing looks lent, asked for, given back or saved until the database said yes. Double taps do nothing. After a lost answer it's looked at before anything can go twice.
- Who has a copy, who waits and how far they are is the database's answer each time; the app never works out, keeps or guesses any of it. Whom you may not see is "A friend".
- Whoever you block is gone from every row, line, label and face at once. Nobody is told.
- Couldn't ask never reads as "Nothing to borrow yet", "This copy isn't on the lending shelf now" or "Off".
- Text that's too long is pointed out, never cut: notes 140, messages 200.
- Everything reachable by holding also has a visible button.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.

## Facts about the database

`my_lending(p_book)`: your copies that are on the shelf or out: `user_book_id, book, on, remind_days, note, kept, loan {id, person, lent_at, due_on, asked_back, percent}, waiting [{id, person, asked_at, message}]`. `my_borrowing()`: what you have or asked for: `id, status 'asked'|'lent', user_book_id, owner, book, my_book_id, asked_at, due_on, asked_back, ask_back_note, note, place, out`; pairs that blocked each other are left out. `friends_lending(p_book)`: what friends would lend, in any edition of a given book: `user_book_id, owner, book {…, comic}, state 'home'|'out'|'kept', remind_days, due_on, with_me, holder, percent, waiting [{person, me, asked_at}], my_request, not_now`. `free_to_share(p_limit)`: `id, title, authors, cover_url, ebook, audiobook, mine`. A person or percent is null when you may not see that reader.

`set_lending(p_user_book, p_on, p_remind_days default 28, p_note)`: null days and note must be SENT; off cancels every request (`loan_not_yours`, `loan_private`). `ready_to_lend(p_user_book)`. `answer_loan_request(p_loan, p_lend)` (`loan_no_request`, `loan_out`): lending puts the book in the borrower's library as a paper book they want to read. `undo_loan_not_now(p_loan)` within ten minutes. `ask_for_book_back(p_loan, p_note)` once; it's kept for you afterwards. `return_loan(p_loan)` by either (`loan_not_out`). `keep_loan_longer(p_loan)` only in the last week and not when asked back (`loan_no_more_time`). `ask_to_borrow(p_user_book, p_message)` gives the id (`loan_not_lending`, `loan_already_asked`, `loan_not_now` for 14 days, `loan_limit` at 20). `cancel_loan_request(p_loan)` says nothing when it's gone. Every `loan_…` refusal carries its words as `hint`.

Making a copy private takes it off the shelf and cancels its requests. Ending a friendship cancels requests, but a book that's out stays listed until it's back.

## Review Focus

1. The answer to "Lend it", "Ask to borrow" or "I have it back" gets lost, or the other one said it was back a moment earlier: nothing goes twice, and the page says what's so. (Task 3)
2. Somebody who has your book, waits for it, or lends you one is blocked while it's on the screen; a book of theirs stays out: no name, no face, no percent, and you can still say it's back. (Tasks 3, 4, 7)
3. You have the same book twice (your own copy and a friend's in another edition, or two friends' copies): each row, label and menu is about the right one. (Tasks 1, 5, 6, 7)
4. The Lending shelf is open when its last book leaves it, or the phone turns, or a search is on; a half-typed note when the answer comes or the sheet closes. (Tasks 4, 5)
5. Long titles and names, nobody's name known, 320 dp and double text, TalkBack: whose copy it is and who has it are always said. (Tasks 4 to 8)

---

### Task 1: The words and the shelves

**Files:** create `src/domain/shared-cases-lending.ts` (and its line in `shared-cases.ts`), `R/Lending.kt`, `RT/LendingTest.kt`; modify `R/ShelfLabel.kt`; case files by `npm run -s cases`.

**Interfaces — Produces:**
- `ShelfLabel.who: Person? = null` and `val words: String` ("With Priya, 34%").
- `data class LoanRequest(id, person: Person?, askedAt: String, message: String?)`; `data class Loan(id, person: Person?, dueOn: String?, askedBack: Boolean, percent: Double?)`; `data class MyCopy(copyId, book: SpaceBook, on, remindDays: Int?, note: String?, kept, loan: Loan?, waiting: List<LoanRequest>)`; `data class Borrowing(id, lent: Boolean, copyId, owner: Person?, book, myBookId: String?, dueOn, askedBack, askBackNote, note)`; `data class Waiter(person: Person?, me: Boolean, askedAt: String)`; `enum class CopyState { Home, Out, Kept }`; `data class FriendCopy(copyId, owner: Person, book, state, remindDays, dueOn, withMe, holder: Person?, percent: Double?, waiting: List<Waiter>, myRequest: String?, notNow)`; `data class FreeBook(book, ebook, audiobook)`.
- `object Lending`: constants `NOTE = 140`, `MESSAGE = 200`, `REMIND_FIRST = 28`, `enum class Remind(days: Int?, label)`, the fixed words; `first(person, unknown = "A friend")`, `day`, `rowValue(copy)`, `menu(copyId, bookId, status, format, lending, borrowing): LendMenu?`, `holder(person, percent)`, `due(day, today)`, `borrowed(loan, today): LoanLine`, `moreTime(loan, today)`, `offer(copy, today): BorrowOffer` with `enum class BorrowAction(label) { Open, See, Ask, Join }`, `shelves(copies): List<FriendShelf>`, `friends(copies): List<Lender>`, `label(copy: FriendCopy, today)`, `label(copy: MyCopy, today)`, `label(loan: Borrowing, today)`, `inbox(lending, borrowing, today): List<LoanWaiting>` (`Request(copy, request, more)`, `Return(loan)`), `line(waiting, today)`, `row(copies): LoanLine`, `time(days)`, `now(copy, today): WaitlistNow?`, `formats(free)`, `asked(at, today)`.
- `LoanShelf(kind: LoanKind, groups: List<LoanGroup>)`, `enum class LoanKind(key, label) { Lending, Borrowed }`, `Lending.ownShelves(lending, borrowing, copies: List<Pair<copyId, bookId>>, today)`, each group's `labels: Map<copyId, ShelfLabel>`.

- [ ] Cases from every function above, out of the website's own test cases, plus: 180 days on either side, a year's end, percents 0, 0.4, 99.9 and 100, nobody's name, two copies of one book, a request on a copy that's out and on one that's kept, every state of a friend's copy with and without you in the list. Kotlin replays them: FAIL, implement, PASS.
- [ ] Own tests: `asked` "Asked Dec 24"; `words` of a label without anybody. `:rules:test`, `npx vitest run --project unit src/domain`; commit.

### Task 2: From and to the database

**Files:** create `A/data/{LendingBackend,SupabaseLending}.kt`, `T/data/SupabaseLendingTest.kt`, `T/friends/Lent.kt` (`FakeBackend.withLending()`); modify `A/data/{Backend,SupabaseBackend}.kt`, `T/data/FakeBackend.kt`.

**Interfaces — Produces:** `interface LendingBackend { suspend fun myLending(): List<MyCopy>; suspend fun myBorrowing(): List<Borrowing>; suspend fun friendsLending(bookId: String?): List<FriendCopy>; suspend fun freeToShare(): List<FreeBook>; suspend fun setLending(copyId, on, remindDays: Int?, note: String?); suspend fun readyToLend(copyId); suspend fun answerLoan(id, lend: Boolean); suspend fun undoNotNow(id); suspend fun askForBack(id, note: String?); suspend fun returnLoan(id); suspend fun keepLonger(id); suspend fun askToBorrow(copyId, message: String?): String; suspend fun cancelLoan(id) }`. A `loan_…` refusal comes with its hint as `forReader`. The fake refuses like the database, and lending out puts nothing in your own library.

- [ ] Tests with `PretendService`: what's read, one broken row left out alone, unknown state is home, unknown status is left out, days cut to ten letters, a person without a name by their username; nulls for no date and no note sent as nulls; each refusal's words, and none of a technical one's. FAIL, implement, PASS. Commit.

### Task 3: What's known, and changing it

**Files:** create `A/friends/LendingStore.kt`, `T/friends/LendingStoreTest.kt`.

**Interfaces — Produces:** `data class KnownLoans(val lending: List<MyCopy>? = null, val borrowing: List<Borrowing>? = null, val old: Old? = null)`; `data class KnownShelf(val copies: List<FriendCopy>? = null, val old: Old? = null)`; `data class KnownFree(val books: List<FreeBook>? = null, val old: Old? = null)`; `class LendingStore(backend, friends: FriendStore, val notes: Notes, moves: Flow<Unit>, refresh: suspend () -> Unit, now) : ViewModel` with `mine`, `shelf`, `free` as `StateFlow`s, `load(force)`, `loadShelf(force)`, `loadFree()`, and `lend(copyId, on, days, note)`, `ready(copyId)`, `answer(request, yes)`, `askBack(loan, note)`, `back(loanId)`, `longer(loanId)`, `ask(copyId, message)`, `cancel(requestId)`, each an `Outcome`.

- [ ] Loads like `BuddyStore`: what came stays and is marked old, 10 s, one at a time, asked again when your books change and something is known. Blocked people: a loan stays with nobody's name, percent or words; their requests, their copies and what you asked of them go; a book of theirs you have loses its owner's name and note. FAIL, implement, PASS.
- [ ] Changes: one at a time per copy or loan, asked again after each, the friends' shelf too when it's known; a failed or lost answer looks first and is done when it's so already (on with those days and that note; loan with that id; no longer waiting; asked back; gone; a later day; a request of yours on that copy), else the database's words, or "That didn't go through. Try again.", offline says so. "Not now" shows "Not now. They can ask again in two weeks." with Undo. What puts a book in or takes it out of somebody's library refreshes yours. FAIL, implement, PASS. Bend five rules, see the right tests fail, put them back. Commit.

### Task 4: Lending your copy

**Files:** create `A/friends/{LoanPerson,LendContent,LendSheet}.kt`, `T/friends/LendTest.kt`; modify `A/book/{MoreCard,BookPage}.kt`, `A/library/BookMenu.kt`, `A/shell/MainScreen.kt`, `T/library/BookMenuTest.kt`, `T/book/*` as the parameters ask.

**Interfaces — Produces:** `LoanPerson(person: Person?, title: String, detail: String?, number: Int? = null, actions: (@Composable () -> Unit)? = null)`; `LoanWords(label, max, text, change, placeholder, hint, enabled)` (a field with its name over it and the too-long words); `LendContent(copyId, store, private: Boolean, hidden: Boolean, today, unsaved: (Boolean) -> Unit)`; `LendSheet(row: ShelfRow, store, private, hidden, covers, today, close)`.

- [ ] "Lend this copy" in the book's More after Private, with the iPhone's value, opening in place; left out on a book you borrowed; while nothing could be asked it says so with "Try again" and never "Off". Who has it with their bar, when it's due, "Ask for it back" with a word, "I have it back"; kept with "Ready to lend again"; who waits with "Lend it" and "Not now"; private and hidden words; the switch, "Remind them after", the note with "Save note"; the promise. Taking it off while somebody waits asks first. FAIL, implement, PASS.
- [ ] The menu behind a book: "Lend this copy" between recommending and sharing: off lends at once for four weeks with "Friends can now borrow your paper copy" and Undo; on opens the sheet, whose ✕ asks when words are typed. Left out for a book you want to read, an ebook or audiobook, and a friend's copy. A typed note survives an answer that comes meanwhile, and a turned phone. FAIL, PASS. 320 dp, double text. Bend four rules. Commit.

### Task 5: Lending and Borrowed in the Library

**Files:** modify `A/library/{LibraryModel,LibraryView,Shelves,ShelfMenu,LibraryHead,LibraryScreen,LabeledCovers}.kt`, `A/design/ShelfFace.kt`, `A/shell/{MainScreen,Places}.kt`; create `T/library/LoanShelvesTest.kt`.

**Interfaces — Produces:** `LibraryModel.openLending()`; an open shelf that is a `LoanKind`; `Standing.loan: ShelfLabel?`; `LabeledBook(book, label, glows, away: Boolean = false, says: String? = null, key: String)`.

- [ ] The shelf menu's group "With friends" with "Lending (2)" and "Borrowed (1)", only while they hold something; opened, its groups "With friends" and "At home", or "From friends", in that order, with who has it in place of stars or progress, on a shelf's edge with their face before it and in the list and spines too; "Search Lending"; no "Add books", dragging, stacks or keepsakes; filters and the way it's shown still work. When it empties it closes to the whole Library. A friend's book opens your own copy of it. FAIL, implement, PASS. Commit.

### Task 6: Friends' lending shelf

**Files:** create `A/friends/{LendingPage,BorrowPage}.kt`, `T/friends/{LendingPageTest,BorrowPageTest}.kt`; modify `A/friends/{PersonRow,SlimRow,FriendsPart}.kt`, `A/social/SocialPage.kt`, `A/shell/{MainScreen,Places}.kt`, `T/shell/PlacesTest.kt`, `T/social/SocialPageTest.kt`.

**Interfaces — Produces:** `LendingKey`, `BorrowKey(copyId)`; `PeopleDoors.lending`, `PeopleDoors.borrow(copyId)`, `PeopleDoors.ownLending`, `PeopleDoors.library`; `LendingPage(store, notes, look, doors, share, back)`, `BorrowPage(copyId, store, me: Person, doors, back)`.

- [ ] Social: "Friends' lending shelf" over the league's row, once it's known. The page: one friend's only when more than one lends; "Ask to borrow" and "Lent out" on your own shelf's look, each cover with its words, said whole to TalkBack; the one with you opens its book; "2 books of yours on your own lending shelf" opens the Library there; "Free to share" with "Send"; nothing to borrow says so with "Open your Library". Couldn't be asked, old, and blocked while it's open. FAIL, implement, PASS.
- [ ] One copy: whose, the book, how long; "Waitlist" with who has it and everyone in order, you as "You"; then "Open the book", or your place with "Leave the waitlist" or "Take back your request", or "Leo said not right now. …", or a message with "Ask to borrow" or "Join the waitlist". For now "Look here or on Social for the answer." stands where the iPhone promises an alert. Typed words ask before they're lost. Gone says so, failing doesn't. FAIL, PASS. 320 dp, double text. Bend four rules. Commit.

### Task 7: Where it waits for you

**Files:** create `A/friends/LoanRow.kt`, `A/book/BorrowedCard.kt`, `T/book/BorrowedTest.kt`; modify `A/friends/ForYou.kt`, `A/book/{GetACopyCard,BookPage,BookModel}.kt`, `T/friends/ForYouTest.kt`, `T/book/GetACopyTest.kt`.

- [ ] "For you" after the requests of friends and before buddy reads: a request on a copy that's home with its words, "Lend it" and "Not now"; a book that goes back within three days or is asked back with "I gave it back" and "Two more weeks"; the one line about what couldn't be asked names them too. FAIL, implement, PASS.
- [ ] On the page of a book you borrowed, right under where you are: whose it is, when it goes back, and those two. In Get a copy first the friends' copies, "Ask", "Join waitlist", "See" or "Open", and the row's value "A friend would lend it"; it shows also when nothing else is there to get, for a book of any status until you have one of those copies. FAIL, PASS. Bend four rules. Commit.

### Task 8: Proof on a phone, pictures, and the list

**Files:** create `android/phone/src/main/kotlin/live/bookworms/phone/LendingPathTest.kt`, `T/friends/LendingPictures.kt`; modify `android/phone/reader.mjs`, `android/README.md`, `.github/workflows/android.yml`, `src/domain/app-features.ts` (`lending-shelf` and `lend-a-copy` get `android: true`), `docs/google-play.md` when it lacks these words.

- [ ] On the phone: two friends and a stranger. One lends a book from the menu behind it; the other finds it on Social, asks with a message; the first lends it from "For you"; it's in the other's Library under "Borrowed"; they say they gave it back. The stranger's own questions are refused or answered with nothing by the real rules: asking to borrow, answering, returning, lending somebody else's copy, and what friends would lend.
- [ ] Pictures: the row and sheet off, on, out with two waiting, kept; the two pages; the Library's Lending shelf on glass and on wood; For you; Get a copy; in the usual sizes, looked at each, at 320 dp double text too. Every older picture that changed is explained.
- [ ] The whole Android check, `vitest --project unit`, `tsc`, eslint (and `node --check android/phone/reader.mjs`). Commit.

## After the tasks

A fresh reviewer goes over the whole branch; Critical and Important get fixed test-first in one pass. Then the pull request, which merges by itself.

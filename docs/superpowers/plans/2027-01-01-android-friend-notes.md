# Android, books between friends, second piece: recommending a book and notes that wait at a spot Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android you recommend a book to friends, leave them a note that opens once their own reading gets there, and see what friends sent you, on Social and on the book's page.

**Architecture:** Plain rules say how notes read, replayed from the website's own code. One store per account holds what the database says of notes, both the ones "for you" and those of each opened book, and is the only thing that changes them. One sheet, "Share with friends", is opened from a book's page, from every book's held menu and from nowhere else. None of it is kept on the phone.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 6: `recommend`, `spot-notes`). The iPhone's: `ios/Aurora/Domain/FriendNotes.swift`, `ios/Aurora/Services/FriendNotesAPI.swift`, `ios/Aurora/Friends/FriendNoteViews.swift`. The website's: `src/domain/friend-notes.ts`, `src/lib/friend-notes.ts`, `src/app/(app)/books/friend-note-actions.ts`.

This is 6b. Reading together (6c) adds its own segment to the same sheet, so until then nothing promises it: no segment, and the words that mention reading together leave that out.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- Nothing looks sent, taken back or put away until the database said yes. Double taps do nothing. After a lost answer what was sent is read again before anything can go twice.
- A note's words never reach the phone before the reader's own place does: the app shows only what the database gives, and never says what a waiting note says, that it's long, or anything but who and where.
- Notes are asked each time and never kept on the phone. Whoever you block is out of all of them at once.
- "Not for me" is never told to the friend, here or by any wording. What became of a note you sent is the database's answer; without one it reads "Sent" or "Waiting for …".
- Couldn't ask never reads as "nothing there".
- Everything reachable by holding also has a visible button.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.

## Facts about the database

`friend_notes(id, author_id, recipient_id, book_id, kind 'recommend'|'spot', percent, body ≤280, created_at, reached_at, outcome 'added'|'dismissed')`. Insert only as yourself and only to a friend who isn't blocked either way (42501 else), 40 a day (`P0001`, message `friend_note_rate_limit`), one recommendation per friend and book (23505, index `friend_notes_one_recommendation`). A recipient reads a recommendation at once and a spot note only once `reached_at` is set or their place is past it; an update of their progress sets `reached_at`, and a book that lands in their library sets a recommendation's `outcome` to `added` (not when that copy is private). `waiting_notes(p_book)` gives who, where and which book, never words. `sent_friend_notes(p_book)` gives yours, newest first, 100 at most, without blocked people, with null marks when that friend's reading isn't yours to see; it never says `dismissed`. `delete_friend_note(p_note)` is for either side and says false when there's none. `dismiss_recommendation(p_note)`. Reports: subject type `friend_note`. A friend you unfriend keeps your notes, and you theirs: both can still be removed.

## Review Focus

1. The answer to a sent note gets lost, or the app goes offline after the second of four friends: nobody gets it twice, nobody who didn't is called done. (Task 3, 4)
2. Your own place moves past a waiting note, in the log sheet or in another app, while its page or Social is open: the lock turns into words without leaving the page. (Tasks 3, 5)
3. A friend is blocked or unfriended, or deletes their account, while their note shows or while they're ticked in the sheet. (Tasks 3, 4)
4. You add a recommended book some other way, already have it, or have it only as a private copy: the recommendation goes when the database says so, and "Want to read" never doubles a copy or changes one's status. (Task 6)
5. Forty notes, a note of 280 letters without a space, emoji counted as the database counts them, long names, the largest text at 320 dp, and TalkBack. (Tasks 4, 5, 8)

---

### Task 1: How a note reads

**Files:** create `src/domain/shared-cases-friend-notes.ts` (and its line in `shared-cases.ts`), `R/FriendNotes.kt`, `RT/FriendNotesTest.kt`; case files by `npm run -s cases`.

**Interfaces — Produces:**
- `enum class NoteKind(val key: String) { Recommend("recommend"), Spot("spot"); companion { of(key): NoteKind? } }`.
- `object FriendNotes { const val MOST = 280; const val REACHED_DAYS = 14; fun spot(percent: Double): String; fun waiting(percent: Double): String; fun sent(kind, percent: Double?, reached: Boolean, added: Boolean, first: String): String; fun value(waiting: Int, received: Int, sent: Int): String; fun told(kind, count: Int): String; fun says(error: String): String? }` (`says` is null for what it doesn't know).

- [ ] Cases from `spotLabel`, `waitingLine`, `sentStatus`, `friendsRowValue` (with an empty list of buddy reads) and `friendNoteError`: percents −1, 0, 0.4, 1, 44.6, 45, 99.4, 99.9, 100, 101; every status; counts 0, 1, 2, 12 in each place; each message the database gives, and one unknown. Kotlin replays them: FAIL (no such class), implement, PASS. The value of a row with nothing in it is the website's "Recommend or read together" there and "Recommend or leave a note" here until 6c: the replay leaves that one case to an own test which names it.
- [ ] Own tests: `told(Recommend, 1)` "Recommended to 1 friend.", `told(Spot, 3)` "Note left for 3 friends. They'll see it when they get there."
- [ ] `:rules:test`, `npx vitest run --project unit src/domain`; commit.

### Task 2: From and to the database

**Files:** create `A/data/{FriendNotesBackend,SupabaseFriendNotes}.kt`, `T/data/SupabaseFriendNotesTest.kt`, `T/friends/Noted.kt` (`FakeBackend.withNotes()`); modify `A/data/{Backend,SupabaseBackend}.kt`, `T/data/FakeBackend.kt`.

**Interfaces — Produces:**
- `data class FriendNote(val id: String, val kind: NoteKind, val percent: Double?, val body: String?, val createdAt: String, val reachedAt: String?, val added: Boolean, val author: Person?, val recipient: Person?, val book: FriendBook?)`; `data class WaitingNote(val id: String, val createdAt: String, val percent: Double, val book: FriendBook, val author: Person)`.
- `data class NotesForYou(val recommended: List<FriendNote> = emptyList(), val reached: List<FriendNote> = emptyList(), val waiting: List<WaitingNote> = emptyList())`; `data class BookNotes(val received: List<FriendNote> = emptyList(), val sent: List<FriendNote> = emptyList(), val waiting: List<WaitingNote> = emptyList())`.
- `interface FriendNotesBackend { suspend fun notesForYou(since: Instant): NotesForYou; suspend fun bookNotes(bookId: String): BookNotes; suspend fun sentNotes(bookId: String): List<FriendNote>; suspend fun sendNote(to: String, bookId: String, kind: NoteKind, percent: Int?, body: String?); suspend fun deleteNote(id: String): Boolean; suspend fun dismissRecommendation(id: String); suspend fun reportNote(id: String, reason: ReportReason, details: String) }`.
- Fake: `noteRows: List<FriendNote>` and `waitingNotes: List<WaitingNote>` for what came, `sentNotes` for yours; questions `notesForYou`, `bookNotes <book>`, `sentNotes <book>`, `sendNote <to> <book> <kind> <percent|null> '<body>'`, `deleteNote <id>`, `dismissRecommendation <id>`, `reportFriendNote <id> …`, refusing like the database.

- [ ] Tests with `PretendService`: each question's exact filters, order and limits; `received` leaves out your own rows and dismissed ones; a row of a kind this version doesn't know, or a broken one, is left out alone; a note whose other person can't be read keeps its place with null; the insert carries `recipient_id, book_id, kind, percent, body` and no author; an empty body goes as null; a recommendation goes without a percent; `deleteNote` tells false from true; the report's subject. FAIL, implement, PASS. Commit.

### Task 3: What's known, and changing it

**Files:** create `A/friends/NotesStore.kt`, `T/friends/NotesStoreTest.kt`.

**Interfaces — Produces:**
- `data class KnownNotes(val forYou: NotesForYou? = null, val old: Old? = null)`, `data class KnownBookNotes(val notes: BookNotes? = null, val old: Old? = null)`.
- `class NotesStore(backend: FriendNotesBackend, friends: FriendStore, me: String, val notes: Notes, now) : ViewModel` with `forYou: StateFlow<KnownNotes>`, `of(bookId): StateFlow<KnownBookNotes>`, `suspend fun load(force: Boolean = false)`, `suspend fun loadBook(bookId)`, `suspend fun send(bookId, to: List<Person>, kind, percent: Int?, body: String): Sent`, `suspend fun remove(note: FriendNote): Outcome`, `suspend fun dismiss(note: FriendNote): Outcome`, `suspend fun report(id, reason, details): Outcome`, `fun moved()` (your books changed: what's known may be old).
- `data class Sent(val to: Set<String>, val problem: String? = null)`; an empty `to` with a null problem means it was busy.

- [ ] Loads: what came stays when the next ask fails, and is marked old; never "nothing" when nothing was asked; an older answer never lands over a newer; `load()` within 10 s asks once, after `moved()` or a change it asks again; a blocked friend's notes go at once from both, and a later answer that still has them doesn't bring them back; yours to them too. FAIL, implement, PASS.
- [ ] Sending: one after the other, each friend once; the sent list is read before the first, so a lost answer is settled by a new row to that friend with the same kind, place and words; it can't be read: that friend stays unsent with "That didn't go through. Try again." and the next try of the same note looks first; a refusal is said in its own words and the others still go; offline or "You've sent a lot today" stops the rest; an "already recommended" that follows a lost answer counts as sent; what was sent is on the book's page right after. FAIL, implement, PASS.
- [ ] Removing and putting away: gone only after yes; "there's none" counts as gone; a lost answer looks again; a failure says "Couldn't remove that. Try again." / "Couldn't put that away. Try again.", offline says so; gone from Social and from the book's page together. FAIL, implement, PASS. Bend five rules, see the right tests fail, put them back. Commit.

### Task 4: The sheet

**Files:** create `A/friends/ShareWithFriendsSheet.kt`, `T/friends/ShareWithFriendsSheetTest.kt`.

**Interfaces — Produces:** `@Composable internal fun ShareWithFriendsSheet(sharing: SharedBook, store: NotesStore, friends: FriendStore, find: () -> Unit, close: () -> Unit)`; `@Serializable data class SharedBook(val id: String, val title: String, val start: Double? = null)`.

- [ ] "Share with friends", the book's title, the switch "What to do" (Recommend, Note at a spot) with its hint; "To" with your friends to tick, each one thing to TalkBack; the spot's slider 0 to 100 in whole steps from `start` rounded down (0 without one) and "It starts where you are now (41%)." or the hint for who isn't reading it; the note's field and count. The button is "Recommend" or "Leave the note". Words and ticks stay when you switch, turn the phone or a friend list comes again. FAIL, implement, PASS.
- [ ] "Pick at least one friend." and "Write the note first." by the part they're about, gone once mended; over 280 (counted as the database does) can't be sent and says so, nothing is cut; sent to all: the sheet goes and the note says so; to some: those lose their tick, and both lines are said in the sheet; a ticked friend who stops being one is no longer ticked nor sent to; no friends: the hint and "Find friends"; the lists can't be asked: says so with "Try again"; ✕ with words asks first. 320 dp at double text. FAIL, implement, PASS. Commit.

### Task 5: On the book's page

**Files:** create `A/friends/NoteRows.kt`, `A/book/FriendsRow.kt`, `T/book/FriendsRowTest.kt`; modify `A/book/{MoreCard,BookPage,PeopleCard}.kt`, `T/book/Crowd.kt`.

**Interfaces — Produces:** `@Composable internal fun NoteRow(note: FriendNote, me: String, named: Boolean, covers: Boolean, now: Instant, moves: NoteMoves)`, `WaitingRow(note: WaitingNote, named: Boolean, now, person)`, `rememberNoteMoves(store, person): NoteMoves`; `BookCrowd` gains `notes: NotesStore` and `share: (SharedBook) -> Unit`.

- [ ] A row "Friends" after Quotes, for your copy and for a book that isn't yours, with `FriendNotes.value`; open it has waiting notes, then what friends sent, then what you sent, and "Share with friends" with your place as the start (100 when finished, your percent while reading or once above 0, else none). Nothing yet: "Recommend this to a friend, or leave them a note that waits at a spot in the book." "Loading" and "Couldn't load these." with "Try again" as in Quotes. FAIL, implement, PASS.
- [ ] "Take back" on yours asks "Take this back?" / "It's deleted, and Ana won't see it anymore."; on theirs ⋯ has Remove ("Remove this?" / "It's deleted for both of you.") and, when it has words, Report. Words of others are covered when you asked for that. Who left it opens their page. The lock row says who and "Opens when you reach 45%." and nothing else. Your place moves past it while the page is open: it's asked again and the words are there. FAIL, implement, PASS.
- [ ] The card of your people offers "Recommend" beside "Share it" when nobody has it. FAIL, PASS. Commit.

### Task 6: For you, on Social

**Files:** create `T/friends/ForYouTest.kt`; modify `A/friends/FriendsPart.kt`, `A/social/SocialPage.kt`, `T/social/SocialPageTest.kt`.

- [ ] "For you" holds friend requests, recommendations, notes you reached, and waiting ones, in that order, and counts them all; it's there with any one of them. A recommendation has its cover (opens the book, holds its menu), the title, "Ana thinks you'd like it", the words, "Want to read", "Not for me", and Report only with words. The notes name their book and open it. FAIL, implement, PASS.
- [ ] "Want to read" adds the book through the same way as everywhere (told, undone by the same note), and the row goes once it's in your library; a book that's already yours isn't added again; a private copy of yours: the row goes by "Not for me"'s way without a word to anybody. Notes that couldn't be asked don't hide the requests, and say so. Coming back asks again. FAIL, implement, PASS. Commit.

### Task 7: From every book

**Files:** modify `A/library/BookMenu.kt`, `A/search/HoldMenu.kt`, `A/shell/MainScreen.kt`, `T/library/BookMenuTest.kt`, `T/search/…` (the held menu's test), `T/shell/MainScreenTest.kt`.

**Interfaces — Consumes:** `SharedBook`, `ShareWithFriendsSheet`, `NotesStore`. **Produces:** `BookMenu.recommend: ((SharedBook) -> Unit)?`.

- [ ] Held menu of yours: "Recommend to a friend" between the cover and "Share"; of a book that isn't yours: first after the divider, and its id is found first as with the other ways (a failure is said, and nothing opens). Both open the sheet over where you are; it survives the phone turning and Android closing the app; signing out closes it. "Find friends" closes it and opens people's search. FAIL, implement, PASS.
- [ ] `NotesStore` lives as long as the account, hears of your shelf's changes (`moved()`), and blocked people leave it through the friends' store. FAIL, PASS. Commit.

### Task 8: Two phones' worth of proof, pictures, and the list of features

**Files:** create `android/phone/src/main/kotlin/live/bookworms/phone/NotesPathTest.kt`, `T/friends/NotePictures.kt`; modify `android/phone/reader.mjs`, `android/README.md`, `.github/workflows/android.yml`, `src/domain/app-features.ts`.

- [ ] Phone: one friend recommends a book and leaves a note at 60 % in another; the other sees both, the note without words; "Want to read" puts the book in their library and the first sees "… has it in their library"; they log past 60 % and read the words; a stranger's insert and read are refused, and so is the recipient's read of the waiting words. Compile `:phone`.
- [ ] Pictures: the sheet both ways, the open Friends row, For you with all four kinds; look at each at every size and at 320 dp with double text beside the iPhone's source.
- [ ] `recommend` and `spot-notes` get `android: true`; `words.py` finds no words of `FriendNoteViews.swift` missing but reading together's; vitest, `tsc`, lint, the whole Android check; commit.

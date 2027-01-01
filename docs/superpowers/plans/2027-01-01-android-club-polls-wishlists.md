# Android clubs, sixth piece: polls and wishlists Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android a club asks itself a question with a poll, and its members bring a list of what they want to read and see what they all want.

**Architecture:** Polls and wishlists are two interfaces of the backend, each with one model per club, made of the account as `MeetingsModel` is. A vote in a poll shows at once over what the database says and is visibly put back after a no (`Taps`). What suits you from the others' lists comes from the website (`/api/v1/clubs/<id>/wishlists`), as on the iPhone, and is drawn and acted on by the same `Suggestions` and `SuggestedRow` as Discover. The club page's panel of rows becomes its tiles, with numbers the club asks for beside the rest.

**Tech Stack:** Kotlin, Compose, supabase-kt, ktor, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 5). The iPhone's: `ios/Aurora/Clubs/{VoteAndPollsViews,ClubWishlistsView,WishedBookRow,ClubRoomCards,ClubView}.swift`, `ios/Aurora/Library/DiscoverViews.swift`, `ios/Aurora/Services/{SocialAPI,WishlistsAPI}.swift`, `ios/Aurora/Domain/ClubHub.swift`; `src/domain/{club-hub,club-wishlists}.ts`, `src/app/api/v1/clubs/[clubId]/wishlists`; `supabase/migrations/{20261209000200_rounds_polls,20270126000100_low_findings,20270131000500_speed,20261212000100_club_wishlists,20270329000100_club_wishlist_books}.sql`.

This is 5a, the first of five pieces of part 5: 5a polls and wishlists, 5b the vote on the next book, 5c the club's library, 5d its goal, quests and trophies, 5e its room, card, superlatives and what it shows. Nothing of a later piece has a button before it: nominating from the wishlists and starting a vote with them come with 5b, and so does the sixth tile's neighbour, "Vote".

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- What you may see is the database's answer each time, and who may close or delete a poll is its to say. Nothing looks saved until it said yes, but for your own vote, which is visibly put back after a no. Double taps do nothing. After a lost answer look before repeating: a club is told about a poll only once.
- A list says no more than its owner's library does. What the website words about that (`privacy`, `note`) is shown as it comes. Nobody is told that somebody's list isn't there.
- A back arrow when going back, ✕ when a sheet closes. What was typed asks before it's thrown away. What a hold does, the ⋯ does too.
- Nothing about a poll or a list in a log, a crash report or the usage stats beyond the screens' names ("Club polls", "Club wishlists").
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts`, `app-features.ts` and the What's new tests.

## Review Focus

1. A lost answer to Create on a poll: there's one poll, the club is told once, and the question stays until that's known. (Tasks 2, 3)
2. Votes tapped fast, one after the other, offline, failing, in a pick-one poll and a pick-any one: what shows at the end is what's saved, each person counts once, and nothing blinks back while a vote is on its way. (Task 3)
3. A poll closed or deleted by somebody else while you vote in it; you leave the club, or stop running it, while a page is open. (Task 3)
4. Your list: the shelf you brought was renamed or deleted, its books finished since, a private book on it, Only me as your privacy; switching lists with no connection. (Task 4)
5. Odd sizes: nobody brought a list, one did, you alone in the club, sixty books in common, a name with one letter, a question of 300 characters and ten options of 120 at the largest text. (Tasks 3, 4)

---

### Task 1: What the tiles say, from the website

**Files:** modify `src/domain/shared-cases-clubs.ts`, `R/ClubWords.kt`, `RT/ClubWordsTest.kt` (or the class that replays the club's cases); create `shared/cases/club-tiles.json` by `npm run -s cases`.

**Interfaces (produces):**
- `ClubWords.polls(open: Int): String` ("2 open", "None open"); `ClubWords.wishlists(inCommon: Int, lists: Int): String` ("3 in common", "1 list", "2 lists", "Bring yours").
- `ClubWords.wantedBy(count: Int, lists: Int): String` ("2 of 3").

- [ ] **Step 1:** Cases from `pollsStatus` (0, 1, 7) and `wishlistStatus` (0/0, 0/1, 0/4, 1/2, 12/5). Replay them. Expected: doesn't compile. **Step 2:** Write them. Expected: PASS. Commit.

### Task 2: Asking the database

**Files:** create `A/data/{PollsBackend,SupabasePolls,WishlistsBackend,SupabaseWishlists}.kt`, `T/data/{SupabasePollsTest,SupabaseWishlistsTest}.kt`, `T/clubs/Decides.kt` (`withPolls()`, `withWishes()`); modify `A/data/{Backend,SupabaseBackend}.kt`, `T/data/FakeBackend.kt`; throwaway `supabase/tests/zz-deciding.test.ts`.

**Interfaces (produces):**
```kotlin
data class PollOption(val id: String, val label: String)
data class PollVote(val optionId: String, val userId: String)
data class Poll(id, question, many: Boolean, closesAt: String?, closedAt: String?, by: Person?, byId: String?, options: List<PollOption>, votes: List<PollVote>) {
    fun isOpen(now: Instant): Boolean; fun count(optionId): Int; fun has(optionId, userId): Boolean; val voters: Int }
interface PollsBackend {
    suspend fun polls(clubId: String): List<Poll>                 // the newest 30
    suspend fun openPolls(clubId: String): Int
    suspend fun createPoll(clubId: String, question: String, options: List<String>, many: Boolean)
    suspend fun pickOne(pollId: String, optionId: String?)        // null takes your vote back
    suspend fun pickAny(optionId: String, on: Boolean)
    suspend fun closePoll(id: String); suspend fun deletePoll(id: String)
}
data class BroughtList(val userId: String, val collectionId: String?)
data class Wish(key, book: SpaceBook, wantedBy: List<String>, inClub: Boolean, nominated: Boolean)
data class OthersWishes(val rows: List<SuggestionRow>, val note: String?, val privacy: String)
interface WishlistsBackend {
    suspend fun broughtLists(clubId: String): List<BroughtList>
    suspend fun wishesInCommon(clubId: String): List<Wish>        // most wanted first, 50
    suspend fun othersWishes(clubId: String): OthersWishes
    suspend fun bringList(clubId: String, collectionId: String?)
    suspend fun stopBringing(clubId: String)
    suspend fun putOnClubWishlist(clubId: String, bookId: String)
}
```
A vote that's there already (23505) is saved. Closing and deleting answer `NOT_YOURS` when no row changed, as meetings do.

- [ ] **Step 1:** Try every change at the real database with an asker, a member, an admin, a stranger and a blocked pair: votes in an open, closed, timed-out and deleted poll; two options in a pick-one; the same twice; somebody else's shelf brought; a shelf deleted while it's brought; lists of who left. Note codes in the ledger. **Step 2:** Tests of the requests and of odd answers (a field missing, no creator, options out of order). Expected: don't compile. **Step 3:** Write them. Expected: PASS. Commit.

### Task 3: Polls

**Files:** create `A/clubs/{PollsModel,PollsPage,PollSheet}.kt`, `T/clubs/{PollsModelTest,PollsPageTest,PollPictures}.kt`; modify `A/shell/{Places,MainScreen}.kt`, `A/usage` screens, `A/clubs/ClubsPart.kt` (doors).

**Interfaces (produces):** `data class KnownPolls(val polls: List<Poll>?, val old: Old?)`; `PollsModel(backend, club, clubId, me, notes, now)`: `page: StateFlow<KnownPolls>`, `load()`, `vote(poll, optionId)`, `create(form, question, options, many): Outcome`, `close(id): Outcome`, `delete(id): Outcome`; `PollsKey(clubId)`, `ClubDoors.polls(clubId)`.

Creating follows `MeetingsModel.schedule`: after a lost answer it looks for a poll of yours with the same question and options that wasn't there before, and the same form never makes a second one. Two options at least, 2 to 10; blank ones are left out; words longer than the database takes are said, never cut without a word.

- [ ] **Step 1:** Model tests: a vote shows at once and counts you once; another in a pick-one moves it; the same again takes it back; several fast taps save the last; a no puts it back with "Couldn't save your vote. Try again."; a poll closed meanwhile shows closed and says "This poll is closed."; an answer asked for before a vote doesn't undo it; out of the club drops all; create, lost create found, lost create not there, twice from one form; close and delete, refused, gone already. Expected: FAIL. **Step 2:** Write the model. PASS.
- [ ] **Step 3:** Page tests: question, who asked, "Pick one" or "Pick any", "Closed", bars, counts, "3 people voted"; TalkBack hears each option as a radio button or checkbox with its count; ⋯ and hold only for who may; closing and deleting ask; "No polls yet"; offline with and without a copy; the sheet: Add option up to ten, Create waits for a question and two options, ✕ asks, the phone turned keeps the words. **Step 4:** Write page and sheet. PASS. Pictures `club-polls`, `new-poll`. Mutations. Commit.

### Task 4: Wishlists

**Files:** create `A/clubs/{WishlistsModel,WishlistsPage,WishedBook}.kt`, `T/clubs/{WishlistsModelTest,WishlistsPageTest,WishlistPictures}.kt`; modify `A/discover/Suggestions.kt` (what Want to read also does), `A/shell/{Places,MainScreen}.kt`.

**Interfaces (produces):** `data class KnownWishlists(val lists: List<BroughtList>?, val wishes: List<Wish>?, val old: Old?)` with only members counted; `WishlistsModel(backend, club, clubId, me, parts, clock)`: `page`, `others: Suggestions`, `note`/`privacy: StateFlow<String?>`, `load()`, `bring(collectionId): Outcome`, `stop(): Outcome`; `WishedBook(wish, club, lists, open, end)` for 5b too; `WishlistsKey(clubId)`, `ClubDoors.wishlists(clubId)`.

The page, as the iPhone's: the line under the title; "Your wishlist" first until you brought one and under the others after that; "Wanted by more than one of you"; the rows; "Who's in". Want to read on a card puts the book on the shelf you brought too (`putOnClubWishlist`), and then asks for the overlaps again.

- [ ] **Step 1:** Model tests: bringing, switching, stopping, failing, offline, lost; who left isn't counted; a wish only somebody gone wanted; Want to read counts on the brought shelf, and when only that second step fails the book stays wanted and that's said; out of the club drops all. FAIL, write, PASS.
- [ ] **Step 2:** Page tests: each empty line of the iPhone's by who brought what; the menu with every shelf and how many unfinished books are on it; "a shelf" for one that isn't known; "Club book" and "Nominated"; faces with names for TalkBack; a tap opens the book, a hold its menu; the rows' failing with Try again; the note. FAIL, write, PASS. Pictures `club-wishlists`. Mutations. Commit.

### Task 5: The tiles, a phone, and the iPhone beside it

**Files:** create `A/clubs/ClubTiles.kt`, `android/phone/…/DecidingPathTest.kt`; modify `A/clubs/{ClubModel,ClubPage}.kt`, `T/clubs/ClubPageTest.kt`, `android/phone/reader.mjs`, `android/phone-test.sh`, `.github/workflows/android.yml`, `src/domain/app-features.ts` (`club-polls`, `club-wishlists`), `docs/architecture.md`, `android/README.md`.

**Interfaces (produces):** `class ClubTile(title, icon, status: String?, count: Int = 0, says: String?, open)`; `ClubTiles(tiles)`: three across, two at large text, one height; `KnownClub.openPolls: Int?`, `inCommon: Int?`, `lists: Int?`, kept in the copy and not in the way of the page when they can't be asked.

Until chat comes (part 7) the first tile is Books. Four tiles now: Books, Meetings, Wishlists, Polls, two across so none is missing; six from 5c.

- [ ] **Step 1:** Tests of the tiles' words, of an unknown number (no words, still opens), new comments on Books, and their targets. FAIL, write, PASS. **Step 2:** Two people on a phone: one starts a poll, the other votes, changes the vote, the first sees it and closes it; both bring a list and the book they share stands on top; a stranger asks for the polls and lists and gets none. **Step 3:** Pictures of every new screen on all sizes, beside the iPhone's (`club:club-polls,club:club-wishlists` from a run on GitHub's Macs); the words compared with `/tmp/words.py`. Full Android check, website's unit tests. Commit.

Then the fresh reviewer and the PR.

# Android clubs, fourth piece: a book's discussion, what a comment is about, and the club's cover art Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android a club talks about its book without spoilers: you read what was said up to where you are, comment on a page, pages, a chapter or the place you're at, reply, react, change or delete what you said, and report what others did; admins hide comments and choose the club's cover art.

**Architecture:** What's asked and changed is its own interface, `DiscussionBackend`. One `DiscussionModel` per club book, of the account like `ClubModel`, holds the discussion in memory only: it is never kept on the phone, as on the iPhone, so nothing that's further on lies about on it. The page is arranged by rules replayed from the website's. Reactions show at once over what the database said and go when it says no; everything that is written waits for its yes.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 4). The iPhone's: `ios/Aurora/Clubs/{DiscussionView,PassageViews}.swift`, `ios/Aurora/Domain/Passages.swift`, `ios/Aurora/Services/{SocialAPI,PassageAPI,BookPageAPI}.swift`, `ios/Aurora/Shelf/{CoverPickerSheet,FinishTimesViews,BookPageSections}.swift`; `src/domain/{discussion,passages,spoilers,finish-times}.ts`; `supabase/migrations/20270325000600_passages.sql`.

This is 4d, on top of `2027-01-01-android-club-books.md` (4c). 4e: meetings.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- What you may see is the database's answer each time. The app never shows more than that, and takes off at once what it knows is past your place or by whoever you blocked. Nothing of a discussion is kept on the phone.
- Nothing looks saved until the database said yes, but for a reaction, which is visibly put back after a no. Double taps do nothing. After a lost answer look before repeating.
- No meeting line or button yet (4e), and nothing of the reader's or the player's marks (stage four). Notifications about a discussion are marked read in part 7, with the bell.
- A back arrow when going back, ✕ when a sheet closes. What was typed asks before it's thrown away. What a hold does, the ⋯ does too.
- Nothing about a comment in a log, a crash report or the usage stats beyond the screen's name ("Club discussion") and "Discussion.posted" with its kind (comment, reply, reaction).
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.

## Review Focus

1. A lost answer to Post: the comment is there once. What you wrote stays in the box until it's known to be up, also after the phone turned. (Tasks 2, 3, 5)
2. Spoilers hide again: the shield goes back on, your place goes back, the copy is removed from your library, or somebody is blocked, online and offline. Nothing past your place stays on the page, TalkBack included. (Task 3)
3. Out of the club, or the book removed from it, while you read or write: the page closes and says so; a comment that couldn't go up is not thrown away without a word. (Tasks 3, 5)
4. Places: a copy without a page count, another edition's count, page 0 or past the last, first after last, no chapters, a chapter list whose last chapter you've passed, want to read at 0 %, finished. (Tasks 1, 5)
5. Reactions: tapped fast, on two comments at once, failing, on a comment deleted meanwhile; your own count never goes below what others gave. (Task 3)

---

### Task 1: The rules, from the website

**Files:** create `src/domain/shared-cases-discussion.ts`, `R/{Discussion,Passages}.kt`, `RT/DiscussionTest.kt`, `shared/cases/{discussion-*,passage-*,finish-fastest}.json`; modify `src/domain/shared-cases.ts`, `R/FinishTimes.kt`, `RT/` test of the finish times.

**Interfaces (produces):**
- `Comment(id, parentId, passageId, authorId, body, anchor: Double, label, at, editedAt, deletedAt, hiddenAt, author: Person?, reactions: List<Given(kind, userId)>)`, `Passage(id, kind, quote, label, from, anchor, at, reactions: List<Tally(kind, count, mine)>)`.
- `object Discussion`: `threads(comments): List<Thread(comment, replies, orphan)>`, `chip(anchor, label)`, `anchorText(anchor)`, `chapterChoices(chapters, percent, floor): Choices(choices: List<ChapterChoice(title, anchor: Int, current)>, selected: Int)`, `isNew(comment, news, me)`, `unlocked(comments, news, me): String?`, `REACTIONS: List<Reaction(kind, label)>`, `tally(given, me): List<Tally>`, `postProblem(code)`, `locked(count, next): String?`, `position(status, percent, shield): Double`, `News(since: String?, unlockedFrom: Double?)`.
- `object Passages`: `EMOJI: List<Emoji(kind, emoji, label)>`, `place(passage, pages: Int?)`, `arrange(threads, passages): List<Item(passage: Passage?, threads)>`, `Spot(kind: SpotKind {Pages, Chapter, Book}, from, to, label)`, `pagesSpot(first, last, pages, chapters)`, `percentSpot(percent, chapters)`, `about(chapters, percent, pages): List<About(key, label, spot: Spot?)>`, `opens(kind, to)`; `Passage.reacting(kind, on)`.
- `FinishTimes.fastest(times, me): Fastest(title, detail)?`, `CLUB_NOTE`.

- [ ] **Step 1:** Cases: threads with replies to replies, a parent that isn't there, a deleted one with and without replies, a ring of parents, equal anchors; labels blank and not; chapter choices with and without a floor, at 0, in the middle, 100, no chapters; news by time and by place, yours, deleted; pages text for first, last, more than the book has, no count; a passage of each kind; items with an empty passage; about at 0, 0.4 of a page, 43.5, 99.9 and 100 with and without pages; spots at the ends; fastest with one, a tie of two, three, four, you among them. `npm run -s cases`.
- [ ] **Step 2:** Replay them. Run `:rules:test --tests '*DiscussionTest*'`. Expected: doesn't compile. **Step 3:** Write the rules. Expected: PASS. Commit.

### Task 2: Asking the database

**Files:** create `A/data/{DiscussionBackend,SupabaseDiscussion}.kt`, `T/data/SupabaseDiscussionTest.kt`, `T/clubs/Talk.kt` (a discussion to test with); modify `A/data/{Backend,SupabaseBackend}.kt`, `R/Reads.kt` (`npm run reads`), `T/data/FakeBackend.kt`; throwaway `supabase/tests/zz-discussion.test.ts`.

**Interfaces (produces):** `Talk(clubBookId, clubId, finished: Boolean, book: SpaceBook, pages: Int?, comments, passages, locked: Int, nextLocked: Double?, percent: Double)`, and
```kotlin
interface DiscussionBackend {
    suspend fun discussion(clubBookId: String): Talk?          // null: not there, or you aren't in the club
    suspend fun visitDiscussion(clubBookId: String): News
    suspend fun clubFinishTimes(clubBookId: String): List<FinishTime>
    suspend fun comment(clubBookId: String, said: NewComment)   // NewComment(words, anchor, label, parentId, passageId)
    suspend fun markPassage(clubBookId: String, spot: Spot, words: String)
    suspend fun yourComments(clubBookId: String): Map<String, String>  // id to words, all of them
    suspend fun editComment(id: String, words: String)
    suspend fun deleteComment(id: String)
    suspend fun showComment(id: String)                         // hideComment is ClubCareBackend's
    suspend fun react(commentId: String, kind: String, on: Boolean)
    suspend fun reactToPassage(passageId: String, kind: String, on: Boolean)
    suspend fun reportComment(id: String, reason: ReportReason, details: String?)
    suspend fun newComments(clubId: String): Map<String, Int>   // by club book
    suspend fun setClubCover(clubBookId: String, coverUrl: String?)
}
```

- [ ] **Step 1:** Tests of what's asked and read; words trimmed and at most 4,000 characters, a label at most 200, a place to two decimals never under the spot's; a row this version can't read is left out. Expected: don't compile. **Step 2:** Build. Expected: PASS.
- [ ] **Step 3:** Against the real rules with an owner, an admin, a member, a stranger and somebody blocked each way: every question and change; a reply under a hidden and a deleted comment; the same pages marked twice; the visit within ten minutes and after; which refuse with an error and which with no row. Note it in the ledger.
- [ ] **Step 4:** Commit (without the throwaway).

### Task 3: One model per discussion

**Files:** create `A/clubs/DiscussionModel.kt`, `T/clubs/DiscussionModelTest.kt`; modify `A/shell/MainScreen.kt`.

**Interfaces (produces):** `DiscussionModel(backend: Backend, club: ClubModel, clubs: ClubStore, shelf: ShelfModel, friends: FriendStore, clubId, clubBookId, me, notes, counts)` with `page: StateFlow<KnownTalk>`; `KnownTalk(talk: Talk?, news, times, chapters: List<Chapter>, gone, old: Old?)`, `suspend load()`, `again()`, `react(comment | passage, kind, on)`, `suspend post(target: Writing, words): Outcome`, `edit(id, words)`, `delete(id)`, `hide(id, on)`, `report(id, reason, details)`, `setCover(url?)`, each an `Outcome`. `Writing`: `About(spot)`, `Under(passage, parentId?)`, `To(parentId, anchor, label)`.

Behavior: one question at a time. The discussion, then the visit, the times and the chapters; only the first decides whether it's up to date. What's shown is the answer without what's past your place as your library has it and without whoever you blocked; yours stays. A change of your place, shield or blocks asks again. After a post, edit, delete, hide or cover the discussion is asked again, and the new counts go to zero on the club's pages. Posting goes through `SaidOnce` with `yourComments`. Out of the club or the book gone: `gone`, and the club's own pages close as they do. A reaction is laid over the answer like `Cheering`; of several taps on one the last is what's saved; after a no it goes back with "Couldn't save that reaction. Try again.".

- [ ] **Step 1:** Tests: Review Focus 1, 2, 3, 5; an edit of somebody deleted; hide by who isn't an admin anymore. Expected: FAIL. **Step 2:** Build. Expected: PASS. Bend four rules, put them back. Commit.

### Task 4: The page

**Files:** create `A/clubs/{DiscussionPage,DiscussionCards}.kt`, `T/clubs/{OnDiscussion,DiscussionPageTest}.kt`; modify `A/shell/{Places,MainScreen}.kt` (`DiscussionKey(clubId, clubBookId)`, screen `ClubDiscussion`), `A/clubs/ClubCard.kt` (`ClubDoors.discussion`), `A/book/FinishTimes.kt` (share `Place`).

From top to bottom as on the iPhone (`DiscussionView.content`): the club's name, the cover with title and authors, "Share how we rated it" once finished, the club's finish times, where you are with what that unlocks and the shield, the box to write in with "About", then the discussion in book order. One column of 720 dp, lit by the cover. A passage card, a thread card with its replies, the ⋯ menu that a hold opens too, word reactions and "React", emoji and their grid, "NEW" spoken as "New", "Hidden by an admin", "Comment deleted.", "Reply to a comment you can't see". Words of others through `WordFilter`. Large text: names and menus above, everything wraps.

- [ ] **Step 1:** Tests: each of these, each menu by role; the shield off and on; log progress and start reading; loading, offline, failed, gone and empty; 48 dp; double-size text on a small phone. Expected: FAIL. **Step 2:** Build. Expected: PASS. Commit.

### Task 5: Writing

**Files:** create `A/clubs/{WriteComment,AboutPicker}.kt`, `T/clubs/WriteCommentTest.kt`; modify `A/clubs/DiscussionPage.kt`.

"New comment" and "Reply" are sheets with Post or Reply; "Edit comment" has Save. A new one is about where you are, pages, a place or a chapter, with when it opens for the others; under a passage it opens when that does; a reply in a plain thread says "Safe to read after" a chapter, or "Spoilers up to" a percent. Page fields take whole numbers, kept within the book.

- [ ] **Step 1:** Tests: what goes up for each choice; Review Focus 1, 3, 4; the phone turned and the app closed while writing; ✕ and Back with words; a sheet that's open when what it answers is deleted. Expected: FAIL. **Step 2:** Build. Expected: PASS. Commit.

### Task 6: The club's cover art

**Files:** create `A/clubs/ClubCoverSheet.kt`, `T/clubs/ClubCoverTest.kt`; modify `A/book/CoverSheet.kt` (`CoverModel`, `Editions`, `Edition` for both).

- [ ] **Step 1:** Tests: what the club shows is Current; picking one and "Follow the owner's cover art"; a no, a lost answer; a member sees no button; your own cover sheet as before. Expected: FAIL. **Step 2:** Build. Expected: PASS. Commit.

### Task 7: The ways there

**Files:** modify `A/clubs/{ClubModel,ClubBookCard,ClubBooksPage,ClubPage,ClubCard,ClubRoomCard,ClubReportsPage}.kt`, `A/book/{PeopleCard,PeopleRows}.kt` and the book page's model, `A/data/{QuotesBackend,ClubCareBackend}.kt` with their Supabase parts; create `A/book/ClubsOnBook.kt`; tests beside each.

"Discussion" with "3 new" on the club page's book, the Books page (the current one and each finished one, those with something new first), Social's card and its menu; the sum of what's new on finished books on the "Books" row; the room's finished line leads to the discussion; "Open discussion" on a reported comment; "With your people" on a book's page starts with your clubs that have it: "Tidewater is reading this", the race, "Discussion · 3 new". Counts are asked with the club and are none when they can't be.

- [ ] **Step 1:** Tests: each door and its words, counts gone once you were there, no club, two clubs, a club that finished it, a private copy on the line. Expected: FAIL. **Step 2:** Build. Expected: PASS. Commit.

### Task 8: The phone, pictures, and papers

**Files:** modify `android/phone/src/main/kotlin/live/bookworms/phone/ClubsPathTest.kt`, `android/phone/reader.mjs`, `src/domain/app-features.ts` (`club-discussion`, `club-comment-place`, `club-settings`, `finish-times` if nothing of it is left), `docs/architecture.md`; create `T/clubs/DiscussionPictures.kt` and its pictures.

- [ ] **Step 1:** On the phone: two readers; one comments on a page past the other's place, who sees it's locked, logs on, reads it, reacts and replies; the app closed while writing. **Step 2:** Pictures beside `/tmp/ip7/discussion-*`; fix what differs. **Step 3:** Everything once: the full Android check, the website's unit tests, types and lint. Expected: all pass. Commit.

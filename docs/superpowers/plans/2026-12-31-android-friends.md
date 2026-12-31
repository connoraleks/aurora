# Android friends, first pull request: find and befriend. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** on Android you find somebody, become friends, see who is reading now, and can unfriend, block and report.

**Architecture:** `rules/Friends.kt` holds what a friend's line says and in which order they stand, checked against the website by shared cases. `data/PeopleBackend.kt` asks the database, `friends/FriendStore.kt` is the one place that knows where you and somebody stand and the only one that changes it, for the Friends page, the people list, Search and somebody's page. A tap shows at once and goes back if it fails.

**Tech stack:** Kotlin, Compose, supabase-kt: what's there already.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md`, part 2. It is four pull requests: this one; somebody's page with their books; the feed with cheers, Home and reviews; a book's page, finish times and links into the app.

## Global constraints

- What somebody may see is asked from the database (`profile_access`, the tables' own rules), never worked out on the phone.
- Nobody is told of an unfriending, a block or a report. Blocked: neither finds the other anywhere.
- Everything a hold does also has a visible button or menu. No button for what a later part brings (Message, Duel, guestbook, status, trophies).
- Nothing looks done until the database said so, or it is visibly put back with a note. A second tap does nothing. After a lost answer the lists are asked again before anything is said.
- Without a connection the lists and pages show their last copy with the out-of-date line. Signing out deletes them.
- The iPhone app's words. 48 dp targets, 4.5:1, text that grows, colors from the theme.
- Nothing anybody typed or anybody's name in a log, a crash report or the usage stats.

## Review focus

- Somebody blocked (by either side) shows anywhere: bar, list, requests, search, a page from a kept copy, "Reading now".
- Who is reading, or was last active, although they chose not to say: what the database leaves out must not come back from an old copy as if it were now.
- Both ask at the same moment, or the other takes a request back while you accept: one friendship, or a plain word that the request is gone, never an error that stays.
- An answer lost on the way after Add, Accept, Unfriend or Block: the page says what's so, and trying again doesn't fail.
- Two accounts on one phone: the second never sees the first one's friends, suggestions or searches.

## Tasks

### Task 1: the rules, with shared cases

**Files:** new `src/domain/shared-cases-friends.ts` (in `shared-cases.ts`); new `rules/Friends.kt`, `rules/Suggestions.kt`; `rules/TopResults.kt`; tests `FriendsTest.kt`, `SuggestionsTest.kt`, `TopResultsTest.kt`.

**Produces:**
- `@Serializable data class Person(id, username, displayName, avatarUrl)`; `data class FriendStatus(reading: Reading?, latest: Latest?, activeAt: Instant?)` with `Reading(book: FriendBook, startedAt: Instant, loggedAt: Instant?)`, `Latest(book, percent, at)`, `FriendBook(id, title, author, coverUrl)`.
- `object Friends { statuses(reading, activity, active): Map<String, FriendStatus>; order(people, statuses): List<Person>; match(people, query): List<Person>; shortAgo(at, now); chipCaption(status, now); statusLine(status, now); lastSeenAt(status); isReadingNow(updatedAt, now, fromLog) }`.
- `enum class SuggestionReason(key)`; `object Suggestions { label(reason, clubName, mutual); action(reason) }`.
- `TopResults.personScore(query, name, username): Int`.

- [ ] Cases `friend-ago`, `friend-line`, `friend-chip`, `friend-order`, `friend-match`, `friend-now`, `suggestion-label`, `suggestion-action`, `person-score`; run `npm run -s cases` and its test.
- [ ] Kotlin tests replay them and fail; then the rules; then they pass. Names in order as the website sorts them (locale compare: "Ana", "ana", "Émile" before "Zoe").
- [ ] Commit.

### Task 2: asking the database

**Files:** new `data/PeopleBackend.kt`, `data/SupabasePeople.kt`; `Backend.kt`, `SupabaseBackend.kt`; test `SupabasePeopleTest.kt`, `FakeBackend.kt`.

**Produces:**
```kotlin
interface PeopleBackend {
    suspend fun friendships(): Friendships
    suspend fun blockedPeople(): List<Person>
    suspend fun suggestions(): List<Suggestion>
    suspend fun findPeople(words: String): List<Person>
    suspend fun readingNow(): List<ReadingNow>
    suspend fun friendProgress(): List<FriendProgress>
    suspend fun lastActive(): Map<String, Instant>
    suspend fun person(username: String): PersonPage?
    suspend fun addFriend(userId: String)
    suspend fun acceptFriend(friendshipId: String)
    suspend fun endFriendship(friendshipId: String)
    suspend fun block(userId: String)
    suspend fun unblock(userId: String)
    suspend fun active()
}
@Serializable data class Friendship(val id: String, val person: Person, val since: Instant)
@Serializable data class Friendships(val friends: List<Friendship>, val incoming: …, val outgoing: …)
@Serializable data class PersonPage(val person: Person, val bio: String?, val seesShelf: Boolean, val takesRequests: Boolean, val clubs: List<String>)
```

- [ ] Tests on the pretend service: the exact addresses and bodies; a friendship whose other side is hidden is left out; search words cleaned (lowercase, `[a-z0-9_ ]`, 40 at most, under 2 letters asks nothing), never finds you or somebody not set up; an unknown reason is skipped; a presence past its time is left out; Add accepts a waiting request of theirs instead of asking; Add twice, block twice, unblock and end of something gone are all fine; Accept of a request that's gone says `GONE`.
- [ ] Commit.

### Task 3: one place that knows

**Files:** new `friends/FriendStore.kt`; test `friends/FriendStoreTest.kt`.

**Produces:** `sealed interface Standing { Friend(id), AsksYou(id), Asked(id?), None, Unknown }`; `class FriendStore(backend, copies, userId, notes, counts, now)` with `lists: StateFlow<FriendLists?>` (friends in order, incoming, outgoing, blocked, suggestions, statuses, `stale: Boolean`), `standing(personId)`, `suspend load(force)`, `suspend look()` (who reads now, every minute while shown), `add(person)`, `accept(person)`, `end(person)`, `block(person)`, `unblock(person)`, each an `Outcome`.

- [ ] Test first: a tap shows at once, goes back with a note on a refusal, and stays when the answer was lost but the lists say it's done; a second tap on the same person is `Busy`; two quick taps on two people don't undo each other; loads at most every 10 seconds unless asked; a kept copy shows first and is stale until the answer; from a copy nobody "is reading now"; block takes them from every list at once and unblock doesn't bring a friendship back; a request that's gone says "They took that request back."; Add counts `Friend.requested` once, only when the database took it.
- [ ] Commit.

### Task 4: Social, and the Friends page

**Files:** new `social/SocialPage.kt` (switch), `friends/FriendsPage.kt` (bar, For you), `friends/FaceRow.kt`; `design/PictureView.kt` (ring); `shell/MainScreen.kt`, `shell/Places.kt` (`socialPart`, kept); tests `social/SocialPageTest.kt`, `friends/FriendsPageTest.kt`, pictures.

- [ ] Social: its title and gear, the switch Friends, Clubs, Messages (opens on Friends, comes back where it was). Clubs: "Your clubs will be here." Messages: "Your messages will be here." Screen name "Friends" on Friends only.
- [ ] Friends: "Friends" with "See all N"; faces 56 dp with a green ring and the book's cover while reading, first name, caption; the last is "Add"; without friends "Friends see your library and progress, even outside a club."; tap opens their page, hold opens View profile and View book, TalkBack hears name and line in one.
- [ ] For you: one card with how many wait, each with who (opens their page), "Friend request", Accept and Decline. No card when nothing waits.
- [ ] First load: waiting; failed: "Try again"; stale: the out-of-date line. Pull down loads again, as on Home.
- [ ] Commit.

### Task 5: the list of people

**Files:** new `friends/PeoplePage.kt`, `friends/PeopleModel.kt`; `Places.kt` (`PeopleKey`, `screenOf` → People); tests, pictures.

- [ ] A page (the iPhone's sheet) from "See all" and "Add", with the cursor in the field from Add. Field "Search friends or find people". Under two letters: Suggested, Your friends with N, Sent with Cancel, Blocked with its words and Unblock. From two: Your friends, then People or More people, after 300 ms; the last answer that isn't for these words never shows.
- [ ] Nobody: "Nobody by that name yet", "Send them your link. Once they join, they can add you in one tap.", "Invite a friend" shares `https://bookworms.live/people/<you>` with "Add me on Book Worms". The button also stands at the end of the list. Without a username known yet it isn't there.
- [ ] A search that failed says so with Try again, not "nobody". Counts an empty search as people.
- [ ] Commit.

### Task 6: somebody's page

**Files:** new `friends/PersonPage.kt`, `friends/PersonModel.kt`; `Places.kt` (`PersonKey(username)` → Profile); tests, pictures.

- [ ] Picture, name, @username, bio, clubs you share (as words until part 4). "Add friend" only if they take requests, "Cancel request", "Accept request" and "Decline". ⋯: Unfriend, Report, Block, each asking first with the iPhone's words. Your own username opens the You tab instead.
- [ ] After Accept what you may see is asked again. After Block the page goes, wherever it's open, and its copy with it. Report uses `ReportSheet`.
- [ ] Not there: "Profile not found", "They may have changed their username." and no copy of it stays. No connection: the last copy with the line, or Try again.
- [ ] Commit.

### Task 7: people in Search

**Files:** `search/{SearchModel,SearchScreen,TopList,SearchRows}.kt`; tests, pictures.

- [ ] A People part and people in Top, with "Friend", "Friend request" or @username, and Accept, "Requested" or Add. Hint "Books, series, comics, people". Nobody: the iPhone's words with "Invite a friend". A person you opened is kept among recent searches as the iPhone does.
- [ ] Commit.

### Task 8: being active, the phone test, the books

**Files:** `MainScreen.kt`; `supabase/tests/` if a rule isn't covered; `android/phone/reader.mjs`, new `FriendsPathTest.kt`; `app-features.ts`; `docs/architecture.md`, `docs/google-play.md`, `android/README.md`.

- [ ] `active()` as the app comes to the front, not signed out, at most every five minutes; a failure says nothing.
- [ ] Phone: one asks from outside with their own sign-in, the other accepts on the phone, sees them in the bar, opens their page, blocks them; then the first can't find the other. A stranger's page has no more than its name.
- [ ] `find-friends`, `invite-friend`, `search-people`, `unfriend`, `block-report` get `android: true`.
- [ ] Full check, pictures beside the iPhone's, one fresh review, pull request.

# Android friends, third pull request: activity. Implementation plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** you see what your friends read, finish and think of it, cheer it, answer a review, and see on Home who reads right now and who cheered you.

**Architecture:** `rules/Activity.kt` and `rules/Cheers.kt` decide what one line of the feed is, checked against the website by shared cases. `ActivityBackend` asks for reviews, saved quotes and cheers; friends' logs come with `FriendStore`, which asks for them already. `ActivityStore` holds the feed, Home's two cards and what you just did: a cheer or a reply is laid over every answer that was asked for before it was saved, so the feed, a review's page and Home never disagree. Pages only draw it.

**Tech stack:** Kotlin, Compose, supabase-kt: what's there already.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md`, part 2 (`friend-feed`, `home-friends-now`, `review-replies`). Cheers on a book's page come with With your people in the next pull request; achievements in the feed with part 3, shared shelves with part 6, "Message … privately instead" with part 7.

## Global constraints

- What shows is the database's answer. A spoiler shield (`my_percent`) and a buddy's review that waits (`waits`) cover the words, the stars that didn't come and the replies, in the feed, in the line with the newest reply, and to TalkBack.
- A cheer shows at once. When it can't be saved it goes back and the note says "Couldn't send that cheer." A second tap while the first is on its way takes effect after it; the last tap wins.
- A reply is on the page only once the database has it. After a lost answer the thread is asked again before anything is said, so nothing is posted twice.
- Swear words are covered as you chose in Settings, in reviews and replies alike.
- Without a connection the last feed shows with the out-of-date line. Signing out deletes it. Who you block or unfriend is out of the feed and out of its copy at once.
- No row, link or button for what a later part brings: cheers on a trophy or a shelf don't show until those parts.
- The iPhone app's words. 48 dp targets, 4.5:1, text that grows, colors from the theme.
- Nothing about anybody else in a log, a crash report or the usage stats.

## Review focus

- A review you may not read yet: every way its words could show (feed, newest reply, review page opened from a cheer, TalkBack, the kept copy).
- Fast taps on a cheer, two kinds at once, leaving the page or signing out meanwhile, and an answer from before the tap that comes in after it.
- A reply whose answer was lost, posted twice, or typed and left with Back; a review that is gone when you answer.
- Somebody blocked or unfriended while their rows are on the screen; a row whose person or book didn't come.
- A part of the feed that failed to load must not empty it, and "Quiet for now" shows only when everything was asked.

## Tasks

### Task 1: the rules, with shared cases

**Files:** new `src/domain/shared-cases-activity.ts` (joined in `shared-cases.ts`); new `rules/Activity.kt`, `rules/Cheers.kt`; `rules/Reviews.kt`; tests `ActivityTest.kt`, `CheersTest.kt`, `ReviewsTest.kt`.

**Produces:**
- `object Activity`: `data class Log(percent: Double, at: String, userId: String, bookId: String)`, `data class Kept(index: Int, gain: Double?)`, `fun collapse(logs: List<Log>, limit: Int = 20): List<Kept>`, `fun gain(gain: Double?, percent: Double): String?`, `data class Save(at: String, userId: String, bookId: String)`, `data class Saves(index: Int, count: Int)`, `fun quotes(saves: List<Save>, limit: Int = 20): List<Saves>`, `fun quoteVerb(count: Int): String`, `fun withoutCards(logs: List<Log>, cards: Set<Pair<String, String>>): List<Int>`.
- `enum class Cheer(key, emoji, label)`: `Clap`, `Fire`, `Party`; `data class CheerCount(cheer, count: Int, mine: Boolean)`; `object Cheers`: `fun tally(rows: List<GivenCheer>, me: String?): List<CheerCount>`, `fun <T> group(...)` by what was cheered, `fun place(percent: Double): String?`, `fun names(names: List<String>): String`, `fun subject(about: CheeredThing): String`.
- `Reviews`: `REPLY_MAX = 1000`, `enum Part`, `fun part(words, rating)`, `fun verb(status, rating, words, finishedOn, at)`, `fun replyLabel(count)`, `fun replyError(code or message)`; `Days.noteTime(at: Instant, now: Instant, zone: ZoneId)`.

- [ ] Cases `activity-days` (every branch of `collapseFriendActivity`: a day that only went back, a finish, no earlier day, the limit), `activity-gain`, `activity-quotes`, `activity-cards`, `cheer-tally`, `cheer-groups`, `cheer-names`, `review-verb`, `review-words`, `note-time`; `npm run -s cases` and its test.
- [ ] Kotlin tests replay them and fail, then the rules, then they pass. Commit.

### Task 2: asking the database

**Files:** new `data/ActivityBackend.kt`, `data/SupabaseActivity.kt`; `data/PeopleBackend.kt` (`FriendLog` gains `id: Long`, `cheers: List<GivenCheer>`; `readingNow(userIds: List<String>?)`, null for everybody you may see); `Backend.kt`, `FakeBackend.kt`; test `SupabaseActivityTest.kt`.

**Produces:**
- `@Serializable data class ReviewCard(id, user: Person, book: FriendBook, status, rating: Int?, review: String?, spoilers: Boolean, moods, pace, finishedOn, at, waits: Boolean, myPercent: Double?, cheers: List<GivenCheer>, replies: Int, last: LastReply?)`, `data class ReviewThread(card, replies: List<Reply>)`, `data class Reply(id, author: Person, body, at)`, `QuoteSave(id, at, user: Person, book: FriendBook)`, `CheerReceived(id: Long, at, from: Person, cheer: Cheer, log: …?, copy: …?)`.
- `interface ActivityBackend`: `reviewFeed(userIds)`, `quoteSaves(userIds)`, `cheersReceived(days: Int, limit: Int)`, `cheersCleared(): String?`, `clearCheers()`, `cheer(on: Cheered, cheer: Cheer, give: Boolean)` with `sealed interface Cheered { Log(id: Long); Review(copyId) }`, `review(copyId): ReviewThread?`, `answer(copyId, words)`, `removeReply(replyId)`, `reportReply(replyId, reason, details)`.

- [ ] Tests: the requests are the iPhone's (columns, order, limits, 14 and 30 days, `visibility=eq.shelf`), nothing is asked for nobody, giving twice (23505) is fine, taking back from a review calls `uncheer_review`, a removed reply that comes back empty is an error, a row without its person or book is left out, a cheer on a trophy or a shelf is left out. Fail, build, pass. Commit.

### Task 3: one store for all of it

**Files:** new `friends/ActivityStore.kt`, `friends/Cheering.kt`; `friends/FriendStore.kt` (`FriendLists.logs` public, with when they were asked); test `ActivityStoreTest.kt`.

**Produces:** `class ActivityStore(backend, friends: FriendStore, copies, userId, notes, counts, now)`: `feed: StateFlow<Feed?>` with `Feed(entries: List<FeedEntry>, trouble: Old?)`; `sealed interface FeedEntry { id: String; at: String; Progress; Review; Quotes; Cheered }`; `home: StateFlow<HomeNews>` with `HomeNews(reading: List<ReadingNow>, cheers: List<CheerReceived>)`; `suspend fun load(force)`, `suspend fun loadHome()`, `fun cheer(on: Cheered, cheer: Cheer, give: Boolean)`, `suspend fun clearCheers(): Outcome`, `fun card(card: ReviewCard, askedAt: Instant): ReviewCard`, `suspend fun answer(card, words): Outcome`, `suspend fun remove(reply, card): Outcome`. `class Cheering`: what you gave and took back, by thing and kind, laid over an answer that was asked for before it was saved.

- [ ] Tests, each seen to fail first: the feed is newest first with a finish once; one part failing keeps its last rows; blocking or unfriending takes their rows out and out of the copy; an answer asked before a cheer was saved doesn't undo it, one asked after does decide; give, take, give fast ends given with the requests in that order; a failure puts it back and says so; offline words; a lost answer is tried once more; cheers cleared on another device stay off Home; clearing fails and they come back; a reply after a lost answer is found in the thread and not sent again. Commit.

### Task 4: Activity on Social

**Files:** new `friends/ActivityCard.kt`, `friends/CheerBar.kt`, `friends/ReviewWords.kt`; `friends/FriendsPart.kt`, `social/SocialPage.kt`, `shell/MainScreen.kt`; tests `ActivityCardTest.kt`, `FriendPictures.kt`.

**Produces:** `ActivityCard(feed, …)`, eight rows and "Show n more"; `CheerBar(counts, toggle)`, `CheerCounts(counts)`; `ReviewWords(card, me, filter, lines: Int?, shown, show, …)`; `ReviewKey(copyId: String, shown: Boolean = false)`.

- [ ] Tests: each kind of row reads as on the iPhone; the name opens the person, the rest the book, a cheered review its page; a cheer button says its kind, its count and whether it's yours; shield and "Contains spoilers" hide the words from the screen and from TalkBack; "Quiet for now" only when all was asked; under 600 dp one column, from there Activity beside the rest; pictures beside the iPhone's. Commit.

### Task 5: a review and its replies

**Files:** new `friends/ReviewPage.kt`, `friends/ReviewModel.kt`, `friends/Replies.kt`; `shell/Places.kt`, `shell/MainScreen.kt`; tests `ReviewPageTest.kt`, `ReviewModelTest.kt`, `PlacesTest.kt`.

**Produces:** `ReviewPage(model, store, doors, me, back)`; `Replies(replies, owner, badge, …)`, which part 6's shelves reuse.

- [ ] Tests: replies oldest first with "Reviewer"; yours has Delete, others' Report, and under your own review both behind "More"; Delete asks first; the box stops at 1,000 letters and counts from 800; Back with a typed reply asks first; the reply survives the phone turning; gone, offline and failed each say so; nothing of the replies while covered. Commit.

### Task 6: Home

**Files:** new `home/FriendsNow.kt`; `home/HomeScreen.kt`, `home/ArrangeHome.kt` (`Here` gains `Friends`), `shell/Places.kt` (`cheers()`: Social's Friends, scrolled to the newest cheer, lit for a moment); tests `HomeScreenTest.kt`, `ArrangeHomeTest.kt`, pictures.

- [ ] Tests: Reading now is a strip that isn't there with nobody reading, placed as `homeLead` says; three lines of cheers at most with "Clear cheers"; a line leads to the feed's newest cheer, opening "Show more" when it's below; a Home arranged before this keeps its order and its hidden cards. Commit.

### Task 7: the phone, and the papers

- [ ] `FriendsPathTest`: after accepting, the feed shows the finished book; a cheer and an answer are in the database, as the other reader sees them; the reply can be taken down.
- [ ] `app-features.ts`: `friend-feed`, `home-friends-now`, `review-replies`. `docs/architecture.md`.
- [ ] Full Android check, website tests; one fresh review; pull request.

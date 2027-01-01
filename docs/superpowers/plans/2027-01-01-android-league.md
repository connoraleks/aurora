# Android, books between friends, first piece: the weekly league, duels and club quests Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android you join the weekly league with your friends, see who reads most this week and last, challenge a friend to a duel, answer one, and see how your clubs' quests go.

**Architecture:** Plain rules say how rows read, replayed from the website's own code. One store per account holds what the database says of your league and duels, for Social's row, Home's Monday card, the Settings switch and the League page alike; nothing of it is kept on the phone. Quests are already asked for by the club page: they learn how far they are, and one small set of bars shows them there and on the League page.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 6: `league`, `duels`; part 5: `club-quests`). The iPhone's: `ios/Aurora/Competition/{Competition,LeagueViews}.swift`. The website's words: `src/domain/competition.ts`.

This is 6a. Recommending and notes (6b), buddy reads (6c), lending (6d), your own shelves' page (6e) and shops and links (6f) follow as pull requests of their own.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- Nothing looks saved until the database said yes. Double taps do nothing. After a lost answer the duels are read again before anything can be sent twice.
- Who reads how much, your duels and their scores are asked each time and never kept on the phone. Whoever you block is off the board and out of the duels at once; whoever you unfriend is off the board at once.
- What a friend may see of a week, and whether a raced book is private, is the database's answer. The app never works out a score of its own.
- Couldn't ask never reads as "nothing there": "No duels yet" only when the duels were asked.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.

## Facts about the database

`friend_league(p_tz, p_weeks_ago)`: rows by rank, none until you've joined; you and the friends who joined and let friends see their reading; the week starts on Monday in your zone; eight weeks back at most. `user_settings.league_joined_at` says whether you joined; `set_league_joined(p_joined)`. `my_duels()` settles what's due, then gives pending, active, and those finished in the last 30 days, forty at most, without anybody blocked; a score is null for a raced book the other side keeps private. `create_duel(p_opponent, p_metric, p_length_days, p_book, p_tz)`, `respond_duel(p_duel, p_accept, p_tz)`, `cancel_duel(p_duel)` refuse with 22023 and plain words ("you already have a duel going with them"). One open duel per pair, five running at a time, an invitation stays open for a week, a declined one is gone without a word, a race is a draw after 90 days. Only the challenger takes back an invitation; either calls off a race. `club_quests(p_club)`: running ones first, with `progress`, `participants`, `my_pages`.

## Review Focus

1. The other side answers, takes it back or finishes while the duel is on your screen, or the answer to your tap gets lost: nothing is sent twice, and the page shows what is so now. (Tasks 2, 4, 5)
2. Somebody on the board or in a duel is blocked or unfriended, or has no readable profile. (Task 4)
3. The app stays open from Sunday into Monday, or the phone changes its zone: the card on Home, the week's name and which week is "last". (Tasks 4, 6)
4. You join or leave in Settings, on the League page, or on another phone; the save fails; or nobody can say whether you've joined. (Tasks 4, 6)
5. A race on a private or removed book, ties, a week without points, forty duels, long names, and the largest text at 320 dp. (Tasks 1, 4, 7)

---

### Task 1: How a league, a duel and a quest read

**Files:** create `R/League.kt`, `R/Duel.kt`, `RT/{LeagueTest,DuelTest}.kt`, `src/domain/shared-cases-competition.ts` (and its line in `shared-cases.ts`); modify `R/Quests.kt`, `RT/ClubGoalTest.kt`; case files by `npm run -s cases`.

**Interfaces — Produces:**
- `data class LeagueRow(val weekStart: String, val userId: String, val pages: Int, val finishes: Int, val days: Int, val points: Int, val rank: Int, val daysRank: Int)` with `detail`; `object League { const val RULES; fun weekLabel(weekStart: String): String; fun podium(rows: List<LeagueRow>): List<LeagueRow>; fun byDays(rows): List<LeagueRow> }`.
- `data class LeagueLine(val title: String, val detail: String, val answer: Boolean) { companion { fun of(joined: Boolean, mine: LeagueRow?, players: Int, invites: Int, running: Int): LeagueLine } }`.
- `enum class DuelMetric(key, label, hint) { Pages, Days, Finish; companion { of(key) } }`, `enum class DuelStatus(key) { Pending, Active, Finished; companion { of(key) } }`.
- `data class Duel(val id: String, val challengerId: String, val opponentId: String, val metric: DuelMetric, val bookId: String?, val days: Int?, val status: DuelStatus, val endsAt: String?, val challengerScore: Double?, val opponentScore: Double?, val winnerId: String?)` with `title(book: String?)`, `side(viewer: String, other: String, now: Instant): DuelSide`, `otherId(viewer)`; `data class DuelSide(val iChallenged: Boolean, val mine: Double, val theirs: Double?, val line: String, val ended: Ended?) { enum class Ended { Won, Lost, Draw } ; fun share(metric, score): Float }`; `DuelMetric.says(score: Double?): String`; `object Duels { val LENGTHS = listOf(7, 14); fun says(error: String): String? }` (the database's words as a sentence when they fit in 120 characters).
- `Quest` gains `progress: Int = 0, readers: Int = 0, mine: Int? = null`, `progressText: String`, `share: Float`, `yours: String?` ("27 from you", only for pages above none).

- [ ] Cases from the website: weeks within a month, across months and across years; details with 0, 1 and many of each; podiums of none, one, two without points, two tied first, five with a rank 4; every shape of the row (not joined, alone, several, one point, 1/2 invites, 1/2 running, both); every duel (three metrics, three statuses, both sides, both lengths, null scores, a tie, each outcome, no book title, `ends_at` 30 minutes, 1 h, 1 h 1 ms, 23 h 59 min, 24 h, 3 days away and passed); scores null, 0, 0.5, 99.9, 100, 1,234; quests at 0, part, full and beyond, a book nobody started, 1 and 4 readers, month null. Kotlin replays them: FAIL (no such class), implement, PASS.
- [ ] Own tests: `byDays` goes by `daysRank`, then pages; `Duels.says("you already have a duel going with them")` is "You already have a duel going with them."; an empty one, one of 121 characters is null; a `Quest` kept by the last version without `progress` still reads. FAIL, PASS.
- [ ] `:rules:test`, `npx vitest run --project unit src/domain`; commit.

### Task 2: From and to the database

**Files:** create `A/data/{LeagueBackend,SupabaseLeague}.kt`, `T/data/SupabaseLeagueTest.kt`, `T/friends/Leagues.kt` (`FakeBackend.withLeague(...)`); modify `A/data/{Backend,SupabaseBackend,SupabaseClubGoals}.kt`, `T/data/{FakeBackend,SupabaseClubGoalsTest}.kt`.

**Interfaces — Produces:**
- `data class LeaguePlace(val row: LeagueRow, val person: Person)`, `data class LeagueBoard(val joined: Boolean, val places: List<LeaguePlace> = emptyList())`, `data class DuelWith(val duel: Duel, val other: Person?, val book: FriendBook?)` (the book type the other lists use).
- `interface LeagueBackend { suspend fun league(weeksAgo: Int = 0): LeagueBoard; suspend fun setLeagueJoined(joined: Boolean); suspend fun duels(): List<DuelWith>; suspend fun createDuel(opponent: String, metric: DuelMetric, days: Int?, bookId: String?); suspend fun answerDuel(id: String, accept: Boolean); suspend fun cancelDuel(id: String); companion { const val NOT_THAT = "22023" } }`.
- Fake: `leagues: Map<Int, LeagueBoard>`, `duels: List<DuelWith>`; questions `league <weeksAgo>`, `joinLeague <joined>`, `duels`, `createDuel <opponent> <metric> <days|null> <book|null>`, `answerDuel <id> <accept>`, `cancelDuel <id>`, which change what it says the way the database does (one open duel per pair).

- [ ] Tests with `PretendService`: the zone and week asked for; people and books filled in; a row whose person can't be read is left out of the board, and a duel without one stays with `other = null`; a metric or status this version doesn't know leaves out that duel alone; no profiles asked for when there are no rows; each change's exact parameters; a refusal keeps the database's words; quests with and without `my_pages`. FAIL, implement, PASS.
- [ ] Commit.

### Task 3: How a club's quests go

**Files:** create `A/clubs/{QuestBars,YourQuestsModel}.kt`, `T/clubs/{QuestBarsTest,YourQuestsModelTest}.kt`; modify `A/clubs/{ClubBookCard,ClubPage}.kt`, `T/clubs/ClubPageTest.kt`.

**Interfaces — Produces:** `@Composable QuestBars(quests: List<Quest>, heading: Boolean = true)` (nothing without a running one); `class YourQuestsModel(backend, clubs: ClubStore)` with `quests: StateFlow<List<ClubQuests>>` (`data class ClubQuests(val club: MyClub, val quests: List<Quest>)`, only clubs with a running one) and `suspend fun load()`.

- [ ] Bars: title, bar, "640 of 900 pages" and "27 from you" at the two ends, under each other at large text; each quest is one thing to TalkBack; an earned one isn't there; the heading "Club quests" can be left off. FAIL, PASS.
- [ ] On the club page they're at the end of the card of the club's book, also when it reads none. A club that couldn't be asked keeps what it last said; a club you left is gone at once. FAIL, PASS. Commit.

### Task 4: The league and your duels

**Files:** create `A/friends/{LeagueStore,LeaguePage,LeagueBoardViews,DuelRow}.kt`, `T/friends/{LeagueStoreTest,LeaguePageTest}.kt`; modify `A/shell/{Places,MainScreen}.kt`, `T/shell/PlacesTest.kt`, the usage screen list.

**Interfaces — Produces:**
- `class LeagueStore(backend, friends: FriendStore, me: String, notes: Notes, now, zone)`: `known: StateFlow<KnownLeague>` with `data class KnownLeague(val joined: Boolean? = null, val now: List<LeaguePlace>? = null, val last: List<LeaguePlace>? = null, val duels: List<DuelWith>? = null, val old: Old? = null, val duelsOld: Old? = null)` and `line: LeagueLine?` (null until the board is known; without known duels it says nothing of them), `invitations`, `running`, `results`; `suspend fun load(force: Boolean = false)`, `suspend fun loadLast()`, `suspend fun join(joined: Boolean): Outcome`, `suspend fun challenge(opponent, metric, days, bookId): Outcome`, `suspend fun answer(id, accept): Outcome`, `suspend fun cancel(id): Outcome`.
- `data class LeagueKey(val lastWeek: Boolean = false)`; `class LeagueDoors(val person: (Person) -> Unit, val book: (String) -> Unit, val club: (String) -> Unit, val challenge: () -> Unit)`.
- `LeaguePage(store, quests, friends, me, doors, startsOnLast, now, back)`, `Podium(places, me, open: ((Person) -> Unit)?)`, used by Home too.

- [ ] Store tests: a board and duels asked together, one failing leaves the other; blocked people leave board, podium and duels at once, unfriended ones the board; an answer asked before a change doesn't undo it; joining shows the board only after the yes, leaving empties both weeks at once after it, a refused one says so and changes nothing; last week asked again after midnight on Monday; `challenge`: a lost answer whose duel is there is `Saved`, one that isn't is `Failed`, the same refused as "already have a duel" after an unseen success is `Saved`, any other 22023 gives the database's sentence; `answer` and `cancel`: a lost answer is looked up, one that the other side settled meanwhile says the sentence and shows what's so now; two at once: the second is `Busy`. FAIL, PASS.
- [ ] Page tests, every state the iPhone has: not joined (note and "Join the league"), alone, several (points and days read, side by side from 600 dp of card), last week with the podium, "You came 4th with 120 points.", no podium when nobody read; rows open the person, you are "You"; "Last week"/"This week" keeps its place when the phone turns; "Leave the league"; duels in "Invitations", "Running", "Recent results" with each one's buttons; private score without a bar; "No duels yet" with and without friends, and "Couldn't load your duels" when it couldn't be asked; the quests card opens the club. FAIL, PASS. Commit.

### Task 5: Challenging a friend

**Files:** create `A/friends/ChallengeSheet.kt`, `T/friends/ChallengeSheetTest.kt`; modify `A/friends/PersonPage.kt`, `T/friends/PersonPageTest.kt`, `A/shell/MainScreen.kt`, `T/shell/MainScreenTest.kt`; add `res/drawable/sports_score.xml`.

**Interfaces — Produces:** `ChallengeSheet(store: LeagueStore, friends: FriendStore, shelf: ShelfModel, first: String?, close: () -> Unit)`; `PersonPage(…, duel: (Person) -> Unit)`.

- [ ] Sheet: the friend asked for, else the first; three ways with their hints; "One week"/"Two weeks", or for a race a book you read or want to read, and "Add the book to your library first, then pick it here." without one; "Send challenge" sends exactly that, once; then "Challenge sent" and "The clock starts when they accept."; a refusal is said in the sheet, which stays; turning keeps everything; a friend who stops being one while it's open can't be picked; without friends it says so. FAIL, PASS.
- [ ] A friend's page has "Duel" (spoken "Challenge to a duel") beside "Reading match", also when their shelf is hidden, and for nobody else. FAIL, PASS. Commit.

### Task 6: The ways in

**Files:** modify `A/friends/FriendsPart.kt`, `A/social/SocialPage.kt`, `A/home/{HomeScreen,ArrangeHome}.kt`, `A/settings/{SettingsPage}.kt`, `A/shell/{Places,MainScreen}.kt`; create `A/friends/LeagueRow.kt`, `A/home/LastWeekCard.kt`; tests in `T/social`, `T/home/{HomeScreenTest,ArrangeHomeTest}.kt`, `T/settings`, `T/shell/PlacesTest.kt`, `T/news/NewsScreensTest.kt`.

**Interfaces — Produces:** `SlimRow(icon, title, detail, answer, open)` (the lending row of 6d uses it too), `LastWeekCard(places, me, weekStart, open)`.

- [ ] Social: the row between "For you" and the activity in all three layouts, once the board is known; its line is the store's; activity stays the last item. FAIL, PASS.
- [ ] Home: on a Monday with a podium "Last week's league" stands right after the book, as one button "Full board" to last week; not on a Tuesday, not without a podium; it can be moved and hidden in Arrange Home, where its line says it shows on Mondays; a phone left open past midnight on Sunday shows it at the next return. FAIL, PASS.
- [ ] Settings: "Join the weekly friend league" with the iPhone's note, there once it's known, back again when it couldn't be saved, and the same as on the League page. What's new's door "league" opens the page. FAIL, PASS. Commit.

### Task 7: How it looks, two people on a phone, and the lists

**Files:** create `T/friends/LeaguePictures.kt`, `android/phone/src/main/kotlin/live/bookworms/phone/LeaguePathTest.kt`; modify `T/clubs/ClubPictures.kt` (quests), `T/home/HomePictures.kt`, `android/phone/reader.mjs`, `android/phone-test.sh`, `.github/workflows/android.yml`, `android/README.md`, `src/domain/app-features.ts` (`league`, `duels`, `club-quests`), `docs/google-play.md` if an answer changes.

- [ ] Pictures in every size and theme: the league with three friends and duels of every kind, last week, not joined, the challenge sheet, Social with the row, Home on a Monday, a club with quests; looked at beside the iPhone's words, and at 320 dp with double-size text. Fix what's cut.
- [ ] Phone test with two made-up friends and a stranger: both join; each sees the other's pages and the stranger sees neither; one challenges, the other accepts, the score moves after a log; a race on a private book shows "Private" to the other; the stranger can't challenge, answer or call off (asserted against the database). In a phone that has room.
- [ ] Full Android check, phone module, vitest unit, tsc, eslint. Commit.

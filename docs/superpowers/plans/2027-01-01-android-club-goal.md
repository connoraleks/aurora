# Android clubs, ninth piece: the club's goal and trophies Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android a club has a goal for the year that everyone's reading adds to, its links open the app, and what it earned together stands on its page.

**Architecture:** One more interface of the backend. The goal's page has a model per club and year; `/goal` opens a page with each of your clubs' goals, or the one club's. The club's page asks for its quests and the goal's line with everything else it asks. Words and sums come from `src/domain/{club-goals,competition,club-room}.ts` through case files.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 5, `club-goal`, `club-quests`: "The year's goal and a club's goal open from their links."). The iPhone's: `ios/Aurora/Clubs/{ClubGoal,ClubRoomCards,ClubRoomViews}.swift`, `ios/Aurora/Competition/Competition.swift`, `ios/Aurora/App/DeepLinks.swift`.

This is 5d of five pieces of part 5. Quests with their bars are on the league's page, which is part 6, so `club-quests` is ticked there. Alerts about a goal are part 7.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- Nothing looks saved until the database said yes. Double taps do nothing. After a lost answer look before repeating.
- Who added how much is asked from the database each time, never kept on the phone, and who you blocked isn't in it.
- Nothing in a link is trusted: an id must be a UUID, a year four digits from 2000 to 2100.
- ✕ when a sheet closes, a question before typed changes are lost and before the club's goal is taken away.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.

## Facts about the database

`club_goal(p_club, p_year)`: one row for a member, none for anybody else. Without a year it's this year, or next year in December when this one has no goal (UTC). `kind`/`target` null: none set. `my_amount` null: you aren't counted, because you keep your reading to friends or yourself. `leaders`: five most, only who you may see and who is still in the club. `set_club_goal(p_club, p_year, p_kind, p_target)`: null target takes it away; 42501 for who doesn't run the club; 22023 for another year than this or next, or a number out of range. A new goal tells the club, a changed one doesn't. Counts are at most five minutes old, and fresh after a change. `club_quests(p_club)`: open ones first, then earned ones, newest first, 30 most; a club of two or more always has the month's pages quest.

## Review Focus

1. Two admins change the goal at once; a lost answer about a change or about taking it away; a goal taken away while its sheet is open. (Task 3)
2. Who you blocked or who left among the leaders; you aren't counted; you leave the club with the page or sheet open. (Tasks 3, 4)
3. The turn of the year and of time zones: December with and without a goal, January 1 in UTC while it's still December 31 here, a link to a year that's over or has no goal. (Tasks 1, 3)
4. Odd sizes: 5,000,000 pages, a club of one, thirty earned seals, a long book title in a seal's name, largest text at 320 dp, a tablet. (Tasks 4, 6)
5. Links: `/goal` in no club, one or several, while offline, before sign-in; `/clubs/<id>/goal` of a club you aren't in. (Task 5)

---

### Task 1: What it says

**Files:** create `src/domain/shared-cases-club-goals.ts` (and its line in `shared-cases.ts`), `R/ClubGoal.kt`, `R/Quests.kt`, `RT/ClubGoalTest.kt`, `shared/cases/club-goal-*.json`, `club-trophies.json`, `club-seals.json` by `npm run -s cases`; modify `R/WebLink.kt`, `RT/WebLinkTest.kt`.

**Produces:**
```kotlin
object ClubGoal {
    enum class Kind(val key: String, val range: IntRange, val step: Int) { Books("books", 1..5_000, 1), Pages("pages", 100..5_000_000, 500); companion { fun of(key: String?): Kind? } }
    enum class Status { Upcoming, Done, Ahead, OnTrack, Behind, Over }
    data class Pace(val status: Status, val line: String)
    data class Goal(val kind: Kind, val target: Int, val progress: Int, val year: Int) { val title; val progressText; val percent: Double; fun pace(today: String): Pace }
    const val RULES
    fun amount(kind, count): String            // "4 books"
    fun mine(kind, amount): String             // "4 books from you"
    fun suggested(kind, members): Int
    fun hint(kind, members): String            // the iPhone's line under the number
    fun ahead(year, goal: Goal?): String
    fun prompt(year, canEdit): String
    fun year(now: Instant): Int                // UTC
    fun nextYear(now: Instant): Int?           // only in December, UTC
    fun yearOf(text: String?): Int?            // a link's ?year=
}
@Serializable data class Quest(val id: String, val pages: Boolean, val month: String?, val bookTitle: String?, val target: Int, val earned: Boolean) { val title; val seal; val says /* seal, or "Not yet: …" */ }
@Serializable data class Trophies(...)  // object with fun of(quests: List<Quest>): Shown(earned: List<Quest>, open: List<Quest>, count: Int, next: String?)
WebLink.Goals; WebLink.ClubGoal(clubId: String, year: Int?)
```

- [ ] Case files: titles, progress, pace for both kinds on January 1, mid-year, December 31, a leap year, done with and without some over, over, upcoming, margins at the edge of ahead and behind, one left, five million; suggestions for 0, 1, 2, 7 members; ahead; prompts; `clubGoalYearParam` and `nextClubGoalYear` with their edges; quest titles, seals with and without month and title; which seals show for 0, 1, 6, 7 earned with 0, 1, 2 open. Links: `/goal`, `/goal/`, `/clubs/<id>/goal`, `?year=2027`, a year that isn't one (no year), `/clubs/<id>`, `/clubs/<id>/goal/more`, `/goals` (none). Replay (doesn't compile), write, PASS, commit.

### Task 2: Asking the database

**Files:** create `A/data/{ClubGoalsBackend,SupabaseClubGoals}.kt`, `T/data/SupabaseClubGoalsTest.kt`, `T/clubs/Goals.kt` (`withGoal(…)`, `withQuests()`); modify `A/data/{Backend,SupabaseBackend}.kt`, `T/data/FakeBackend.kt`.

**Produces:**
```kotlin
data class GoalRow(val year: Int, val goal: ClubGoal.Goal?, val members: Int, val contributors: Int, val mine: Int?, val canEdit: Boolean, val leaders: List<Added>) { data class Added(val userId: String, val amount: Int) }
interface ClubGoalsBackend {
    suspend fun clubGoal(clubId: String, year: Int? = null): GoalRow?      // null: you aren't in it
    suspend fun setClubGoal(clubId: String, year: Int, kind: ClubGoal.Kind, target: Int?)
    suspend fun clubQuests(clubId: String): List<Quest>                    // of a kind this app knows
    companion { const val NOT_THAT = "22023" }
}
```

- [ ] Tests of each request and answer, no row, a goal of a kind this version doesn't know (reads as an unknown answer, never as no goal), a quest of an unknown kind left out. Write, PASS, commit.

### Task 3: What the goal's page knows

**Files:** create `A/clubs/ClubGoalModel.kt`, `T/clubs/ClubGoalModelTest.kt`.

**Produces:** `data class KnownGoal(val row: GoalRow? = null, val next: GoalRow? = null, val leaders: List<Pair<ClubMember, Int>> = emptyList(), val old: Old? = null)`; `class ClubGoalModel(backend, club: ClubModel, friends: FriendStore, clubId, year: Int?, me, notes, now: () -> Instant) : ViewModel { page: StateFlow<KnownGoal>; suspend load(); suspend set(year, kind, target): Outcome; suspend remove(year): Outcome }`.

Rules: the year asked for when it has a goal, else the one the club is about now; `next` only when it's the year after `row`'s and has a goal or you can set it; a failure keeps what was there; an older answer never takes a newer one's place. `leaders` leaves out who you blocked and who isn't a member. `set`/`remove` once at a time; after no or a lost answer look at that year: the goal as asked is Saved, else "Couldn't save the goal. Try again."; 42501: "Only the club's owner or an admin can set its goal."; 22023: "That goal can't be saved." and the page is asked again. Out of the club: nothing stays.

- [ ] Tests of each rule, each watched to fail; PASS, commit.

### Task 4: The goal's page and its sheet

**Files:** create `A/clubs/{ClubGoalPage,ClubGoalSheet}.kt`, `T/clubs/{OnGoal,ClubGoalPageTest}.kt`.

**Produces:** `ClubGoalPage(model: ClubGoalModel, club: ClubModel, me: String, doors: ClubDoors, now, back)`, `internal GoalRingLines(goal, mine, today)`.

- Title "2027 club goal" under the club's name as a link, the prompt without a goal. Card: ring of 84 dp with the percent, title, progress, pace (in `success` when done or ahead), "4 books from you" when more than none; "Set the goal" or "Change the goal" for who runs the club, not for a year that's over; for a member without one "No goal yet" / "Ask your club's owner or an admin to set one. Your reading will count from January 1."; next year's line with "Set a 2028 goal" or "Change" (named "Change the 2028 goal").
- "Who's adding to it", "2 of 4 members": face, name ("You"), amount, a bar against the most; opens the person. "Members you can see haven't added to it yet." or "Nobody has added to it yet. Log some reading and you'll be first."
- The rules under it. Out of the club: "Goal not found" / "You may have left this club.", offline and failed cards.
- Sheet "2027 club goal", ✕ "Cancel", Save: Books finished / Pages read, each keeping its own number; the number with − and +; the hint; "Remove the goal", which asks "Remove the 2027 goal?" / "What everyone has read so far still counts if you set one again."

- [ ] Tests of each line and way, turning the phone with a typed number, a save that fails, the largest text (`everyTargetIsBigEnough`), a screen reader's words of a leader's row; PASS, commit.

### Task 5: The ways in: links and your clubs' goals

**Files:** create `A/clubs/{ClubGoalsPage,ClubGoalsModel}.kt`, `T/clubs/ClubGoalsPageTest.kt`; modify `A/shell/{Places,MainScreen}.kt`, `AndroidManifest.xml`, `A/clubs/ClubCard.kt` (`ClubDoors.goal(clubId)`), the four test files that name every door, `T/shell/{PlacesTest,MainScreenTest}.kt`, `T/usage/CountingTest.kt`.

**Produces:** `ClubGoalKey(clubId, year: Int? = null)` and `ClubGoalsKey` → `Screen.ClubGoal`; `class ClubGoalsModel(backend, clubs: ClubStore) { page: StateFlow<YourGoals>; load() }`, `data class YourGoals(val goals: List<Pair<ClubCard row, GoalRow?>>?, val old)`; `ClubGoalsPage(...)`.

- `/goal`: on the Social tab's clubs. One club: its goal. Several: "Read 2027 together" / "Pick a club to see its goal.", a card each with its name and its goal with a bar, "No goal yet. Set one." for who runs it, "No goal yet". None: "How much will you read in 2027?" with "Your goal" → your goals, "A club goal" → your clubs. Clubs that couldn't be asked say nothing of a goal.
- `/clubs/<id>/goal?year=`: that club's page of that year. Leaving the club closes it.
- The manifest claims `/goal` and `/clubs/.*/goal`.

- [ ] Tests: each count of clubs, offline with and without your clubs known, both links from a closed app and before sign-in; PASS, commit.

### Task 6: Trophies, and the seals in the room

**Files:** create `A/clubs/TrophiesCard.kt`, `res/drawable/seal_pages.xml`, `seal_halfway.xml`, `T/clubs/{TrophiesCardTest,GoalPictures}.kt`, pictures; modify `A/design/StampFace.kt` (a stamp of any drawing), `A/clubs/{ClubModel,ClubPage,ClubRoomCard}.kt`, `T/clubs/{ClubPageTest,ClubModelTest}.kt`.

**Produces:** `KnownClub.quests: List<Quest>?`, `KnownClub.goal: GoalLine?` (`@Serializable data class GoalLine(year, goal: Goal?)`, nobody's name or amount in it, kept with the club's copy); `TrophiesCard(club, quests, goal, open)` after the members; two seals before the portraits (`Portraits.of(members, seals)`).

- "Trophies", "3 earned", up to six seals of 54 dp, gold or a dashed outline, "Next: read 900 pages together in December", and a row "2027 club goal" with "18 of 60 books" or, for who runs the club, "Set one". Nothing without a quest and a goal to show.

- [ ] Tests, pictures of the goal's page (set, in December, none), its sheet, your clubs' goals, the club's page; beside the iPhone's; PASS, commit.

### Task 7: With two people on a phone

**Files:** create `android/phone/src/main/kotlin/live/bookworms/phone/ClubGoalPathTest.kt`; modify `android/phone/reader.mjs`, `.github/workflows/android.yml`, `src/domain/app-features.ts` (`club-goal` → `android: true`), `android/README.md`, `docs/architecture.md`.

- [ ] A member finished a book this year; the owner sets a goal of 12 books from the club's page and sees "1 of 12 books" with the member's name; the member comes by the link, sees it and has no button, and the database refuses them; the owner changes it and takes it away; a stranger is handed nothing. Phone module compiles, website tests, full Android check; PASS, commit.

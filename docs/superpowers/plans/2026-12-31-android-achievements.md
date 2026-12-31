# Android achievements Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android you earn the same achievements as on the iPhone and see the same card when you do, find them on your page, see how close the next one is, and see and cheer your friends'.

**Architecture:** The database awards them (`sync_achievements`) and says how far you are (`achievement_board`); the app only says how each one reads. A `Trophies` model on the account asks for new ones moments after anything was saved, which it hears from one place (`Notes`, through which every save already runs), holds the cards still to show, and changes your pins. A page's trophies are part of what `PersonModel` knows of it. One stamp drawing serves the page, the Trophies page, the feed, the card and Home.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the shared cases.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 3: features `achievements` and `friend-trophies`; "Achievements are awarded by the database. Android shows the same card when one is earned."). The iPhone's: `ios/Aurora/Achievements/*.swift`; the website's: `src/domain/achievements.ts`.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme (the metals come into `Tokens` from `src/design/tokens.ts`); targets of 48 dp; 4.5:1 text; text grows with the phone; words are the iPhone app's in US English.
- What you may see is the database's answer each time. What isn't shared anymore goes from the screen and the kept copy. Whoever you blocked is off the page at once.
- Nothing looks saved until the database said yes, or is visibly put back. Double taps do nothing. After a lost answer reload or repeat only what's the same done twice.
- What's still to earn shows only on your own; of others only what they earned.
- Nothing about anybody else in a log, a crash report or the usage stats.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`; `src/design/android-tokens.test.ts` may write more of the tokens.
- No button for a later part: notifications (7) and league, duels and quests (6) only have their achievements' names here.

## Review Focus

1. A book finished with the stamp and confetti on: the card waits until that has played and the sheet it was saved from is gone, and never lands on somebody typing. (Task 5)
2. The same achievement comes back from the database until it's marked seen: it shows once, also after a second save, after turning the phone, and when marking it failed. (Task 5)
3. Signing out with cards waiting: nothing of them shows on the next account. (Task 5)
4. Somebody closes their library, or you block them, while their trophies are on your screen or in the copy: they go. (Task 3, Task 4)
5. Pinning with no connection, or pinning a fourth: said, and nothing looks pinned. (Task 3)

---

### Task 1: The rules, from the website

**Files:**
- Create: `src/domain/shared-cases-achievements.ts` (cases `achievements`, `achievement-front`, `achievement-nearest`, `achievement-unlock`), `R/Achievements.kt`, `RT/AchievementsTest.kt`
- Modify: `src/domain/shared-cases.ts`, `src/domain/shared-cases-profile.ts` (the header's trophies), `src/domain/shared-cases-activity.ts` (a cheered achievement), `src/design/android-tokens.test.ts` (metals), `R/ProfileBookcase.kt` (`BigNumber`), `R/Cheers.kt`; made by the commands: `shared/cases/*.json`, `R/Tokens.kt`
- Test: `RT/ProfileBookcaseTest.kt`, `RT/CheersTest.kt`

**Interfaces:**
- `enum class StampTone { Locked, Bronze, Silver, Gold, Aurora }`
- `@Serializable enum class TrophyKind(val key: String, val title: String)`: `Milestones`, `Range` "Range", `Social` "Friends and clubs", `Competition`, `Hidden` "Surprises"; an unknown one reads as `Milestones`.
- `@Serializable data class Trophy(key, category, thresholds: List<Int>, yearly: Boolean, value: Double, levels: List<Int>, @SerialName("earned_at") earnedAt: String?, pinned: Boolean)` with `name`, `level`, `levelCount`, `earned`, `tone`, `next: Next?` (`goal`, `value`, `target`, `fraction`), `earnedText: String?`, `nextName` ("Bookworm, Level 3")
- `object Achievements { fun name(key: String): String; fun goal(key: String, threshold: Int): String; fun tone(level: Int, of: Int): StampTone; fun title(key: String, level: Int, levelCount: Int, yearly: Boolean): String; fun front(all: List<Trophy>, count: Int = 3): List<Trophy>; fun nearest(all: List<Trophy>, least: Double = 0.5): Trophy?; fun shown(all: List<Trophy>, yours: Boolean): List<Trophy>; const val PINS = 3 }`
- `data class Unlock(val key: String, val level: Int, val levelCount: Int, val yearly: Boolean, val backfilled: Boolean, val threshold: Int)` with `id`, `title`, `text`, `tone`
- `BigNumber.header(read, thisYear, reading, trophies, datesShown)`, `BigNumber.Opens.Trophies`
- `@Serializable data class CheeredTrophy(val id: Long, val key: String)`, `ReceivedCheer.trophy`; its key is `a:<id>` and its subject "your Doorstopper stamp"
- `Tokens.stamp: List<Long>` bronze, silver, gold; `Tokens.stampLight`, `Tokens.stampDark` the same.

- [ ] **Step 1:** Cases. `achievements`: every key of `ACHIEVEMENTS` once as earned at its first level and once not (thresholds `[1, 5, 25, 100]` for those with levels), a yearly one with two years and with none, one with all levels, one the app doesn't know, `value` past its target; the answer is `describe` without the glyph. `achievement-front` (`showcase` keys; two pinned, equal times, fewer than three), `achievement-nearest` (`nearest(…, 0.5)` key; a hidden one, one at 0.49, one at exactly its target, a tie), `achievement-unlock` (`toUnlocks` with `unlockTitle`; unknown to the catalog too). The profile and activity cases get trophies. `npm run -s cases`; expected: four new files, two changed.
- [ ] **Step 2:** `AchievementsTest` replays the four; the other two tests ask for trophies. Expected: doesn't compile.
- [ ] **Step 3:** Write the rules. `:rules:test --tests '*AchievementsTest*' --tests '*ProfileBookcaseTest*' --tests '*CheersTest*'` and `npx vitest run --project unit src/domain src/design`. Expected: PASS.
- [ ] **Step 4:** Commit.

### Task 2: Achievements at the database

**Files:**
- Create: `A/data/TrophyBackend.kt`, `A/data/SupabaseTrophies.kt`, `T/data/SupabaseTrophiesTest.kt`
- Modify: `A/data/{Backend,SupabaseBackend,ActivityBackend,SupabaseActivity}.kt`, `T/data/FakeBackend.kt`
- Test: `T/data/SupabaseActivityTest.kt`

**Interfaces:**
- `interface TrophyBackend`:
  - `suspend fun trophies(userId: String): List<Trophy>`: empty when they aren't for you to see
  - `suspend fun newTrophies(): List<Unlock>`: awards what you reached, and gives back all you haven't seen
  - `suspend fun trophiesSeen()`
  - `suspend fun pinTrophies(keys: List<String>)`
- In `ActivityBackend`: `suspend fun trophyFeed(userIds: List<String>): List<EarnedTrophy>`; `@Serializable data class EarnedTrophy(val id: Long, val user: Person, val key: String, val level: Int, val levelCount: Int, val yearly: Boolean, val at: String, val cheers: List<GivenCheer> = emptyList())` with `title`, `tone`; `Cheered.Trophy(id: Long)`.
- `FakeBackend`: `trophies: Map<String, List<Trophy>>`, `unlocks: List<Unlock>`, `earned: List<EarnedTrophy>`, questions `trophies <id>`, `newTrophies`, `trophiesSeen`, `pinTrophies a, b`, `trophyFeed`.

- [ ] **Step 1:** Tests: `your board, and somebody's` (`/rpc/achievement_board` with `p_user` and `p_tz`; a value written as text; a row this version can't read is left out); `new ones with what each took` (`/rpc/sync_achievements` with `p_tz`, then `/achievements?select=key,thresholds,yearly`; nothing new asks nothing else; without the second answer it fails as a whole, so none is told wrong); `seen`; `pins`; in `SupabaseActivityTest`: `what friends earned` (`/rpc/achievement_feed` `p_users`, `p_days` 14, `p_limit` 20, then their profiles by id; one without a profile is left out; no friends ask nothing), `a cheer on a trophy, and taking it back` (`user_achievement_id`), `a cheer you got for one`. Expected: doesn't compile.
- [ ] **Step 2:** Implement. Run both. Expected: PASS.
- [ ] **Step 3:** Commit.

### Task 3: The stamp, and the panel on a page

**Files:**
- Create: `A/design/StampFace.kt`, `A/friends/{TrophyCase,TrophyDetails,Trophies}.kt`, 30-odd icons in `res/drawable/trophy_*.xml`
- Modify: `A/friends/{PersonModel,PersonPanels,PersonPage,TheirNumbers}.kt`, `A/library/ShelfLooks.kt`, `A/shell/MainScreen.kt`
- Test: `T/design/StampFaceTest.kt`, `T/friends/TrophyCaseTest.kt`, `T/friends/TrophiesTest.kt`, `T/friends/PersonModelTest.kt`, `T/library/ShelfLooksTest.kt`

**Interfaces:**
- `@Composable fun StampFace(key: String, tone: StampTone, size: Dp, modifier: Modifier = Modifier)`, `fun stampIcon(key: String): Int`. Says nothing to TalkBack.
- `KnownPerson.trophies: List<Trophy>?`, `PageCopy.trophies`: asked beside the reading when the shelf is for you to see, quietly kept when it can't be asked, as `numbers` are.
- `class Trophies(backend, notes): ViewModel` with `val changed: Flow<Unit>` and `suspend fun pin(key: String, on: Boolean, pinned: List<String>): Outcome` ("You can pin three. Unpin one first." without asking; "Couldn't pin that. Try again."). Task 5 adds the cards.
- `ShelfLooks.setOut(keepsake): Outcome` ("You can set out 7 keepsakes. Put one away first."; "Couldn't change your keepsakes. Try again.")
- `internal class TrophyMoves(val trophies: Trophies, val looks: ShelfLooks)`: only there on your own
- `internal fun TrophyCase(all: List<Trophy>, firstName: String?, mine: TrophyMoves?)`, `internal fun TrophyList(all, yours, open)`, `internal fun TrophySheet(trophy, pinned, mine, close)`, `internal fun TrophyDetails(trophy, pinned, mine, size, saved)`

- [ ] **Step 1:** Icons: one for each key of `Achievements`, from Material Symbols; a test that every key has its own drawing and an unknown one the seal's. `StampFaceTest`: metal in the middle of a bump, nothing between two bumps, a locked one has no metal.
- [ ] **Step 2:** Tests in `PersonModelTest`: `their trophies come with the page, and are kept with it`; `trophies that can't be asked leave the page whole`; `once they share nothing their trophies go, from the copy too`. In `TrophiesTest`: pins, a fourth, no connection, a lost answer sent once more, two taps one save. In `ShelfLooksTest`: `sets one out and leaves the others`, `the eighth`, `one that didn't save`. In `TrophyCaseTest`: three in front with "Level 2 of 5"; "N earned"; "See all achievements" / "See all" / "Hide"; on theirs nothing that isn't earned; empty words "Log some reading to earn your first stamp." and "Ana hasn't earned any yet."; the sheet says what it took, "Earned December 20, 2026", "Next: Finish 25 books" and "12 of 25"; pin and unpin, and the front follows; the keepsake row's four states; targets.
- [ ] **Step 3:** Implement; the panel stands where `Panel.Achievements` is in the order; the header gets its fourth number (its door comes in Task 4). Run. Expected: PASS. Bend five rules; each turns a test red. Commit.

### Task 4: The Trophies page, and trophies in Activity

**Files:**
- Create: `A/friends/TrophiesPage.kt`, `T/friends/TrophiesPageTest.kt`
- Modify: `A/shell/{Places,MainScreen}.kt`, `A/friends/{PersonPage,ActivityStore,ActivityCard,PersonRow}.kt`
- Test: `T/shell/PlacesTest.kt`, `T/friends/ActivityStoreTest.kt`, `T/friends/FriendsPartTest.kt` or where the feed's lines are tested

**Interfaces:**
- `data class TrophiesKey(val reader: NumbersReader? = null, val opensOn: String? = null) : OpenedPage`, `Screen.Trophies`; `Places.leave(person)` closes theirs.
- `class TrophiesModel(backend, userId, reader)`; `fun TrophiesPage(model, opensOn, mine: TrophyMoves?, back)`
- `PersonDoors.trophies: (NumbersReader?) -> Unit`, `PeopleDoors.trophy: (Person, key: String) -> Unit`
- `FeedEntry.Trophy(val earned: EarnedTrophy)`

- [ ] **Step 1:** Tests: titles "Your trophies" / "Ana's trophies"; the one tapped stands big on top; "These trophies aren't shared with you." when the answer is empty, "Ana hasn't earned any yet."; "Couldn't load these trophies." with "Try again"; a reload that finds nothing shared takes away what was there; the header's number and the trophy in the feed lead there; the feed line "earned Doorstopper" with its cheers, at once and put back; a cheer you got on one says "cheered your Doorstopper stamp" and leads to your trophies; what the feed keeps on the phone opens in a copy from before; whoever isn't your friend anymore goes with theirs. Expected: red.
- [ ] **Step 2:** Implement. Run those and `PersonPageTest SocialPageTest FriendsNowTest`. Expected: PASS. Bend; commit.

### Task 5: The card when you earn one

**Files:**
- Create: `A/friends/TrophyCard.kt`, `T/friends/TrophyCardTest.kt`
- Modify: `A/friends/Trophies.kt`, `A/library/{Notes,BookActions}.kt`, `A/friends/ActivityStore.kt`, `A/shell/MainScreen.kt`
- Test: `T/friends/TrophiesTest.kt`

**Interfaces:**
- `Notes.saves: SharedFlow<Unit>`, `Notes.saved()`; `outlasting` calls it when its work ended in `Outcome.Saved`, a cheer when it's saved.
- `Trophies(backend, notes, clock)`: `val card: StateFlow<Card?>` with `sealed interface Card { data class One(val unlock: Unlock, val more: Boolean); data class Summary(val unlocks: List<Unlock>) }`; `fun check()`, `fun cameBack()` (at most every 20 seconds), `fun dismiss()`; checks 250 ms after a save, a burst once, and once more for a save during a check; `val earned: StateFlow<Int>` goes up when something new came.
- `@Composable internal fun TrophyTeller(trophies: Trophies, notes: Notes)`: shows the card once nothing lies over the page, nobody types and no finish moment plays.

- [ ] **Step 1:** Model tests: asked on sign-in; a burst is one question; a save during one asks once more; one shows once though the database keeps giving it; the summary before the others; marked seen once the last was closed, and only then; quiet failures; `cameBack` twice in 20 seconds asks once; a changed shelf counts as a save. Page tests: the words of both cards ("ACHIEVEMENT UNLOCKED", "Next"/"Nice", "You've earned 3 achievements" and what's under it); a tap beside it and Back close it; it waits for a sheet, the keyboard and the finish moment; it's read out as one card; with animations off the stamp stands at once.
- [ ] **Step 2:** Implement. Your page and Home ask again when `earned` goes up. Run with `BookActionsTest NotesTest ActivityStoreTest` and the tests of `MainScreen`. Expected: PASS. Bend; commit.

### Task 6: Almost there, on Home

**Files:**
- Modify: `A/home/{HomeScreen,WeekCard}.kt`, `A/friends/Trophies.kt`, `A/shell/{Places,MainScreen}.kt`
- Test: `T/home/HomeScreenTest.kt` (or where the week card is tested), `T/shell/PlacesTest.kt`, `T/friends/TrophiesTest.kt`

**Interfaces:**
- `Trophies.almost: StateFlow<Trophy?>`, `suspend fun look()`: asks your board; the last one is kept on the phone, so Home doesn't jump.
- `Landing(username: String?, panel)`: nobody's name is your own page on the You tab; `Places.landMine(panel)`.
- `class AlmostThere(val trophy: Trophy, val open: () -> Unit)`, a third row of `WeekCard`.

- [ ] **Step 1:** Tests: "Almost there: Bookworm, Level 3", "Finish 25 books · 20 of 25", its bar; none under half and none of the surprises; a tap opens the You tab at the achievements; without your numbers it stands on a card of its own; an earned one is gone from it. Expected: red.
- [ ] **Step 2:** Implement. Run. Expected: PASS. Bend; commit.

### Task 7: Pictures, the phone, and the list

**Files:**
- Modify: `T/friends/{FriendPictures,YourPagePictures}.kt`, `T/social` and `T/home` pictures, `android/phone/reader.mjs`, `android/phone/src/main/kotlin/live/bookworms/phone/{StacksPathTest,YourPagePathTest}.kt`, `src/domain/app-features.ts`

- [ ] **Step 1:** Pictures: `you-trophies` (the panel, all open), `trophies-page` with one on top, `trophy-sheet` with a keepsake, `trophy-card`, `trophy-card-all`, the feed with one, Home with "Almost there"; beside the iPhone's; every one looked at.
- [ ] **Step 2:** `reader.mjs`: every reader has all achievements already, seen, so no card lies over the other tests; except the stacking reader and the one this test is about. `aReaderEarnsAStampAndAFriendCheersIt`: a finished book brings the card, "Nice" closes it, it's on their page, and it doesn't come back after closing the app; the friend sees it in Activity and cheers it; a stranger is given neither board nor feed.
- [ ] **Step 3:** `achievements` and `friend-trophies` get `android: true`. `npx vitest run --project unit src/domain`, `npx tsc --noEmit`, eslint, the full Android check. Expected: PASS. Commit.

## Afterwards

One fresh review, merge main in, one pull request that merges by itself. Then 3d: library card, public page, Make it yours, and the pictures of all of part 3 beside the iPhone's for Connor.

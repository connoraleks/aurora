# A Club's Page in Tabs on Android Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A club's page on Android is the iPhone's: its books across the top with its name and emblem, and three tabs under them that stay in sight (Reading, Shelf, Members).

**Architecture:** What the tabs say and hold is decided in the rules module (`ClubTabs`), replayed from cases the website makes. The page stays one scrolling column (`SubPage`); one shared modifier keeps the tab bar under the round buttons while the rest moves. Each tab is its own file; the old tiles, portraits and seals go.

**Tech Stack:** Kotlin, Compose (Material3 1.5.0), the `rules` module, Roborazzi pictures, UiAutomator on GitHub.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (feature `club-tabs`), and the iPhone's page itself: `ios/Aurora/Clubs/{ClubView,ClubRoomViews,ClubRoomCards}.swift`, `ios/Aurora/Domain/ClubTabs.swift`.

## Global Constraints

- Words are the iPhone's, in US English. Nothing for a later part shows: no Chat row and no "turn on notifications" card (part 7).
- Targets are 48 dp, text has 4.5:1, text grows with the phone; `Theme.largeText` gives each thing the width of the screen.
- What couldn't be asked is never said to be none. A row whose status nobody knows has no status and opens all the same.
- The league board of a club is asked each time and never kept on the phone.
- The club's own color dresses the page; without one the book it reads lights it.
- `src/domain` changes: the cases, `app-features.ts`, and taking out what was only there "until Android has the tabs".
- Nothing under `ios/`, `.github/scripts` or `ios.yml` changes.

## Review Focus

1. Somebody scrolls down a long Members tab and opens Reading: it starts at its top, with the tabs still in sight, also when Reading is shorter than the screen.
2. Large text or a 320 dp phone: all three tab words can be read whole, and the count doesn't push one out.
3. Another page is opened from Shelf or Members, or the phone turns, and somebody comes back: the same tab is open.
4. The club's places, board, library or wishlists couldn't be asked: no row or line says "None", "Nobody" or 0 for it, and new comments on finished books still show somewhere on Reading.
5. Two books in the club's shelf have the same title in other editions, or its favorite is older than the last six: each once, the favorite there with its star, and the month under the right book.

---

### Task 1: What the tabs say and hold

**Files:**
- Create: `src/domain/shared-cases-club-tabs.ts`, `android/rules/src/main/kotlin/live/bookworms/rules/ClubTabs.kt`, `android/rules/src/test/kotlin/live/bookworms/rules/ClubTabsTest.kt`
- Modify: `src/domain/shared-cases.ts`, `src/domain/shared-cases-clubs.ts`, `src/domain/club-room.ts` (+ test), `shared/cases/*.json` (made by `npm run -s cases`), `R/ClubRoom.kt`, `R/RoomLook.kt`, `R/FavoriteBooks.kt`, `RT/ClubsTest.kt`

**Interfaces (produces):**
- `enum class ClubTab(val label: String) { Reading, Shelf, Members }`
- `object ClubTabs { const val NAME = "Club page"; READ_TOGETHER; LEADERBOARD; LIBRARY; fun readingWaits(yourVote: Boolean, comments: Int, reports: Int, chat: Int = 0): Int; fun banner(finished: List<SpaceBook>, current: SpaceBook?, upNext: List<SpaceBook>, shared: List<SpaceBook>): List<SpaceBook>; fun since(finished: List<ReadWhen>, madeOn: String): ReadWhen?; fun sinceStat(since: ReadWhen): RoomStat?; fun booksRow(upNext: String?, finished: Int): Pair<String, String>; fun leader(board: List<Race.Week>, name: (String) -> String): String }`
- `ClubRoom.stats(clubBooks: Int, today: String, zone: ZoneId, since: RoomStat? = null)`; `ClubRoom.MEMBER_ROWS = 12`
- `RoomLook.books(current: SpaceBook?, finished: List<SpaceBook>, favorite: String? = null): List<SpaceBook>` in its companion, six at most; `RoomBooks` and `Portraits` are gone.

- [ ] **Step 1:** Cases: `club-tab-words` (labels and words), `club-tab-waits`, `club-banner`, `club-since` (with its stat), `club-books-row`, `club-leader`; `club-room` also asks with a `since`; `room-shelf` answers one list of ids, with two cases of eight books (favorite eighth; an edition twice); `room-portraits` goes. In `club-room.ts` `ROOM_BOOKS`, `ROOM_PLACES`, `ROOM_SEALS` and `roomPortraits` go and `roomShelf` holds `SHELF_BOOKS` unless told otherwise. Run `npm run -s cases`, `npx vitest run --project unit src/domain`. Expected: PASS.
- [ ] **Step 2:** Replays in `ClubTabsTest.kt` and `ClubsTest.kt`. Run `:rules:test`. Expected: doesn't compile (`ClubTabs` unknown).
- [ ] **Step 3:** Write `ClubTabs.kt`, change the other three. Run `:rules:test`. Expected: PASS.
- [ ] **Step 4:** Commit.

### Task 2: The header with its covers, and tabs that stay

**Files:**
- Create: `A/friends/CoverBanner.kt` (moved out of `PageHeader.kt`), `A/clubs/ClubHeader.kt`, `A/clubs/ClubTabBar.kt`, `T/clubs/ClubTabsTest.kt`
- Modify: `A/friends/PageHeader.kt`, `A/shell/SubPage.kt`, `A/clubs/ClubPage.kt`, `A/clubs/ClubModel.kt` (nothing new asked but the board), tests of the club's page

**Interfaces (produces):**
- `@Composable internal fun CoverBanner(books: List<SpaceBook>, high: Dp)`
- `internal class InSight { fun start(scroll) }` and `@Composable internal fun Modifier.staysInSight(held: InSight): Modifier` in `shell`: the part it's on stops 8 dp under the round buttons; `held.past` is how many pixels the page has moved on since.
- `@Composable internal fun ClubHeader(club: Club, banner: List<SpaceBook>, wide: Boolean, modifier: Modifier = Modifier)`
- `@Composable internal fun ClubTabBar(open: ClubTab, waits: Int, modifier: Modifier = Modifier, pick: (ClubTab) -> Unit)`

Tests (`ClubTabsTest`), each first seen to fail:
- [ ] `the page opens on what the club reads, and each tab has its own` — Reading shows "Log progress" and no "Leaderboard"; `tab("Shelf")` shows "Read together", not "Log progress"; `tab("Members")` shows "4 members".
- [ ] `the tabs stay in sight, and one opened from further down starts at its top` — scroll to the end of Members; the bar's top is at room top + 60 dp; press Reading; the bar is still there and "This week's book" card's top is under it.
- [ ] `the one that's open is said to be` — `SemanticsProperties.Selected` and `Role.Tab`.
- [ ] `what waits on Reading is a count on it while another tab is open` — 3 new comments, 2 on a finished book, a vote that's yours and 4 reports: no count on Reading while it's open; on Shelf described "Reading, 10 new".
- [ ] `it stays on its tab when the phone turns` (`turn.emulateSavedInstanceStateRestore()`).
- [ ] `its books run across its top, once there are five with a cover` — banner node present with five covers, absent with four (test tag-free: the emblem's top is inside the card's first 104 dp only with covers; compare header heights).
- [ ] `with room the tabs stand beside its name` (`w800dp`): bar 320 dp wide inside the header, right of the name.
- [ ] `three words that can all be read` at 320 dp and double text (NATIVE graphics, `GetTextLayoutResult`, no ellipsis, one line), with a count of 12.
- [ ] Implement; move the page's present cards under the tabs as they are (Reading: book card, meeting, tiles, reports; Shelf: numbers, room, common; Members: members, trophies). Run `.clubs.*`. Expected: PASS once tests press the tab they mean. Commit.

### Task 3: Reading

**Files:** Create `A/clubs/ClubRows.kt` (instead of `ClubTiles.kt`, deleted), `A/clubs/ReadingTab.kt`; modify `A/clubs/ClubBookCard.kt`, `A/design/Rows.kt` (`OpenRow` gets `end: @Composable () -> Unit = {}` before its chevron); tests in `T/clubs/ClubPageTest.kt`.

**Interfaces:** `internal class ClubRow(title, icon, status: String?, badge: RowBadge? = null, open)`; `sealed RowBadge { Count(n, says: String?) ; Words(words) }`; `@Composable internal fun ClubRows(rows: List<ClubRow>)`; `@Composable internal fun WayTo(line: String, does: String, fresh: Int = 0, open: () -> Unit)`.

- [ ] Tests: the next meeting is inside the book's card, with its time first, name, place and count under it, asks "Going / Maybe / Can't" until you said, and then shows your answer as a tag and no pills; the rows in order Reports, Vote, Up next or Books, Meetings, Polls with their statuses ("4 reports to look at", "Voting is open" with "Your turn", "Circe", "3 finished", "Jan 7", "2 open"); no Reports row for a member or with none; what couldn't be asked has no status; comments on finished books show as "6 new" on the line to where everyone is, and on the Books row when places couldn't be asked; without a book the card has the line "3 finished" to Books; no "Library" or "Wishlists" on this tab.
- [ ] Implement, run `.clubs.*`, commit.

### Task 4: Shelf

**Files:** Create `A/clubs/ClubShelfCard.kt` (instead of `ClubRoomCard.kt`), `A/clubs/ShelfTab.kt`; modify `A/clubs/DecorateSheet.kt`; tests `T/clubs/ClubRoomTest.kt`, `DecorateSheetTest.kt`.

**Interfaces:** `@Composable internal fun ClubShelfCard(club: Club, doors: ClubDoors)`, `@Composable internal fun RoomSample(club: Club, look: RoomLook)`; `BookLine` moves to `SharedBooksCard.kt`.

- [ ] Tests: six books in two boards of three, latest first, the favorite older than those in the last place and said "Silas Marner, March 2019, Club favorite"; the left keepsake on the first board and the right one on the last; one board of six at 800 dp; the month under each, left out with large text; "3 books" leads to Books and isn't there without any; "The first book the club finishes goes here."; Add past books, Decorate and Club card for who runs it, Club card alone for a member; numbers end "2019, since March" for a club older than its page and "17 days together" otherwise; rows "Club library" ("3 free books") and "Wishlists" ("3 in common"); then Books in common. `DecorateSheet` says "The club's shelf, with the books it read together and a keepsake at each end." and shows the same shelf.
- [ ] Implement, run `.clubs.*`, commit.

### Task 5: Members, and two columns

**Files:** Create `A/clubs/MembersTab.kt`; modify `ClubMembers.kt`, `TrophiesCard.kt`, `ClubPage.kt`; tests `ClubPageTest.kt`, `SuperlativesTest.kt`, `TrophiesCardTest.kt`.

- [ ] Tests: the card is titled "4 members" and leads to People, has the club's own words under it, twelve rows and "All 15 members"; Leaderboard row says "Ana Reyes read on 5 days this week", "You read on 1 day this week", "Nobody has read yet this week", nothing when it couldn't be asked, and counts only who is in the club; Trophies after it. With 800 dp: on Reading the rows stand beside the book card, on Shelf the shelf goes across with numbers beside Books in common, on Members the members stand beside the leaderboard; with large text one column.
- [ ] Implement (`twoColumns`), run `.clubs.*`, commit.

### Task 6: Pictures, the phone test, and the list of features

- [ ] Record the club pictures; look at each beside the iPhone's code, also at 320 dp with double text.
- [ ] Phone tests: every path that taps something now on another tab opens it first; `ClubRoomPathTest` also goes through the three tabs and back from a page to the same tab.
- [ ] `app-features.ts`: `club-tabs` gets `android: true`; `android/README.md` says what the phone test does.
- [ ] `python3 /tmp/words.py` finds no word of the iPhone's page missing but Chat and notifications.
- [ ] Full Android check, unit project, types, eslint. Fresh review, fixes, pull request.

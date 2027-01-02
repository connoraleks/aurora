# Notifications on Android Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Android shows what's new for you as the iPhone does: a bell with its count on every tab, the list behind it, "New for you" on Home, counts on Social, and which news comes by email.

**Architecture:** What a notification says and where it leads is decided in the rules module, replayed from cases the website makes. One store asks the list and the counts, keeps the last list on the phone, lays what was just marked read over both, and leaves out whoever is blocked. Every place that shows news reads that store; one function opens a notification's place.

**Tech Stack:** Kotlin, Compose (Material3 1.5.0), the `rules` module, supabase-kt, Roborazzi pictures, UiAutomator on GitHub.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (features `notifications-list`, `notification-email`), and the iPhone's own: `ios/Aurora/Notifications/{AppNotification,TabNotifications,NotificationsModel,NotificationsViews,NotificationsAPI}.swift`, `src/domain/notifications.ts`.

`A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = its tests, `R` and `RT` = the rules module's.

## Global Constraints

- Words are the iPhone's, in US English. Nothing for a later part shows: no push switches, no "Messages" row in Settings, and messages count nowhere (their part is next).
- What couldn't be asked is never said to be none: "Nothing yet" only once the list was asked. Offline the last copy shows with the out-of-date line.
- Nothing looks marked or saved unless the database said yes, or it's put back with a word.
- News about or from somebody you blocked shows nowhere, and isn't counted.
- Nothing depends on a swipe: each unread row has a button that does the same.
- Nothing in a notification's place is trusted: an id is a UUID, a username 3 to 24 of a-z, 0-9 and _, a year four digits from 2000 to 2100. Anything else opens nothing.
- Nothing of a notification goes to a log, a crash report or the usage stats.
- Targets are 48 dp, text has 4.5:1, text grows with the phone; the list is one column of at most 900 dp.
- `src/domain` changes: the cases and `app-features.ts`. Nothing under `ios/`, `.github/scripts` or `ios.yml` changes. No migration.

## Review Focus

1. Somebody marks one read and the phone loses its connection, or the answer is lost: the row and the count come back together, and a count asked meanwhile isn't lowered twice.
2. A notification leads to something that's gone (a deleted club, a shelf taken private, a book read's end): the page says so, and Back returns to the list, which no longer calls it new.
3. Somebody you blocked is one of three people folded into one notification: the row is gone, and the bell doesn't keep a count for something nobody can see.
4. A second phone, or the website, marks things read or changes an email switch: this phone shows that when it's opened again and never writes its older settings over them.
5. Large text or a 320 dp phone: the bell, the gear, and each tab's title and count can be read and pressed.

---

### Task 1: Two leftovers of a club's page

**Files:**
- Modify: `A/clubs/MembersTab.kt`, `android/phone/src/main/kotlin/live/bookworms/phone/Phone.kt`
- Test: `T/clubs/ClubTabsTest.kt`

- [ ] **Step 1:** Test `anOldBoardIsNotThisWeeks`: the board was asked, then can't be asked again; the Leaderboard row has no status and still opens.
- [ ] **Step 2:** Run `.clubs.ClubTabsTest`. Expected: that one FAILS (it says who leads).
- [ ] **Step 3:** No status while `board.old != null`. In `Phone.still` a target whose middle lies under the node described "Club page" counts as covered and is nudged down.
- [ ] **Step 4:** Run again, and compile `:phone`. Expected: PASS. Commit.

### Task 2: What a notification says and where it leads

**Files:**
- Create: `src/domain/shared-cases-notifications.ts`, `R/Notifications.kt`, `R/NotifyPrefs.kt`, `R/AppPlace.kt`, `RT/NotificationsTest.kt`
- Modify: `src/domain/shared-cases.ts`, `shared/cases/*.json` (made by `npm run -s cases`); `R/Duel.kt`, `R/Quests.kt`, `R/ClubGoal.kt` only where a title can't be asked without the whole thing

**Interfaces (produces):**
- `@Serializable data class Notification(id, kind, clubId: String?, subjectId: String?, data: JsonObject, createdAt: String, updatedAt: String, readAt: String?)` with `text(zone: ZoneId, filter: Boolean): NewsText`, `fun isFrom(blocked: Set<String>): Boolean` (any of `actor_ids`, `reviewer_id`, `owner_id`), `unread`, `isCheer`, `age(now: Instant): String`; `data class NewsText(title: String, body: String?, href: String)`; `object News { fun forYou(rows, skipCheers): List<Notification>; fun isMessage(kind) }`
- `enum class NotifyCategory(key, label, hint)`, `enum class NotifyChannel { Push, Email }`, `class NotifyPrefs` with `NotifyPrefs.of(stored: JsonElement?)`, `operator fun get(category, channel)`, `companion fun changed(stored: JsonElement?, category, channel, on): JsonObject` (only that switch changes, everything else stays as stored), `NotifyCategory.emailed`
- `data class Badges(unread: Int, friends: Int, clubs: Map<String, Int>, messages: Int)` with `Badges.of(json)`, `clubsTotal`, `social` (friends and clubs; messages come with their part)
- `sealed interface AppPlace` with `Book(id)`, `Person(username, guestbook)`, `Friends`, `Cheers`, `League`, `Borrowing`, `Lending`, `BuddyRead(id)`, `Review(copy)`, `Shelf(id, replies)`, `Clubs`, `Club(id)`, `Discussion(club, book)`, `Meetings(club)`, `Meeting(club, id)`, `Vote(club)`, `Polls(club)`, `Library(club)`, `ClubGoal(club, year)`, `ClubGoals`, `Goal`, `Home`, `Reports`; `AppPlace.of(path: String): AppPlace?`

- [ ] **Step 1:** Cases from `describeNotification` (each kind, each branch: one person and several, counts, with and without each optional part, profanity on and off, two time zones), `shortAge`, `newForYouRows`, `categoryOf` with `CATEGORY_LABELS`, `notifyPrefs` of odd stored shapes. No `club_goal` without a year (the website takes today's).
- [ ] **Step 2:** Replays in `NotificationsTest.kt`, with its own tests for `AppPlace.of` (each path the cases make has a place, except `/notifications` and messages; odd ids, other hosts, `..`, a username in capitals give null), `changed` (a stored switch this version doesn't know stays), `isFrom`, `Badges.of` (missing counts are 0, `clubs` of another shape is empty). Run `:rules:test`. Expected: doesn't compile.
- [ ] **Step 3:** Write the three files. Run `:rules:test`. Expected: PASS. Commit.

### Task 3: The store

**Files:**
- Create: `A/data/NewsBackend.kt`, `A/data/SupabaseNews.kt`, `A/notifications/NotificationStore.kt`, `T/data/SupabaseNewsTest.kt`, `T/notifications/NotificationStoreTest.kt`
- Modify: `A/data/Backend.kt`, `A/friends/{FriendStore,ActivityStore}.kt`, `A/data/{PeopleBackend,SupabasePeople}.kt` (`active()` goes: the counts mark you as here), `T/data/FakeBackend.kt`

**Interfaces (produces):**
- `interface NewsBackend { suspend fun notifications(limit: Int): List<Notification>; suspend fun badges(): Badges; suspend fun markRead(ids: List<String>?); suspend fun markReadFor(club: String?, clubBook: String?, friends: Boolean) }` — the table `notifications` newest `updated_at` first, `notification_badges`, `mark_notifications_read(p_ids)` (null is all), `mark_notifications_read_for(p_club, p_club_book, p_friends)`
- `class NotificationStore(backend, friends, copies, userId, notes, now) : ViewModel` with `val state: StateFlow<NewsState>` (`rows: List<Notification>?` null until known, `badges: Badges`, `old: Old?`), `suspend fun load(force = false)`, `fun read(row: Notification)`, `fun readAll()`, `fun seen(club: String? = null, clubBook: String? = null, friends: Boolean = false)`, `fun cheersCleared()`, and `val cheersRead: Flow<Unit>`

- [ ] **Step 1:** Tests: the list and the counts are asked together and the last list shows at once after a start; a failed ask keeps it with the out-of-date line; asked again inside 10 s it isn't; a row from somebody blocked is gone and the unread count is one lower; `read` shows at once in the row and the count, and both come back with "Couldn't mark that read." when it's refused; a count that was asked after the tap isn't lowered again; a row updated after it was marked (a new reply folded in) is new again; `readAll` marks only what's in the list and everything in the database; `seen` says nothing when it fails; a cheer marked read tells Home's cheers, and clearing those marks cheer rows read here; a changed count of friends asks the friends again, of clubs the clubs; signing out removes the copy.
- [ ] **Step 2:** Run. Expected: doesn't compile. **Step 3:** Write it. **Step 4:** Run `.notifications.*`, `*SupabaseNewsTest`, `.friends.FriendStoreTest`, `.friends.ActivityStore*`. Expected: PASS. Commit.

### Task 4: The list, and opening what it says

**Files:**
- Create: `A/notifications/{NewsRow,NotificationsPage}.kt`, `A/design/Swiped.kt`, `T/notifications/{NotificationsPageTest,NotificationPictures}.kt`, `T/shell/OpenNewsTest.kt`, `res/drawable/notifications.xml`
- Modify: `A/shell/{Places,MainScreen}.kt`, `R/Screens.kt` (the screen "Notifications")

**Interfaces (produces):**
- `NotificationsKey`; `fun Places.open(place: AppPlace)`
- `@Composable fun NotificationsPage(store, now, back, open: (Notification) -> Unit)`
- `@Composable internal fun NewsRow(row, now, open, clear)`; `@Composable internal fun Swiped(enabled, done, content)`

- [ ] **Step 1:** Tests: "New" and "Earlier" with "Mark all read"; "Nothing yet" only once asked, "Can't load" before that; a row is spoken "New: title. body, 5 minutes ago"; tapping marks it read and opens its place; the ✕ "Mark read: title" and a swipe past a third to either side do the same, a shorter one nothing; with large text the age stands under the words. In `OpenNewsTest` each `AppPlace` lands on its page and Back returns to the list (to Social's part for Friends and Clubs; your own guestbook on You; reports in the browser).
- [ ] **Step 2–4:** Run (doesn't compile), write, run `.notifications.*`, `.shell.OpenNewsTest`. Pictures beside the iPhone's. Commit.

### Task 5: The bell, and counts on Social

**Files:**
- Create: `A/notifications/Bell.kt`, `T/notifications/BellTest.kt`
- Modify: `A/settings/SettingsGear.kt`'s five callers (`A/library/LibraryHead.kt`, `A/friends/PersonPage.kt`, `A/shell/{PageTitle,YouPage}.kt`, `A/home/HomeScreen.kt`), `A/shell/Tabs.kt`, `A/social/SocialPage.kt`, `A/design/Fields.kt` (`Segments`)

**Interfaces (produces):** `@Composable fun HeadButtons()` (bell, then gear), `@Composable internal fun CountDot(count: Int)` ("99+" above 99), `Segments(name, choices, picked, count: (T) -> Int = { 0 }, …)`

- [ ] **Step 1:** Tests: the bell on all five tabs, spoken "Notifications, 3 new" or "Notifications"; Social's tab spoken "Social, 2 new" in the bar and on the rail; Friends has no count while it's open, Clubs its total; every title is whole at 320 dp with double text, every target 48 dp.
- [ ] **Step 2–4:** Run (fails), write, run `.notifications.*`, `.shell.*`, `.social.*`; new pictures. Commit.

### Task 6: New for you on Home, and what you've seen

**Files:**
- Create: `A/notifications/NewForYouCard.kt`, `T/home/NewForYouTest.kt`
- Modify: `A/home/HomeScreen.kt`, `A/shell/MainScreen.kt`, `A/clubs/{ClubPage,DiscussionPage}.kt`, `A/friends/{FriendsPart,LeaguePage,LendingPage}.kt`

- [ ] **Step 1:** Tests: nothing new, no card; five at most, "7 new · see all" opens the list, "3 new" up to five; "Clear all" marks everything read and the card goes; cheers aren't in it while Home's cheers line shows them, and are once that is away; opening a club, a discussion, Friends, the league and the lending shelf marks their news read once shown, not when the page couldn't be asked.
- [ ] **Step 2–4:** Run (fails), write, run `.home.*`, the five pages' tests, `.shell.MainScreenTest`; pictures. Commit.

### Task 7: Which news comes by email

**Files:**
- Create: `T/settings/NewsSwitchesTest.kt`
- Modify: `A/data/{AccountBackend,SupabaseAccount}.kt`, `A/settings/{SettingsModel,SettingsPage}.kt`, `A/shell/MainScreen.kt`, `docs/google-play.md`, `src/app/privacy/page.tsx` only if it doesn't already say the time zone is stored

- [ ] **Step 1:** Tests: eight rows with their hint and an "Email" switch, none for messages and no push; a switch saves only its own part of what's stored, asked fresh; a failed save puts it back with a word; the phone's time zone is saved when it differs, and nothing is said when that fails.
- [ ] **Step 2–4:** Run (fails), write, run `.settings.*`, `*SupabaseAccount*`; picture. Commit.

### Task 8: The phone, the list of features, the README

**Files:**
- Create: `android/phone/src/main/kotlin/live/bookworms/phone/NotificationsPathTest.kt`
- Modify: `android/phone/reader.mjs`, `.github/workflows/android.yml` (its phone), `android/README.md`, `src/domain/app-features.ts` (`notifications-list`, `notification-email`: `android: true`)

- [ ] **Step 1:** Two new readers, friends of each other: one cheers and recommends a book; the other sees the bell's count, opens the list, opens the book, comes back to a list that no longer calls it new, marks the rest read, and turns an email switch off. At the database: `read_at` is set for that reader alone, and a stranger reads none of them.
- [ ] **Step 2:** `node --check`, `npx eslint`, `:phone:compileDebugKotlin`, `npx vitest run --project unit`, `npx tsc --noEmit`, the whole Android check with pictures. Expected: all PASS. Commit.

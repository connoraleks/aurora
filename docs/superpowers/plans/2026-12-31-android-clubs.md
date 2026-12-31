# Android clubs, first piece: your clubs, joining and a club's page Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android you see your clubs under Social and on Home, start one, join one from an invitation, a link or a code, and open a club's page with its book, everyone's place in it, its numbers and its people.

**Architecture:** One `ClubStore` for the account holds your clubs, their cards and who invited you, for Social, Home, Search and Getting started alike; it alone starts, joins and answers, and after a lost answer it asks the database before it says anything. A club's page and its People page share one `ClubModel` that asks again each time they come up and keeps the last answer on the phone. When the database says you aren't in a club, the copy goes and every page of it closes. The rules (race line, standing, member lines, words, codes, meeting times) are in `android/rules` and replay the website's answers.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 4). The iPhone's: `ios/Aurora/Clubs/{ClubsView,ClubCardView,ClubMenu,ClubView,ClubRoomViews,ClubRoomCards,ClubPeopleView,RaceViews}.swift`, `ios/Aurora/Domain/{ClubHub,ClubLook,ClubRoom}.swift`, `ios/Aurora/Services/SocialAPI.swift`.

Part 4 is five pull requests. This is 4a. 4b: club room and books in common, inviting people, club settings, leaving, reporting. 4c: club books, finish-by, Home's book-club card. 4d: discussion. 4e: meetings.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- No button, tile, menu entry or line that leads to something a later piece brings: no Discussion, Vote, Nominate, "Next meeting" as a button, Invite, Manage, gear, tiles, "Choose a book", or link on the standing line. What's only said (new comments, the next meeting's time, an open round) is said.
- Nothing looks saved until the database said yes, or is visibly put back. Double taps do nothing. After a lost answer ask before repeating.
- What you may see is the database's answer each time. When you aren't in a club anymore its pages close with a line saying so, and its copy goes from the phone.
- A club's color dresses its own pages only.
- Nothing in a link is trusted: a code is ten characters of the code's alphabet, or there's nothing to ask.
- Nothing about a club in a log, a crash report or the usage stats beyond the screen's name and how you joined.
- ✕ when a sheet closes, a back arrow only when going back.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`; the website's `assetlinks` and the manifest gain `/join/`.

## Review Focus

1. You were removed from the club, or it was deleted, while its page or its People page is open or kept for the next start: both close with one line, the copy is gone, Back doesn't lead to it, and "couldn't be asked" isn't mistaken for "not in it". (Task 5, Task 6)
2. The answer to "Create club", "Join club" or "Join" gets lost: no second club, and you land in the one that was made or joined. (Task 3, Task 4)
3. A link with a broken, old, foreign or your own club's code; the same link tapped twice; and a link while signed out or while the join sheet is open already. (Task 4)
4. A member you can't see: no profile, no reading, blocked by you. They have no place on the line, no numbers, and count nowhere as "0%". (Task 1, Task 5)
5. The same reading said twice: your place on the card, the race line and the standing line after you log, before the club was asked again. (Task 3, Task 5)

---

### Task 1: The rules, from the website

**Files:**
- Create: `src/domain/shared-cases-clubs.ts`, `R/{ClubLook,ClubWords,ClubRoom,Race,InviteCodes,MeetingTimes}.kt`, `RT/ClubsTest.kt`, `shared/cases/{club-look,club-emblem,club-card-words,club-invite-words,club-standing,club-room,club-member-line,club-member-badge,race-spots,race-places,race-passed,race-board,invite-codes,meeting-time}.json`
- Modify: `src/domain/shared-cases.ts`, `R/WebLink.kt`, `RT/WebLinkTest.kt`

**Interfaces (produces):**
- `enum class ClubRole { owner, admin, member; val isAdmin; val label: String? }` serial names as in the database; `label` "Owner", "Admin", null.
- `data class ClubLook(emblem: Bookplate?, motto: String, color: String?)` with `ClubLook.of(emblem: JsonElement?, motto: String?, color: String?)`, `NONE`, `ink: BookplateInk`, `shownColor: String?`, `theme: PageTheme?` (custom backdrop and accent, null for none), `label(clubName: String?)`: emblem's description.
- `object ClubWords`: `newComments(n)`, `yours(percent: Double?)`, `average(percent: Double?, readers: Int): String?`, `round(voting: Boolean, nominations: Int)`, `invite(inviter: String?, members: Int, book: String?)`, `declined(club)`, `INVITE_GONE`, `members(n)`.
- `data class Place(userId: String, percent: Double, finished: Boolean)`; `ClubWords.standing(places: List<Place>, me: String?, name: (String) -> String): String`.
- `data class ClubRoom(since: String, founder: String?, booksRead: Int, members: Map<String, MemberReading>, sharedCount: Int, shared: List<SharedBook>)`, `ClubRoom.of(JsonElement?): ClubRoom?`, `stats(clubBooks: Int, today: LocalDate, zone: ZoneId): List<RoomStat>`, `memberLine(...)`, `memberBadge(userId, role, founder)`, `MEMBER_ROWS = 6`.
- `object Race`: `data class Row(userId, percent, weekAgo, finished)`, `data class Spot(userIds: List<String>, position: Double)`, `spots(rows, me)`, `places(spots, width: Double, gap: Double): List<Double>` (gap shrinks only when they'd not all fit), `passedYou(rows, me)`, `spoken(rows, me, name)`, `data class Board(userId, days, books, streak)`, `ranked(rows)`.
- `object InviteCodes`: `normalize`, `format`, `isWhole(code)`, `extract(typed)`: a link's `/join/<code>` or what was typed.
- `MeetingTimes.text(instant: Instant?, zone: ZoneId, withZone: Boolean = false)`: "Mon, Jan 4, 7:30 PM", "Time to be confirmed" for null.
- `WebLink.Join(code)` for `/join/<code>`, two parts, a whole code, else null.

- [ ] **Step 1:** Write the case file module: every branch of each function above, with a member nobody can see, ties, a crowd of five at one place, everybody finished, nobody; emblem known and unknown; stored looks with junk; rounds with 0, 1 and 3; codes with spaces, dashes, `O`/`0`, links with a query and a trailing slash. `race-places` is worked out by evaluating `raceLeft` with a width of 100 and a gap in percent. `npm run -s cases`; look at `git status --short shared`.
- [ ] **Step 2:** `RT/ClubsTest.kt` replays them, plus `WebLinkTest` for `/join`. Run. Expected: doesn't compile.
- [ ] **Step 3:** Write the rules. Run `:rules:test --tests '*ClubsTest*' --tests '*WebLinkTest*'`. Expected: PASS.
- [ ] **Step 4:** Commit.

### Task 2: Asking the database

**Files:**
- Create: `A/data/ClubsBackend.kt`, `A/data/SupabaseClubs.kt`
- Modify: `A/data/{Backend,SupabaseBackend}.kt`, `T/data/FakeBackend.kt`
- Test: `T/data/SupabaseBackendTest.kt` (or a class beside it), throwaway `supabase/tests/zz-clubs.test.ts` against the real rules

**Interfaces (produces):**
- `MyClub(id, name, description, role: ClubRole, members: Int, look: ClubLook)`; `ClubCard(clubId, clubBookId?, bookId?, title?, authors, cover?, mine: Double?, average: Double?, readers, newComments, meetingId?, meetingAt: String?, round: ClubRound?)`; `ClubRound(voting, nominations)`; `ClubInvitation(id, clubId, club, description, members, book, cover, inviter)`; `InvitePreview(clubId, name, members, role, look)`; `ClubMember(userId, role, joinedAt, person: Person?)` with `name` "Former member" without one; `ClubBook(id, status, bookId, title, authors, cover, startedAt, finishBy)`; `Club(id, name, description, look, role, members, books, finished: Int)` with `current`, `upNext`.
- `interface ClubsBackend`: `myClubs()`, `clubCards()`, `clubInvitations()`, `createClub(name, description): String`, `previewInvite(code): InvitePreview?`, `redeemInvite(code): String`, `answerInvitation(id, accept)`, `undoDecline(id)`, `club(id): Club?` (null when you're not among its members), `clubPlaces(bookId, memberIds): List<Place>`, `clubRoom(id, zone): ClubRoom?`, `clubBoard(id, zone): List<Race.Board>`.
- `FakeBackend`: `clubs`, `cards`, `invitations`, `invites` (by code), `clubPages`, `places`, `rooms`, `boards`, with questions `myClubs`, `clubCards`, `createClub <name>`, `redeem <code>`, `answer <id> <accept>`, `undoDecline <id>`, `club <id>` and so on.

- [ ] **Step 1:** Tests: what's asked (columns from `Reads`, filters, orders, parameters) and what's read, for each; a club's look that can't be asked for leaves the list; a member without a profile; you not among them is null; no members asks nothing. Expected: don't compile.
- [ ] **Step 2:** Build. Run the class. Expected: PASS.
- [ ] **Step 3:** Try every question against the real rules with two readers and a stranger: the stranger gets no club, no members, no room, no board, no cards; a preview tells only name, count, role, emblem and motto; an answered, a withdrawn and somebody else's invitation are refused.
- [ ] **Step 4:** Commit (without the throwaway).

### Task 3: Your clubs under Social

**Files:**
- Create: `A/clubs/{ClubStore,ClubsPart,ClubCard,ClubEmblem}.kt`
- Modify: `A/social/SocialPage.kt`, `A/shell/{Places,MainScreen}.kt` (`ClubKey(clubId)` "club", `ClubPeopleKey(clubId)` "club people", `screenOf`, `Places.leaveClub(clubId)`), `R/Usage.kt` only if a name is missing
- Test: `T/clubs/{ClubStoreTest,ClubsPartTest}.kt`, `T/shell/PlacesTest.kt`

**Interfaces (produces):**
- `class YourClubs(clubs: List<MyClub>, cards: Map<String, ClubCard>, invitations: List<ClubInvitation>)`.
- `ClubStore(backend: ClubsBackend, copies, userId, notes, counts, now)`: `lists: StateFlow<YourClubs?>`, `trouble: StateFlow<Old?>`, `load(force)`, `suspend create(name, description): Made` and `join(code): Made` where `Made` is an `Outcome` with the club's id, `answer(invitation, accept): Outcome`, `undo(invitation): Outcome`, `gone: SharedFlow<MyClub>` for a club that was in the last answer and isn't in this one; `COPY = "clubs"`, `pageOf(clubId) = "club <id>"`, removed when a club is gone.
- `ClubDoors(club: (id) -> Unit, people: (id) -> Unit, book: (bookId) -> Unit, person: (username) -> Unit)`.
- `clubsPart(...)` items of the Social page's `LongPage`, laid out by `BookPageLayout`; `ClubCardPanel(club, card, mine: Double?, hold, open)`; `ClubEmblem(look, clubName, size, says)`, `ClubMotto(look)`.

Behavior: hero with up to three covers; invitations "You're invited" / "N invites"; empty card "You're not in any clubs yet"; "Start a club" and "Join with a code" (their sheets come with Task 4, in the same pull request); order and words as in the iPhone's `ClubsView`. A card's place is your library's own once that's in. Hold and a visible "More" both open the same menu: View club, View book, then Log progress or Start reading. Decline is undone from the note. An out-of-date line when they couldn't be asked, and a retry when there's nothing kept.

- [ ] **Step 1:** Store tests: loads once in ten seconds unless forced; cards or invitations failing alone leave the rest; the copy shows at once; a club gone is told once and its copy removed, and nothing is told when they couldn't be asked; create with a lost answer finds the new club by asking, and two taps make one; join with a lost answer finds it; an invitation that's gone says "That invite isn't open any more." and leaves the list; accept opens the club; decline, undo; offline words. Page tests: every word above, both layouts, the menu by hold and by button, big targets, large text.
- [ ] **Step 2:** Run. Expected: don't compile, then FAIL.
- [ ] **Step 3:** Build. Run both classes. Expected: PASS.
- [ ] **Step 4:** Bend three rules (the gone test, the undo, the once-only create), see the right tests fail, put them back. Commit.

### Task 4: Starting and joining

**Files:**
- Create: `A/clubs/{StartClub,JoinClub}.kt`
- Modify: `A/shell/{Places,MainScreen}.kt`, `android/app/src/main/AndroidManifest.xml` (`/join/`), the website's `assetlinks` paths test if it lists them, `A/clubs/ClubsPart.kt`
- Test: `T/clubs/{StartClubTest,JoinClubTest}.kt`, `T/shell/{PlacesTest,LinksTest}.kt`

**Interfaces:**
- `StartClubSheet(store, made: (clubId) -> Unit, close)`; name 1 to 80, description at most 1,000; "Create club" / "Creating…"; "Couldn't create the club. Try again."
- `JoinClubSheet(store, start: String, joined: (clubId) -> Unit, close)`; screen "Join a club"; preview of a whole code only, asked again when it changes, an older answer never over a newer one.
- `Places.joining: String?` set by `follow(WebLink.Join)`, which also goes to Social's Clubs; `joined()` clears it.

- [ ] **Step 1:** Tests: the two forms' limits and words; typed text asks before it's dropped; paste; a link pasted into the field; preview, bad code, offline (says so and can be tried again, not "doesn't work"); already a member opens; joining fails; the code from a link; a second link while the sheet is open replaces the code; a link followed signed out waits for the sign-in as others do; the club opens on Social's stack with Clubs behind it.
- [ ] **Step 2:** Run. Expected: FAIL.
- [ ] **Step 3:** Build. Expected: PASS. Commit.

### Task 5: A club's page

**Files:**
- Create: `A/clubs/{ClubModel,ClubPage,ClubBookCard,RaceLine,ClubMembers}.kt`
- Modify: `A/shell/MainScreen.kt`, `A/library/ShelfModel.kt` or `A/find/Adding.kt` only if "Start reading" needs a way in
- Test: `T/clubs/{ClubModelTest,ClubPageTest,RaceLineTest}.kt`

**Interfaces:**
- `KnownClub(club: Club?, places: List<Place>, room: ClubRoom?, gone: Boolean, old: Old?)`; `ClubModel(backend, store, copies, userId, clubId, zone)`: `page: StateFlow<KnownClub>`, `load()`, `board: StateFlow<List<Race.Board>?>`, `loadBoard()`.
- `RaceLine(rows, me, face: @Composable (userId) -> Unit, says: String)`: 5 dp line filled up to you, faces 32 dp side by side, "+N" for a crowd, one description for TalkBack.
- `ClubPage(model, shelf, actions, adding, doors, back)`.

Behavior: heading; book card with cover, title, authors, race line, standing line, "Log progress" or "Start reading"; no book: "No book picked yet" with the admin's or the member's line; big numbers; Members card with six rows and "All N members". One column, two from the width the iPhone splits at (tablet and open foldable). The page wears the club's color, else the cover's light. Your own place comes from your library once that's in. Gone while open: closes with "You're not in <club> anymore."; opened when already gone: "Club not found" / "You may have left this club.".

- [ ] **Step 1:** Tests for all of it, Review Focus 1, 4 and 5 included. Run. Expected: FAIL.
- [ ] **Step 2:** Build. Expected: PASS.
- [ ] **Step 3:** Bend three rules, see the right tests fail, put them back. Commit.

### Task 6: People

**Files:**
- Create: `A/clubs/ClubPeople.kt`, `T/clubs/ClubPeopleTest.kt`
- Modify: `A/shell/MainScreen.kt`

Behavior: "People"; "Members" with the count, rows as in `PersonRow` with the role's tag, "Former member" without a link; "Leaderboard" "This week": Reader, Days "3/7", Streak "🔥 12" or "–", Books, "You" for you; "Nobody has logged any reading yet."; at large text the numbers go under the name. TalkBack hears one line a reader.

- [ ] **Step 1:** Tests. Run. Expected: FAIL. **Step 2:** Build. Expected: PASS. **Step 3:** Commit.

### Task 7: Clubs on Home, in Search and on somebody's page

**Files:**
- Modify: `A/home/{HomeScreen,GettingStarted}.kt`, `A/search/*.kt`, `R/HomeOrder.kt` only if the order lacks clubs, `A/friends/PageHeader.kt` (the shared clubs lead to their pages), `A/shell/MainScreen.kt`
- Test: `T/home/{HomeScreenTest,GettingStartedTest}.kt`, `T/search/*Test.kt`, `T/friends/PersonPageTest.kt`

Behavior: "Your clubs" with up to three cards and "See all N" where the iPhone has it in every layout, hidden without clubs and by Arrange Home; "Join or start a club" as the third first step, the card staying until book, club and friend are there; the invite card's words with the club and its "Start a club" / none (inviting your club comes with 4b); clubs in Search's list by name, first letters and words, as `search-people` says.

- [ ] **Step 1:** Tests. Run. Expected: FAIL. **Step 2:** Build. Expected: PASS. **Step 3:** Commit.

### Task 8: Two readers on a phone, pictures, papers

**Files:**
- Create: `android/phone/src/main/kotlin/live/bookworms/phone/ClubsPathTest.kt`, `T/clubs/ClubPictures.kt` and its pictures
- Modify: `android/phone/reader.mjs`, `android/phone-test.sh` if a reader is new, `src/domain/app-features.ts` (`clubs-list`, `join-club`, `home-clubs`, `search-people`, `club-members` ticked; `club-page` stays until 4e has its meeting), `src/domain/whats-new-android.test.ts` unchanged until the part is done, `android/README.md`, `docs/architecture.md`

- [ ] **Step 1:** Phone test: one reader starts a club; the other joins it with its link's code, sees the club's page with both on it, opens People; the club is on Home and still there after a restart.
- [ ] **Step 2:** Pictures: the list, the invitations, a club's page and People, in Night and Paper, at double text, unfolded; laid beside the iPhone's.
- [ ] **Step 3:** The full Android check, the website's tests, types and lint. Expected: all pass.
- [ ] **Step 4:** Commit. Final review by a fresh reviewer, one pass of fixes, pull request.

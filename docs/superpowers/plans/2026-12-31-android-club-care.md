# Android clubs, second piece: the club room, inviting people and looking after a club Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android a club's page shows its room and the books its members have in common; admins invite people, by name or with a link, look after the club's name, chat, members and reports; everyone can leave or report a club, and its owner can hand it over or delete it.

**Architecture:** What's asked to look after a club is its own interface, `ClubCareBackend`, beside `ClubsBackend`. A club's settings and its reports are pages of their own on the tab you're on, in the club's color; inviting is one sheet over whatever page you came from, opened by the club's id. Every change waits for the database's yes, and after a lost answer the club, its invites or its links are asked again before anything is said. Leaving and deleting go through `ClubStore`, which already closes a club's pages and takes its copy off the phone.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 4). The iPhone's: `ios/Aurora/Clubs/{ClubSettingsView,InvitesSheet,InvitePeopleViews,ClubRoomViews,ClubRoomCards,ClubMenu}.swift`, `ClubReportsView` in `VoteAndPollsViews.swift`, `ios/Aurora/Services/{ClubAdminAPI,ClubInvitesAPI,SocialAPI}.swift`.

Part 4 is five pull requests. This is 4b, on top of `2026-12-31-android-clubs.md` (4a). 4c: club books, finish-by, Home's book-club card. 4d: discussion and the club's own cover art. 4e: meetings.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- No button, line or switch for what a later piece brings: no Decorate, Club card, seals, trophies, look, superlatives, "members may share the vote", club cover art, "Open discussion" or "Open meeting". "The club finished X" leads to the book until its discussion is there.
- Only what your role allows is offered, by the rules of `src/domain/club-roles.ts`; the database decides, and when it says no the page asks again what you are.
- Nothing looks saved until the database said yes, or is visibly put back. Double taps do nothing. After a lost answer ask before repeating.
- A back arrow when going back, ✕ when a sheet closes. Back on a page with typed words asks first.
- Nothing about a club, its people, an invite's code or a report in a log, a crash report or the usage stats beyond a screen's name.
- A reported message's or comment's words are only ever what the database hands an admin; a comment past where you've read isn't shown. Nothing of a report is kept on the phone.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.

## Review Focus

1. Your role changes while its page, its settings, its reports or the invite sheet is open (made a member, handed the club, taken out): the next thing you do is refused in plain words and what you may not do anymore goes. (Tasks 4, 5, 6)
2. The answer to "Invite", "Create invite link", "Make owner", "Remove", "Leave" or "Delete" gets lost: nothing is done twice, no second link, and what happened is what the page shows. (Tasks 4, 5)
3. Two people look after the same club: an invite was canceled or answered, a member left, a report was handled already by the time you tap. (Tasks 4, 5, 6)
4. A club of one, of two, and of a hundred; a member with a very long name, or who isn't there anymore; no finished book, no books in common, a room that couldn't be read. (Tasks 3, 5)
5. Typed words: a name of only spaces or over 80 characters, a description over 1,000, the club's name typed with another case when deleting it, and the phone turned or the app closed while you type. (Task 5)

---

### Task 1: The rules, from the website

**Files:**
- Modify: `src/domain/shared-cases-clubs.ts`, `R/{ClubRoom,ClubWords}.kt`, `RT/ClubsTest.kt`
- Create: `R/{RoomLook,ClubRoles}.kt`, `shared/cases/{room-look,room-shelf,room-portraits,shared-books,club-roles,invite-states,invite-refusals,club-reports}.json`

**Interfaces (produces):**
- `data class RoomLook(shelf: ShelfStyle, keepsakes: List<Keepsake>)` with `RoomLook.of(shelf: JsonElement?, keepsakes: JsonElement?)`, `DEFAULT` (glass, candle and plant), `look: ShelfLook` for the drawing.
- `ClubRoom.shelf(current: SpaceBook?, shared: List<SpaceBook>, finished: List<SpaceBook>): RoomBooks(last: SpaceBook?, others: List<SpaceBook>)`; `ClubRoom.portraits(members: List<M>, seals: Int = 0): Portraits<M>(members, more)`; `ROOM_PLACES = 6`.
- `object SharedBooks`: `SHOWN = 4`, `empty(members: Int)`, `readers(names)`, `line(shared, members): SharedLine(text, book)?`.
- `ClubRole.canLeave`, `canEdit`, `canRemove(them)`, `canChangeRole(them)`.
- `ClubWords.inviteState(state: InviteState): String?`, `inviteRefused(message: String?): String`, `reports(open: Int)`; `enum class InviteState { CanInvite, Member, Invited, Declined, Unavailable }` with the database's names, an unknown one read as `Unavailable`.

- [ ] **Step 1:** Cases: a stored room with an unknown shelf, unknown and repeated keepsakes, three of them, none, no row; a shelf with no book, only the current one finished again, another edition of the current one, one finished with shared ones, four finished; portraits of 0, 6, 7 and 100 members; shared lines for a pair of two, a pair of three, three of three, three of five, eleven of eleven; every pair of roles; every state and every refusal plus an unknown one and none; 1 and 1,200 reports. `npm run -s cases`.
- [ ] **Step 2:** Replay them in `ClubsTest`. Run `:rules:test --tests '*ClubsTest*'`. Expected: doesn't compile.
- [ ] **Step 3:** Write the rules. Expected: PASS. Commit.

### Task 2: Asking the database

**Files:**
- Create: `A/data/{ClubCareBackend,SupabaseClubCare}.kt`, `T/data/SupabaseClubCareTest.kt`
- Modify: `A/data/{Backend,SupabaseBackend,ClubsBackend,SupabaseClubs}.kt`, `T/data/FakeBackend.kt`, `T/clubs/Clubs.kt`; throwaway `supabase/tests/zz-club-care.test.ts`

**Interfaces (produces):**
- `Club.finished: List<ClubBook>` (the last one read first, all of them) instead of a count, `Club.room: RoomLook`; a room look that can't be asked for is the default one.
- `InviteOption(person: Person, friend: Boolean, state: InviteState)`, `PendingInvite(id, person)`, `InviteLink(id, code, role, expiresAt, most: Int?, used, forShare)` with `url`, `ClubReport(id, kind, subjectId, reason, details, status: ReportStatus, at, reporter: String?, said: Said?)`, `Reported(id, author, words, hidden, gone)`, `enum class ReportStatus { Open, Handled, Dismissed }`.
- `interface ClubCareBackend`: `inviteOptions(clubId, words: String?)`, `pendingInvites(clubId)`, `inviteToClub(clubId, userId)`, `cancelInvite(id)`, `inviteLinks(clubId)`, `makeInviteLink(clubId, role, until: Instant)`, `revokeInviteLink(id)`, `describeClub(clubId, name, description)`, `clubChat(clubId): Boolean`, `setClubChat(clubId, on)`, `setClubRole(clubId, userId, role)`, `handOverClub(clubId, userId)`, `takeOutOfClub(clubId, userId)`, `deleteClub(clubId)`, `reportClub(clubId, reason, details)`, `openReports(clubId): Int`, `clubReports(clubId)`, `closeReport(id, clubId, status)`, `hideComment(id)`, `hideMessage(id)`.
- A change that found no row throws `BackendError(null-safe status 403, ClubCareBackend.NOT_YOURS, …)`, as with a refusal.

- [ ] **Step 1:** Tests of what's asked (columns from `Reads`, filters, orders, parameters, bodies) and what's read. Expected: don't compile.
- [ ] **Step 2:** Build. Expected: PASS.
- [ ] **Step 3:** Against the real rules with an owner, an admin, a member and a stranger: every question and change of the interface, each by whoever may and whoever may not. Note what refuses with an error and what with no row.
- [ ] **Step 4:** Commit (without the throwaway).

### Task 3: The room and the books in common

**Files:**
- Create: `A/clubs/{ClubRoomCard,SharedBooksCard}.kt`, `T/clubs/ClubRoomTest.kt`
- Modify: `A/clubs/ClubPage.kt`, `T/clubs/ClubPictures.kt` (or where the club's pictures are)

Behavior: after the numbers the card "Club room" with its lit board (`ShelfSample`'s), a keepsake at each end, the last finished book largest and up to two beside it, or a dashed empty place; "The club finished X" leading to the book, or "The first book the club finishes goes here."; under it the members' pictures in gold frames, "+N" to People; the club's description. Then "Books in common": four across, up to four faces under each, "All N" / "Show fewer", "The N with the most readers.", the line that leads to its book, or the empty words. Sizes as `RoomSizes`. A picture's frame leads to its person; who isn't there anymore leads nowhere. TalkBack: the card is named "<Club's> room", a cover "X, read by you, Ana and Leo". Without a room that could be read the shelf stands with what the club finished, and Books in common isn't there. Two columns stay for later pieces, the page is 720 dp wide at most.

- [ ] **Step 1:** Tests, Review Focus 4 included. Expected: FAIL.
- [ ] **Step 2:** Build. Expected: PASS. Bend two rules, see it fail, put them back. Commit.

### Task 4: Inviting people

**Files:**
- Create: `A/clubs/{ClubInvites,InvitePeople}.kt`, `T/clubs/{ClubInvitesTest,InvitePeopleTest}.kt`
- Modify: `A/clubs/{ClubCard,ClubMembers,ClubPage}.kt`, `A/home/{GettingStarted,HomeScreen}.kt`, `A/shell/MainScreen.kt`

**Interfaces (produces):**
- `ClubDoors.invite: (clubId: String) -> Unit`.
- `ClubInvites(backend: ClubCareBackend, clubId, notes, now)`: `people: StateFlow<Invitable>` (`options: List<InviteOption>?`, `words`, `are: Looking`, `pending: List<PendingInvite>`, `sending: Set<String>`), `links: StateFlow<List<InviteLink>?>`, `trouble: StateFlow<Old?>`, `load()`, `look(words)`, `suspend invite(person)`, `suspend cancel(invite)`, `suspend make(role, days)`, `suspend revoke(link)`, each an `Outcome`.
- `InvitePeopleSheet(model, owner: Boolean, close)`.
- `smallestYouRun(clubs: List<MyClub>): MyClub?`; `FirstDay.Invite` keeps `start`.

Behavior: as the iPhone's `InvitesSheet`; ways in: "Invite" beside Members, "Invite people" in the club card's menu, "Invite your club" on Home's card, each only for clubs you run. "Revoke" asks first ("Revoke this link?" / "Nobody can join with it anymore."), because the link can't be brought back. Offline is said apart from "Nobody found".

- [ ] **Step 1:** Model tests: friends at once, a search a moment after typing, an older answer never over a newer one, "Invited" follows the waiting list, each refusal's words, lost answers for all four (Review Focus 2), somebody answered meanwhile (3), not an admin anymore (1). Sheet tests: every word and state, the role only for an owner, the days, copy and share, targets, large text. The ways in: there for admins, not for members.
- [ ] **Step 2:** Run. Expected: FAIL. **Step 3:** Build. Expected: PASS. Bend three rules, put them back. Commit.

### Task 5: Club settings, leaving and deleting

**Files:**
- Create: `A/clubs/{ClubCare,ClubSettingsPage}.kt`, `T/clubs/{ClubCareTest,ClubSettingsTest}.kt`
- Modify: `A/clubs/{ClubStore,ClubPage,ClubModel}.kt`, `A/settings/ProfileCard.kt` (`leaving` for any form), `A/shell/{Places,MainScreen}.kt`, `R/Usage.kt`

**Interfaces (produces):**
- `ClubSettingsKey(clubId)` "club settings", `ClubReportsKey(clubId)` "club reports", both closed by `Places.leaveClub`; screens "Club settings" and "Club reports" if the usage list has them, else none.
- `ClubDoors.settings`, `ClubDoors.reports`.
- `ClubStore.leave(club: Club): Outcome`, `ClubStore.delete(club: Club): Outcome`; `gone: Flow<GoneClub(id, words)>` with "You're not in X anymore.", "You left X." or "You deleted X.".
- `ClubCare(backend, clubs: ClubStore, page: ClubModel, notes, me)`: `chat: StateFlow<Boolean?>`, `load()`, `describe(name, description)`, `setChat(on)`, `setRole(member, role)`, `handOver(member)`, `takeOut(member)`, `report(reason, details)`, each an `Outcome`.
- `KnownClub.reports: Int` for admins, not kept in the copy.

Behavior: gear "Club settings" at the page's top for every member. Sections in the iPhone's order and words, without what's left out above. Save stands under the two fields and is off until something changed; leaving the page with changes asks "Save your changes?". "Saved." once. Chat's switch as `SettingSwitch`. Members: rows with ⋯ "Manage <name>". Removing, handing over, leaving ask first; deleting asks for the club's name, exactly but for spaces around it, in a sheet of its own.

- [ ] **Step 1:** Tests for all of it with owner, admin and member, Review Focus 1, 2, 3 and 5 included. Expected: FAIL.
- [ ] **Step 2:** Build. Expected: PASS. Bend four rules, put them back. Commit.

### Task 6: What members reported

**Files:**
- Create: `A/clubs/ClubReportsPage.kt`, `T/clubs/ClubReportsTest.kt`
- Modify: `A/clubs/ClubPage.kt`, `A/shell/MainScreen.kt`

Behavior: page "Reports" from settings, and from a row "N reports to look at" on the club's page while one is open. As the iPhone's `ClubReportsView`. Hiding hides first, then closes the report; when hiding fails the report stays open. A tap is answered on its report alone; the others can be handled meanwhile. A page that couldn't be loaded says so with "Try again" and never "Nothing reported".

- [ ] **Step 1:** Tests. Expected: FAIL. **Step 2:** Build. Expected: PASS. Bend two rules, put them back. Commit.

### Task 7: On a phone, pictures and papers

**Files:**
- Modify: `android/phone/src/main/kotlin/live/bookworms/phone/ClubsPathTest.kt`, `T/clubs/ClubPictures.kt`, `src/domain/app-features.ts` (`club-invite`, `club-leave`, `club-report`), `docs/architecture.md`, `android/README.md` where they list screens
- Test: the whole Android check, the website's unit tests, types and lint

- [ ] **Step 1:** Phone test: the starter makes the link in the app, invites the third reader by name; the joiner follows the link; the starter makes the joiner an admin, who sees "Invite"; the joiner leaves; the starter deletes the club, and the database has nothing of it.
- [ ] **Step 2:** Pictures in Paper and Night, one with large text: the room and the books in common, the invite sheet, settings for an owner, reports. Look at each beside the iPhone's.
- [ ] **Step 3:** Everything once: rules, app with pictures, both assembled, website's unit tests, types, lint. Expected: green.
- [ ] **Step 4:** Fresh reviewer, fixes, pull request, auto-merge.

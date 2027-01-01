# Android, books between friends, third piece: reading a book together Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android you start a buddy read with friends, answer an invitation to one, see where everyone is, split the book into weeks, and do all a host can do.

**Architecture:** Plain rules for the schedule and the words, replayed from the website's own code. One store per account holds your buddy reads and each opened one, and is the only thing that changes them. It starts from the sheet "Share with friends" of 6b (a third way), and its page is opened from Social, from the book and from the start itself. None of it is kept on the phone.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 6: `buddy-reads`). The iPhone's: `ios/Aurora/Domain/{BuddySchedule,FriendNotes}.swift`, `ios/Aurora/Services/FriendNotesAPI.swift`, `ios/Aurora/Friends/FriendNoteViews.swift`. The website's: `src/domain/{buddy-schedule,friend-notes}.ts`, `src/app/(app)/buddy-reads/[id]/page.tsx`, `src/components/buddy-schedule.tsx`.

This is 6c. The link `/buddy-reads/<id>` comes with every other link in 6f, and alerts about one with part 7.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- Nothing looks started, joined, left or saved until the database said yes. Double taps do nothing. After a lost answer the read is looked at before anything can go twice.
- How far a buddy is and how they rated it is the database's answer each time; the app never works out or keeps either. A rating that waits for you is only ever "Their rating shows when you finish."
- Whoever you block is out of every buddy read on the screen at once, by name too. Nobody is told.
- Couldn't ask never reads as "not open to you" or "no buddy reads".
- Everything reachable by holding also has a visible button.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.

## Facts about the database

`my_buddy_reads()` gives those you're in or invited to that haven't ended, invitations first, then the newest; `buddy_read(p_id)` gives one, or null when you're neither. Each: `id, created_at, ended, starts_on, ends_on, my_status 'invited'|'joined', my_role 'host'|'cohost'|'reader', invited_by` (a name only), `book {id,title,authors,cover_url}`, `weeks [{idx,label,to_percent,starts_on,ends_on}]`, `members [{id,username,display_name,avatar_url,status,role,percent,rated,rating}]`. `percent` is null unless both have joined (0 when they haven't begun) and for who keeps the book private. People blocked either way are left out of `members`, and blocking ends nothing else: both stay in the read.

`start_buddy_read(p_book,p_friends,p_starts_on,p_ends_on)` gives the id (`buddy_read_alone`, `buddy_read_dates` when it ends before it starts or more than 366 days later, `buddy_read_limit` at ten, `buddy_read_full` at twenty in all, all `P0001`; `not_friends` 42501) and is all or nothing. `invite_to_buddy_read(p_id,p_friends)` by anyone who joined; inviting somebody twice changes nothing; somebody a host took out stays out **without a word**. `answer_buddy_read(p_id,p_join)` only while invited (`no invitation`). `leave_buddy_read(p_id)`: a host's place goes to a co-host, else to who joined first; it ends when nobody is left. `set_buddy_read_schedule(p_id,p_starts_on,p_ends_on,p_weeks)` by hosts and co-hosts (`not_host`): both dates with weeks, weeks in order, inside the dates, labels of 1 to 80 characters without blanks around them, at most 52, percents never going back (`buddy_schedule_invalid`). `set_buddy_cohost(p_id,p_user,p_cohost)` for who joined and isn't the host. `remove_from_buddy_read(p_id,p_user)` for who joined or is invited and isn't the host or you.

A buddy's review of the book waits until you finish too: `book_review_cards` says so by itself (`waits`), and Android shows that since part 2.

## Review Focus

1. The answer to "Start the buddy read", to Join or to Leave gets lost: no second buddy read, and the page says what's so. (Tasks 3, 4, 6)
2. A host takes you out, or the last one leaves, or you're made a co-host or lose that, while its page, its menu or the schedule sheet is open. (Tasks 3, 6, 7)
3. Somebody in it is blocked while it's on the screen, or invited you: gone from every row, line and name. (Task 3)
4. Twenty readers with long names and 52 weeks, at 320 dp and double text, and with TalkBack; a schedule whose dates change under its weeks; a phone that turns while week 7 is being renamed. (Tasks 6, 7, 8)
5. You have the book in another edition, privately, or not at all: "Log progress" opens your copy, and "Start reading" never makes a second one. (Task 6)

---

### Task 1: Weeks and words

**Files:** create `src/domain/shared-cases-buddy-reads.ts` (and its line in `shared-cases.ts`), `R/BuddySchedule.kt`, `R/BuddyReads.kt`, `RT/{BuddyScheduleTest,BuddyReadsTest}.kt`; modify `src/domain/shared-cases-friend-notes.ts` (`note-row` with buddy reads, `note-errors` with every message), `R/FriendNotes.kt`, `RT/FriendNotesTest.kt`, and who calls `FriendNotes.value`; case files by `npm run -s cases`.

**Interfaces — Produces:**
- `@Serializable data class BuddyWeek(val label: String, @SerialName("to_percent") val toPercent: Double, @SerialName("starts_on") val starts: String, @SerialName("ends_on") val ends: String)`; `data class ScheduleChapter(val title: String, val endPercent: Double)`; `enum class WeekStanding { Done, Now, Behind, Later }`.
- `object BuddySchedule { const val MOST_WEEKS = 52; const val LONGEST_LABEL = 80; const val LONGEST_DAYS = 366; fun count(starts: String, ends: String): Int; fun range(first: String, last: String): String; fun split(starts, ends, chapters: List<ScheduleChapter> = emptyList(), pages: Int? = null): List<BuddyWeek>; fun now(weeks: List<BuddyWeek>, today: String): Int?; fun dates(starts: String?, ends: String?): String?; fun standing(week: BuddyWeek, mine: Double?, today: String): WeekStanding }`.
- `enum class BuddyRole(val key: String, val label: String?) { Host("host","Host"), CoHost("cohost","Co-host"), Reader("reader",null); companion { of(key: String?): BuddyRole } }`; `data class BuddyMember(val person: Person, val joined: Boolean, val role: BuddyRole, val percent: Double?, val rated: Boolean, val rating: Int?)`; `data class BuddyRead(val id: String, val ended: Boolean, val starts: String?, val ends: String?, val joined: Boolean, val role: BuddyRole, val invitedBy: String?, val book: SpaceBook, val weeks: List<BuddyWeek>, val members: List<BuddyMember>) { val hosting: Boolean }`.
- `object BuddyReads { const val MOST = 20; fun with(read, me: String): String; fun week(read, today: String): String?; fun standings(read): List<BuddyMember>; fun standing(member): String }`; `FriendNotes.value(waiting, reads, received, sent)`; `FriendNotes.says` knows the nine messages of buddy reads.

- [ ] Cases from `weekCount`, `chapterRangeLabel`, `splitIntoWeeks`, `currentWeekIndex`, `datesLine`, `weekStatus`, `buddySummary`, `buddyWeekLine`, `buddyStandings`, `friendsRowValue`, `friendNoteError`: the website's own test cases, plus one day, 366 days, a year over a leap day, ends before starts; 0, 1, as many as weeks and 200 chapters with and without numbers, labels past 80 letters; 1 to 7 pages for many weeks; places on and next to a week's; nobody, one, two and five others; an invitation with and without a name; equal places; each message and one unknown. Kotlin replays them: FAIL, implement, PASS. `note-row`'s own test about "Recommend or leave a note" goes: the website's words are right now.
- [ ] Own tests from the iPhone's: `standing` "Invited", "Not started", "40%", "Finished", "Finished · 4.5★"; `hosting` only when joined, not ended, host or co-host.
- [ ] `:rules:test`, `npx vitest run --project unit src/domain`; commit.

### Task 2: From and to the database

**Files:** create `A/data/{BuddyReadsBackend,SupabaseBuddyReads}.kt`, `T/data/SupabaseBuddyReadsTest.kt`, `T/friends/Buddies.kt` (`FakeBackend.withBuddies()`); modify `A/data/{Backend,SupabaseBackend}.kt`, `T/data/FakeBackend.kt`.

**Interfaces — Produces:** `interface BuddyReadsBackend { suspend fun buddyReads(): List<BuddyRead>; suspend fun buddyRead(id: String): BuddyRead?; suspend fun startBuddyRead(bookId: String, friends: List<String>, starts: String?, ends: String?): String; suspend fun inviteToBuddyRead(id: String, friends: List<String>); suspend fun answerBuddyRead(id: String, join: Boolean); suspend fun leaveBuddyRead(id: String); suspend fun setBuddySchedule(id: String, starts: String?, ends: String?, weeks: List<BuddyWeek>); suspend fun setBuddyCohost(id: String, userId: String, cohost: Boolean); suspend fun removeFromBuddyRead(id: String, userId: String); suspend fun schedulePages(bookId: String): Int? }`. Every refusal comes with `forReader` from `FriendNotes.says`. Fake: `buddyReads: List<BuddyRead>` (yours), questions named like the functions, refusing like the database.

- [ ] Tests with `PretendService`: what's read, a broken one left out alone, an unknown role is a reader, a member of another status is left out, days cut to ten letters; null is null; the exact arguments of each change, nulls for cleared dates sent as nulls, weeks without an `idx`; each refusal's words; `schedulePages` null for none and for 0. FAIL, implement, PASS. Commit.

### Task 3: What's known, and changing it

**Files:** create `A/friends/BuddyStore.kt`, `T/friends/BuddyStoreTest.kt`.

**Interfaces — Produces:**
- `data class KnownBuddies(val reads: List<BuddyRead>? = null, val old: Old? = null)`; `data class KnownBuddyRead(val read: BuddyRead? = null, val old: Old? = null, val closed: Boolean = false)`.
- `class BuddyStore(backend: BuddyReadsBackend, friends: FriendStore, me: String, val notes: Notes, moves: Flow<Unit>, now) : ViewModel` with `mine: StateFlow<KnownBuddies>`, `opened: StateFlow<Map<String, KnownBuddyRead>>`, `suspend fun load(force)`, `suspend fun open(id)`, `suspend fun start(bookId, friends: List<Person>, starts, ends, started: (String) -> Unit): Outcome`, `invite(id, people: List<Person>)`, `answer(id, join)`, `leave(id)`, `schedule(id, starts, ends, weeks)`, `cohost(id, userId, on)`, `remove(id, userId)`, each an `Outcome`.

- [ ] Loads as in `NotesStore`: what came stays and is marked old, 10 s, one at a time, asked again when your books change and something is known. `open` that finds nothing closes it and takes it out of `mine`; failing doesn't. Blocked people are out of the members of all of it, an `invitedBy` shows only while that name is among those who are still seen in it, and an invitation in which nobody who joined is left to see isn't shown. FAIL, implement, PASS.
- [ ] Changes: one at a time per read, asked again after each; a failed or lost answer looks at the read and is done when it's so already (joined; gone; co-host or not; not a member; the same dates and weeks), else says the database's words, or "That didn't go through. Try again.", offline says so. Starting looks for a new one of the same book that you host with exactly those friends and dates, also at the next try of the same. An invited friend who still isn't in it afterwards is named: "Leo can't be invited to this one.", else "Invited 2 friends." FAIL, implement, PASS. Bend five rules, see the right tests fail, put them back. Commit.

### Task 4: Starting one

**Files:** modify `A/friends/ShareWithFriendsSheet.kt`, `T/friends/ShareWithFriendsSheetTest.kt`, `A/shell/MainScreen.kt`, `A/shell/Places.kt` (`BuddyReadKey(id)`, `Screen.BuddyRead`), `T/shell/PlacesTest.kt`; create `A/friends/FriendTicks.kt` (the list of friends to tick, with a most), `A/friends/ReadDays.kt` (`Start` and `Finish by` with their calendars), its tests in the sheets'.

**Interfaces — Produces:** `SharedBook(id, title, start, with: List<Person>? = null)`: with them it's "Leave a note" to these alone; `ShareWithFriendsSheet(book, store, buddies: BuddyStore, friends, find, started: (String) -> Unit, today: () -> String, close)`; `FriendTicks(all, ticked, enabled, most: Int? = null, tick)`; `@Serializable data class ReadSpan(val starts: String, val ends: String)` with `startingOn(day)`, `endingOn(day)` and `ReadDays(span, pick)`.

- [ ] The third way "Buddy read" with its hint, friends to tick up to 19 and then "That's a full buddy read. For a bigger group, start a club in Social." with the others dimmed; more than 19 ticked before says so and can't start; no note and no place; "Add dates" opens Start (today) and Finish by (27 days on), which never ends before it starts nor lasts over 366 days: a start past the end takes the end along. "Start the buddy read" closes the sheet and opens its page; left meanwhile it opens nothing and what went wrong is said by the note. The words for who has no friends mention reading together again. FAIL, implement, PASS.
- [ ] With `with`: title "Leave a note", only those people, no ways. FAIL, PASS. 320 dp at double text. Commit.

### Task 5: Where they wait for you

**Files:** create `A/friends/BuddyRow.kt`, `T/friends/BuddyRowTest.kt`; modify `A/friends/{ForYou,FriendsPart}.kt`, `A/social/SocialPage.kt`, `A/book/{FriendsRow,PeopleCard,BookPage}.kt`, `T/friends/ForYouTest.kt`, `T/book/{Crowd,FriendsRowTest}.kt`, `T/social/SocialPageTest.kt`, `A/shell/MainScreen.kt`.

**Interfaces — Produces:** `@Composable internal fun BuddyRow(read: BuddyRead, me: String, named: Boolean, labelled: Boolean, today: String, busy: Boolean, answer: (join: Boolean) -> Unit, open: () -> Unit)`.

- [ ] In "For you" after the requests: cover, title, "Buddy read · With Ana and Leo · you're at 41% · This week: Chapters 6–10", it leads to its page; an invitation says "Ana Reyes invited you" and has Join and Decline. In the book's "Friends" row first, as "Buddy read" without the cover; the row's value is "Buddy read" after waiting notes. Joining keeps it there, declining takes it away. One line says what couldn't be asked: notes, buddy reads or both. FAIL, implement, PASS. Commit.

### Task 6: Its page

**Files:** create `A/friends/{BuddyPage,BuddyStandings,InviteBuddiesSheet}.kt`, `T/friends/BuddyPageTest.kt`; modify `A/shell/MainScreen.kt`, `T/shell/MainScreenTest.kt`.

**Interfaces — Produces:** `@Composable fun BuddyPage(id: String, buddies: BuddyStore, notes: NotesStore, friends: FriendStore, shelf: ShelfModel, adding: Adding, me: String, covers: Boolean, doors: PeopleDoors, share: (SharedBook) -> Unit, now: () -> Instant, back: () -> Unit)`.

- [ ] Heading: the cover (opens the book, holds its menu), "Buddy read", the title, who with, the dates. Invited: "You're invited" with its words, Join and Decline; declining closes the page. "Where everyone is": furthest first, each with their role, place and bar, who leads to their page; "Their rating shows when you finish."; "Log progress" on your copy, in any edition, or the line about adding it and "Start reading". FAIL, implement, PASS.
- [ ] Hosts: ⋯ on everyone but themselves and the host: "Make co-host"/"Remove as co-host" for who joined, "Take out of this buddy read"/"Cancel invitation" which ask first ("They can't be invited back to this one."). Losing the role takes the menus away. FAIL, PASS.
- [ ] "Notes along the way": waiting, received and sent spot notes of this book between its people, and "Leave a note" while somebody else has joined, to them, from where you are. "Invite more friends": a sheet with those who aren't in it, as many as there's room; "All your friends are already here."; full at 20 says to start a club. "Leave this buddy read" asks ("Your buddies stop seeing your progress in this book here.") and closes the page. FAIL, PASS.
- [ ] Not open to you, couldn't be asked, old, and closed while you look, each said as it is. Coming back asks again. FAIL, PASS. Bend five rules. Commit.

### Task 7: The schedule

**Files:** create `A/friends/{ScheduleCard,ScheduleSheet}.kt`, `T/friends/ScheduleTest.kt`; modify `A/friends/BuddyPage.kt`.

**Interfaces — Consumes:** `BuddySchedule.split`, `BuddyStore.schedule`, `ReadDays`, `backend.chapters(bookId)`, `schedulePages`. **Produces:** `ScheduleSheet(read, source: suspend () -> ScheduleSource, store, today, close)`, `data class ScheduleSource(val chapters: List<ScheduleChapter>, val pages: Int?)`.

- [ ] The card shows for hosts always, for others once there are dates or weeks: each week's days, what it covers, and "Done", "This week" or "Catch up"; the one that's on is strong and is what TalkBack calls current; without weeks the iPhone's three sentences. Hosts: "Add a schedule"/"Change the schedule". FAIL, implement, PASS.
- [ ] The sheet: the days, how it will be split ("4 weeks, split by chapter."), "Split it into weeks"/"Split it again", each week's words to change (80 at most, never empty, kept when the phone turns), "The dates changed. Split it again to fit them, or save the dates without weeks." which then saves none, and "Clear the schedule", which asks. Chapters that couldn't be asked say so with "Try again" and never pass for a book without any. ✕ asks when something changed. The reminder line says where it comes for now: bookworms.live and the iPhone app. FAIL, implement, PASS. Bend four rules. Commit.

### Task 8: Proof on a phone, pictures, and the list

**Files:** create `android/phone/src/main/kotlin/live/bookworms/phone/BuddyReadPathTest.kt`, `T/friends/BuddyPictures.kt`; modify `android/phone/reader.mjs`, `android/README.md`, `.github/workflows/android.yml`, `src/domain/app-features.ts` (`buddy-reads` gets `android: true`).

- [ ] On the phone: two friends and a stranger. One starts a buddy read with dates from the book, splits it into weeks; the other sees the invitation on Social, joins, sees the place and the week, leaves a note; the host makes them co-host and takes that back; the stranger's own questions are refused by the real rules: reading it, joining it, its weeks, inviting to it; a reader may not set the schedule. Leaving takes it off Social.
- [ ] Pictures: the sheet's third way, the page as host, as invited and as reader, the schedule sheet, Social's card, in the usual sizes; looked at each, at 320 dp double text too. Every older picture that changed is explained.
- [ ] The whole Android check, `vitest --project unit`, `tsc`, eslint. Commit.

## After the tasks

A fresh reviewer goes over the whole branch; Critical and Important get fixed test-first in one pass. Then the pull request, which merges by itself.

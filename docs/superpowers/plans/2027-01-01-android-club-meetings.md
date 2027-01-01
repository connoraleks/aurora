# Android clubs, fifth piece: meetings Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android a club meets: admins schedule, change and call off a meeting, everyone sees when and where and who's coming, says whether they come, and puts it in their phone's calendar.

**Architecture:** What's asked and changed is its own interface, `MeetingsBackend`. What's coming belongs to the club, so `ClubModel` asks and keeps it with the rest of the club's page, and it goes with it when you're out. One `MeetingsModel` per club, of the account, lays your answers over that, and holds what the club page doesn't need: the past ones, and one opened by itself. The calendar is Android's own "new event" page, filled in, so there's no permission.

**Tech Stack:** Kotlin, Compose (Material's `TimePicker`), supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 4). The iPhone's: `ios/Aurora/Clubs/{MeetingsViews,ClubView,ClubMenu,VoteAndPollsViews}.swift`, `ios/Aurora/Services/{SocialAPI,BookPageAPI}.swift`, `ios/Aurora/Shelf/BookPageSections.swift`, `ios/Aurora/Domain/{BookPage,ClubHub}.swift`; `src/domain/{meetings,stats}.ts`, `src/app/(app)/clubs/[clubId]/meetings`; `supabase/migrations/20261208000500_meetings_discussion.sql` and the meeting triggers in `20270125000300_notification_limits.sql`, `20270325000400_meeting_lines_and_goal_year.sql`.

This is 4e, the last piece of part 4, on top of `2027-01-01-android-club-discussion.md` (4d).

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- What you may see is the database's answer each time, and who may change a meeting is its to say. Nothing looks saved until it said yes, but for your own answer, which is visibly put back after a no. Double taps do nothing. After a lost answer look before repeating: a club is told about a meeting only once.
- Times are shown in the phone's own time zone, with its name, and in the club's too where that's another time.
- No permission for the calendar. Only an `https://` link is opened.
- A back arrow when going back, ✕ when a sheet closes. What was typed asks before it's thrown away. What a hold does, the ⋯ does too.
- Nothing about a meeting in a log, a crash report or the usage stats beyond the screen's name ("Club meetings").
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts`, `app-features.ts` and the What's new tests.

## Review Focus

1. A lost answer to Save on a new meeting: there's one meeting, the members are told once, and what you typed stays until it's known. (Tasks 2, 3, 5)
2. Time zones: the phone in another zone than the club, a zone that changed with daylight saving between now and the meeting, a time that doesn't exist that day, an admin elsewhere who only changes the notes. The moment never moves by itself. (Tasks 1, 5)
3. Called off or changed by another admin while you read, answer or edit it; you lose the club or stop being an admin meanwhile. (Tasks 3, 4, 5)
4. Your answer tapped fast, twice, offline, failing, on two pages at once: what shows at the end is what's saved, and the numbers count you once. (Task 3)
5. Bare and odd meetings: no place, link, book, notes or end; a 45-minute one made on the website; a link that isn't https; someone who answered and left; long titles and notes at the largest text. (Tasks 2, 4, 5)

---

### Task 1: The rules, from the website

**Files:** modify `src/domain/shared-cases-clubs.ts`, `R/{MeetingTimes,Estimates}.kt`, `RT/` tests of both; create `R/Meetings.kt`, `shared/cases/{meeting-by-then,meeting-answers}.json`.

**Interfaces (produces):**
- `enum class Coming(key, label) { Going, Maybe, No }`: `going` "Going", `maybe` "Maybe", `not_going` "Can't make it".
- `object Meetings`: `summary(answers: List<Coming>): String` ("3 going · 1 maybe", "No RSVPs yet"); `LENGTHS = [30, 60, 90, 120, 180]`, `USUAL = 90`, `length(minutes)` ("30 min", "1 hour", "1½ hours", "2 hours", "45 min", "1 h 45 min"); `videoProblem(link): String?` ("Video links must start with https://"); `end(at, ends)`.
- `MeetingTimes.day(at, zone)` ("Sat, Dec 19"), `short(at, zone)` ("Jan 4"), `clubTime(at, club, mine): String?` (null when both clocks say the same then).
- `Estimates.byThen(estimate, percent, today, day): String?` ("you'll be about 63% in", "you'll have finished by then", null without a pace).

- [ ] **Step 1:** Cases from `projectedPercent` (no pace, today, a day that has passed, over 100, halves) and `rsvpCounts` (none, only "can't", one of each, several). `npm run -s cases`. **Step 2:** Replay, and write by hand what only the apps have: the two clocks in summer and winter, a zone this phone doesn't know, lengths, links with spaces and `http`. Expected: doesn't compile. **Step 3:** Write them. Expected: PASS. Commit.

### Task 2: Asking the database

**Files:** create `A/data/{MeetingsBackend,SupabaseMeetings}.kt`, `T/data/SupabaseMeetingsTest.kt`, `T/clubs/Meets.kt` (meetings to test with); modify `A/data/{Backend,SupabaseBackend,ClubCareBackend,SupabaseClubCare}.kt`, `T/data/FakeBackend.kt`; throwaway `supabase/tests/zz-meetings.test.ts`.

**Interfaces (produces):**
```kotlin
data class Answer(val userId: String, val coming: Coming, val person: Person?)
data class Meeting(id, clubId, title, at: String, ends: String?, zone: String, place: String?, video: String?, notes: String?, clubBookId: String?, book: SpaceBook?, answers: List<Answer>)
data class MeetingPlan(title, at: Instant, ends: Instant, zone: String, place: String?, video: String?, notes: String?, clubBookId: String?)
data class BookMeeting(id, clubBookId, at)
interface MeetingsBackend {
    suspend fun comingMeetings(clubId: String): List<Meeting>      // soonest first, from six hours ago on
    suspend fun pastMeetings(clubId: String): List<Meeting>        // the last 20, the latest first
    suspend fun meeting(id: String): Meeting?
    suspend fun meetingsAbout(clubBookIds: List<String>): List<BookMeeting>
    suspend fun answerMeeting(id: String, coming: Coming?)         // null takes it back
    suspend fun scheduleMeeting(clubId: String, plan: MeetingPlan)
    suspend fun changeMeeting(clubId: String, id: String, plan: MeetingPlan)
    suspend fun callOffMeeting(clubId: String, id: String)
    suspend fun reportMeeting(id: String, reason: ReportReason, details: String?)
}
```
`ClubReport.meetingId: String?` for a report about one.

- [ ] **Step 1:** Tests of what's asked and read: nothing left out of a change, empty ones as null; an answer this version doesn't know is left out, and the meeting stays. Expected: don't compile. **Step 2:** Build. Expected: PASS.
- [ ] **Step 3:** Against the real rules with an owner, an admin, a member, a stranger and somebody who left: every question and change; a book of another club, a zone nobody knows, an end before the start; which refuse with an error and which with no row. Note it in the ledger. **Step 4:** Commit (without the throwaway).

### Task 3: The model

**Files:** create `A/clubs/MeetingsModel.kt`, `T/clubs/MeetingsModelTest.kt`; modify `A/clubs/ClubModel.kt` (`KnownClub.meetings: List<Meeting>?`, in its copy), `A/friends/` (`Taps<K, V>`, `Tapped<V>`: more than on and off), `A/shell/MainScreen.kt`.

**Interfaces (produces):** `MeetingsModel(backend, club: ClubModel, clubs: ClubStore, clubId, me, notes)` with `page: StateFlow<KnownMeetings>`; `KnownMeetings(coming: List<Meeting>?, past: List<Meeting>?, opened: Map<String, Meeting?>, old: Old?)`, `find(id): Meeting?`, `isGone(id)`, `suspend load()`, `suspend open(id)`, `answer(meeting, coming?)`, `suspend save(id: String?, plan): Outcome`, `callOff(id): Outcome`, `report(id, reason, details): Outcome`.

Behavior: what's coming is asked with the club and kept with it; the page isn't out of date for not knowing who said what since. Your answer shows at once and counts; of several the last is saved; after a no it goes back with "Couldn't save your answer. Try again.". A change reloads the club and your clubs' cards. Scheduling goes through `SaidOnce`. A zone the database doesn't know is saved as UTC. After a no the club is asked: who isn't an admin anymore reads "Only club admins can schedule meetings." or "… change meetings.", and one that's gone "That meeting was called off.".

- [ ] **Step 1:** Tests: Review Focus 1, 3, 4; kept and shown offline; gone with the club. Expected: FAIL. **Step 2:** Build. Expected: PASS. Bend four rules, put them back. Commit.

### Task 4: The pages

**Files:** create `A/clubs/{MeetingsPage,MeetingPage,MeetingParts}.kt`, `T/clubs/{OnMeetings,MeetingsPageTest}.kt`; modify `A/shell/{Places,MainScreen}.kt` (`ClubMeetingsKey(clubId)` screen `ClubMeetings`, `MeetingKey(clubId, meetingId)`), `A/clubs/ClubCard.kt` (`ClubDoors.meetings(clubId)`, `meeting(clubId, meetingId)`), `A/design/Links.kt` (`Context.addToCalendar(...)`), drawables for the place, the call and the calendar.

`MeetingSummary`, `Coming` buttons (side by side, or under one another when they don't fit; the picked one says so), "Upcoming" with its empty words, "Past"; a meeting from top to bottom as `MeetingDetailView.content`, people by answer and each leads to theirs; "Meeting options": Add to calendar, Edit and Delete meeting for admins, Report for others. "Meeting not found", "It may have been canceled.". One column of 720 dp, in the club's color.

- [ ] **Step 1:** Tests: each of these by role; the calendar's title, start, end, place, notes and link, with and without an end, and no calendar on the phone; loading, offline, failed, gone; 48 dp; double-size text on a small phone. Expected: FAIL. **Step 2:** Build. Expected: PASS. Commit.

### Task 5: Scheduling

**Files:** create `A/clubs/MeetingSheet.kt`, `A/design/PickTime.kt`, `T/clubs/MeetingSheetTest.kt`; modify both pages.

Title, day and time, Length, "Where (optional)", "Video link, https://… (optional)", Book (None or the club's, with the meeting's own also when that's finished), Notes. New: "Book club", next week at 7 PM, 1½ hours, the book the club reads. Changing: the meeting's own, its zone stays, and its length too when it isn't one of the five. A line says the club's time when that's another. Too long is said, not cut.

- [ ] **Step 1:** Tests: what goes up for each; Review Focus 1, 2, 3, 5; the phone turned and the app closed while writing; ✕ and Back with something changed. Expected: FAIL. **Step 2:** Build. Expected: PASS. Commit.

### Task 6: The ways there

**Files:** modify `A/clubs/{ClubPage,ClubCard,ClubReportsPage}.kt`, `A/book/{ClubsOnBook,PeopleRows,PeopleCard,BookPage}.kt`; tests beside each.

The club's page: "Next meeting" with your answer under the club's numbers when there is one, and a "Meetings" row under "Books" ("Jan 7" where the meeting is, or "None yet"). "Next meeting" in the menu of a club's card. "Open meeting" on a report. On a book's page "Meets Sat, Dec 19 · you'll be about 63% in", the pace only with the soonest of all your clubs', and "Meeting" beside "Discussion".

- [ ] **Step 1:** Tests: each door and its words; two clubs that meet about one book; no pace, finished, want to read; a meeting that couldn't be asked. Expected: FAIL. **Step 2:** Build. Expected: PASS. Commit.

### Task 7: The phone, pictures, and papers

**Files:** create `android/phone/src/main/kotlin/live/bookworms/phone/MeetingsPathTest.kt`, `T/clubs/MeetingPictures.kt` and its pictures; modify `android/phone/reader.mjs`, `src/domain/app-features.ts` (`club-page`, `club-meetings`, `club-report`), `A/news` and `src/domain/whats-new-android.test.ts` ("clubs" off the list), `docs/architecture.md`, `android/README.md`.

- [ ] **Step 1:** On the phone: one schedules it; the other says they're going; it's moved, and both see where; it's called off and is gone for both; a stranger is handed nothing. **Step 2:** Pictures beside the iPhone's `club-meeting`; fix what differs. **Step 3:** Part 4 on both apps, screen by screen: write down what differs and settle it. **Step 4:** Everything once: the full Android check, the website's unit tests, types and lint. Expected: all pass. Commit.

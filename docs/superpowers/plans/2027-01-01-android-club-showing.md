# Android clubs, eleventh piece: showing what it votes on Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android whoever may shares what a club is voting on, or has up next, as a picture with a link, and who opens that link sees the books before joining and lands on the vote.

**Architecture:** One rule reads what the database says a club shows, and one small view model per club asks it for the Vote page and the Books page and makes the link. The picture is one more `Moment` of the picture sheet, with the plain link under it. The join sheet shows the books of such a link; a book opened from there waits over the invite, which comes back with Back. Who may share is one more club switch.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 5, `club-showing`). The iPhone's: `ios/Aurora/Domain/ClubShowing.swift`, `ios/Aurora/Clubs/{ClubShowingViews,VoteAndPollsViews,ClubBooksView,ClubSettingsView,ClubsView}.swift`. The website's words: `src/domain/club-showing.ts`.

This is 5f, the last piece of part 5 but for the month's quests, which come with the league in part 6.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- Nothing looks saved until the database said yes. Double taps do nothing.
- What the link and the picture show names no member, says nothing of who suggested what, and nothing of how the vote goes. The app doesn't work that out: it shows what the database sends.
- Nothing in a link is trusted: the code is checked for its shape, a stage this app doesn't know reads as an ordinary invite, and a book that can't be read is left out.
- What a club shows is asked each time and never kept on the phone.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.

## Facts about the database

`club_showing(p_club)`: null for who isn't in it; else `{stage: nominating|voting|up_next, title, total, books: [{id, title, authors, cover_url, page_count, subjects, comic_kind}], can_share}`, twelve books at most. `share_club_link(p_club)` answers with the code: your last one while it has two weeks left, else a new one for 30 days and 100 people, so asking twice is harmless; 42501 `club_share_not_allowed` for who may not. `preview_club_invite(p_code)` has `showing` for such a link and null for others. `clubs.members_share` (off at first) lets members share; only who runs the club can change it, and switching it off stops the links members shared. `POST /api/v1/share-card` with `{"kind": "club_showing", "clubId"}` draws the picture for who may share.

## Review Focus

1. You may no longer share, the round moved on, or you left the club, while the page is open, while the link is being made, or with the picture open. (Tasks 2, 3)
2. The phone turns, or you go to another page, while the link is being made: one picture opens, on the page you asked from, and never later over something else. (Task 3)
3. A link for a vote that closed or opened since: the preview was a moment old when you joined. A club you're in already. A link an older or newer service answers with something this app doesn't know. (Tasks 1, 2, 4)
4. Books opened from the invite, two after each other, with the phone turned or the app closed by Android meanwhile, and a second link followed while a book is open. (Task 4)
5. Thirty books up for vote with twelve sent, titles of 200 characters, no covers, and the largest text at 320 dp on the join sheet, and both buttons beside "Up next". (Tasks 3, 4, 5)

---

### Task 1: What a club shows

**Files:** create `R/ClubShowing.kt`, `RT/ClubShowingTest.kt`, `src/domain/shared-cases-club-showing.ts` (and its line in `shared-cases.ts`); modify `R/SharePictures.kt`, `RT/SharePicturesTest.kt`, `src/domain/shared-cases-pictures.ts`; case files by `npm run -s cases`.

**Interfaces — Produces:**
- `enum class ClubStage(key) { Nominating, Voting, UpNext }`; `data class ShownBook(val book: SpaceBook, val facts: String)`.
- `data class ClubShowing(val stage: ClubStage, val round: String?, val total: Int, val books: List<ShownBook>, val canShare: Boolean = false)` with `shares(onVote: Boolean): Boolean`, `heading(club: String)`, `line`, `join`, `open`, `rest: String?`, `toVote: Boolean`, and `companion { of(stored: JsonElement?): ClubShowing? }`.
- `object ClubShare` with the words `BUTTON`, `LINK_PROMPT`, `LINK`, `PROBLEM`, `NOT_ALLOWED`.
- `Moment.ClubShowing(clubId, club, upNext: Boolean, code)`, `kind` `club_showing`, `link` `<website>/join/<code>`.

- [ ] Cases from the website: every stage with no, one, four and thirteen books, with and without a round's name; books without pages, without a genre, a comic, one without an id, one that's text; `total` smaller than the books, missing, text; an unknown stage, null, a list; for each: what's read, `heading`, `line`, `join`, `open`, `rest`, `showingPath`, and `sharesOn` for both places with and without `can_share`. The file name of `The Night Owls` and `百` and both alts and the note from `shared-cases-pictures.ts`. Kotlin replays them: FAIL (no such class), implement, PASS.
- [ ] Link of the moment is `https://bookworms.live/join/ABCDE-23456`'s form as `WebLinks.join` makes it, and `InviteCodes.extract` reads the code back out of it. FAIL, PASS.
- [ ] `:rules:test`, `npx vitest run --project unit src/domain`; commit.

### Task 2: From and to the database, and who may

**Files:** modify `A/data/{ClubsBackend,SupabaseClubs,ClubCareBackend,SupabaseClubCare,SupabasePictures}.kt`, `T/data/{FakeBackend,SupabaseClubsTest,SupabaseClubCareTest,SupabasePicturesTest}.kt`, `A/clubs/{ClubSwitches,ClubSettingsPage}.kt`, `T/clubs/{ClubCareTest,ClubSettingsTest}.kt`; create `T/clubs/Shows.kt` (`FakeBackend.withShowing(...)`).

**Interfaces — Produces:**
- `ClubsBackend.clubShowing(clubId): ClubShowing?`, `ClubsBackend.shareClubLink(clubId): String`, `InvitePreview.showing: ClubShowing? = null`.
- `ClubSwitch.Sharing` (column `members_share`).

- [ ] `SupabaseClubsTest`: what's asked and read for a member, null outside; the preview with `showing`, with null and with nonsense in it, which still previews the club; the code from `share_club_link`. FAIL, PASS.
- [ ] The switch: read and saved alone; "Sharing" / "Let every member share" with the iPhone's note, between the chat and the superlatives; a refusal says "Couldn't save. Only the owner and admins can change this." and puts it back; the card for when none could be asked is "Chat, sharing and superlatives". FAIL, PASS.
- [ ] `SupabasePicturesTest`: `{"kind":"club_showing","clubId":"c1","shape":"square","theme":"night"}`, without `tz`. FAIL, PASS. Commit.

### Task 3: Share, on the vote and on Up next

**Files:** create `A/clubs/ShowingClub.kt`, `T/clubs/ShowingClubTest.kt`; modify `A/clubs/{VotePage,VoteSteps,ClubBooksPage}.kt`, `A/shell/MainScreen.kt`, `A/share/SharePicture.kt` when it needs to, `T/clubs/{OnVote,ClubBooksPageTest}.kt`.

**Interfaces — Produces:**
- `class ShowingModel(backend: Backend, club: ClubModel, clubId: String) : ViewModel()` with `showing: StateFlow<ClubShowing?>`, `suspend fun load()`, `suspend fun share(club: Club, upNext: Boolean): Made` (`Made.Picture(moment)`, `Made.Failed(words)`).
- `ClubShare(model, club, onVote)`: the small pill "Share" with the share icon, working while the link is made; the page holds the picture and the trouble (`rememberSharing(name)`).

- [ ] The model: nothing while it couldn't be asked, and what was known stays when a later ask fails; gone with the club; a late answer doesn't undo a newer one; refused: `NOT_ALLOWED`, and it's asked again so the button goes; offline: "You're offline. Check your connection and try again."; anything else `PROBLEM`. FAIL, PASS.
- [ ] The Vote page: the pill on the open round's card for who may, not while looking back at an earlier step, not for a member while the switch is off, not with no books, not once the round is over; it's asked again when the round or its books change. A tap opens "Share as picture" with the note, and under it "Or send only the link." and "Share the link" with the join link. Two taps ask once. The link that comes after you left the page opens nothing. Turned while asking and while open. FAIL, PASS.
- [ ] The Books page: the pill beside "Up next" while no round is open, before "Add a book" for who runs it, and alone for a member who may. FAIL, PASS. Commit.

### Task 4: The link, opened

**Files:** modify `A/clubs/JoinClub.kt`, `A/shell/{Places,MainScreen}.kt`, `T/clubs/JoinClubTest.kt`, `T/shell/{PlacesTest,MainScreenTest}.kt`; create `A/clubs/ShownBooks.kt`.

**Interfaces — Produces:**
- `JoinClubSheet(backend, store, notes, from, open: (clubId: String, toVote: Boolean) -> Unit, book: (code: String, bookId: String) -> Unit, close)`.
- `Places.peek(code: String, page: OpenedPage)`; `Places.joining` is null while that page is open, and has the code again once it's gone.

- [ ] The sheet: heading, line and each book with its cover, title, authors and facts, a line between, "1 more book once you join."; the button says "Join and vote", "Join and suggest a book", "Join and read along", or for a member "Go to the vote", "Suggest a book", "Open club"; an ordinary invite is as it was. FAIL, PASS.
- [ ] Joining opens the club, and its vote over it while a round was open. FAIL, PASS.
- [ ] A book opens its page; Back shows the invite as it was, also after the phone turned and after Android closed the app; a link followed meanwhile shows its own invite at once; signing out forgets it. FAIL, PASS. Commit.

### Task 5: Pictures, the phone's tests, what the lists say

**Files:** create `T/clubs/ShowingPictures.kt`, `android/phone/src/main/kotlin/live/bookworms/phone/ShowingPathTest.kt`; modify `android/phone/reader.mjs`, `.github/workflows/android.yml`, `src/domain/app-features.ts`, `android/README.md`, `docs/architecture.md`, recorded pictures.

- [ ] Pictures: the Vote page with the pill, Books with both buttons, the join sheet voting, suggesting and up next, the sharing switch; largest text, folded and wide. Look each over.
- [ ] On the phone, two made-up readers: one starts a vote with two books and shares it, the other follows the link, sees both books and no name, opens one and comes back, joins and is on the ballot; a member is refused a link while the switch is off and gets one once it's on; switched off, that link is dead.
- [ ] `club-showing` is called "Share what your club votes on or reads next, with a link, and how it rated a book" and gets `android: true`; `npx vitest run --project unit`, `tsc`, eslint; the full Android check. Commit.

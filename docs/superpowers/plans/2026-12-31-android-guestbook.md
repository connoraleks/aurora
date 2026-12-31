# Android guestbook Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android a friend signs somebody's guestbook, everybody who may see it reads it, and it can be tidied and reported, as on the iPhone.

**Architecture:** The notes are part of what `PersonModel` knows of a page, asked beside the reading (a friend with a closed library can still be signed). What a line of somebody's words looks like, and the box to write one, come out of `Replies.kt` so replies and notes share them; so does the rule that a lost answer is looked for before anything is sent twice. A menu item elsewhere opens a page at its guestbook through `Places`.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the shared cases.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 3, feature `guestbook`). The iPhone's is `GuestbookSection` in `ios/Aurora/Friends/ProfileSpaceViews.swift` and `FriendMenu.swift`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text; text grows with the phone; words are the iPhone app's in US English.
- What you may see is the database's answer each time. What isn't shared anymore goes from the screen and the kept copy. Whoever you blocked is off the page at once.
- Everything reachable by hold also has a visible button or menu. Back on a form with typed text asks first. Nothing looks saved until the database said yes. Double taps do nothing. After a lost answer reload before retry.
- Nothing about anybody else in a log, a crash report or the usage stats.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.
- No button for a later part: "Message" in the friend menu and the library card in the bookplate's hint wait.

## Review Focus

1. The answer to "Post note" gets lost and the reader taps again: one note, never two. (Task 3)
2. The friendship ends, or they block you, while the box has words in it: the box goes, nothing asks to keep words that can't be sent, and only your own notes stay. (Task 3, Task 4)
3. The notes can't be asked but the rest can: the page isn't blank, doesn't claim "No notes yet", and says it's out of date. (Task 3, Task 4)
4. The keyboard is open over a long page: the box and its button stay above it. (Task 4, Task 6)
5. "Sign guestbook" for somebody who hid the panel, or on a slow connection: the page opens anyway, and lands on the guestbook only once what's above it has come. (Task 5)

---

### Task 1: The rules, from the website

**Files:**
- Modify: `src/domain/shared-cases-page.ts` (case `guestbook`), `shared/cases/guestbook.json` (made by `npm run -s cases`)
- Create: `android/rules/src/main/kotlin/live/bookworms/rules/Guestbook.kt`
- Test: `android/rules/src/test/kotlin/live/bookworms/rules/ProfileSpaceTest.kt`

**Interfaces:**
- Produces: `object Guestbook { const val MOST = 280; fun title(firstName: String, yours: Boolean): String; fun error(said: String): String }`

- [ ] **Step 1:** Add the case: asks `{ first, yours, said }` for ("Ana", false), ("James", false), ("Ana", true), and said of `""`, `guestbook_rate_limit`, `new row violates row-level security policy for table "guestbook_entries"`; answers `{ most: GUESTBOOK_MAX, title: guestbookTitle(first, yours), error: guestbookError(said) }`. Run `npm run -s cases`; expected: `shared/cases/guestbook.json` appears.
- [ ] **Step 2:** Test `a guestbook's title, how long a note is, and what the database says against one` with `replay`. Run `:rules:test --tests '*ProfileSpaceTest*'`. Expected: doesn't compile, no `Guestbook`.
- [ ] **Step 3:** Write `Guestbook`. Run again. Expected: PASS. Run `npx vitest run --project unit src/domain`. Expected: PASS.
- [ ] **Step 4:** Commit.

### Task 2: The guestbook at the database

**Files:**
- Modify: `A/data/PeopleBackend.kt`, `A/data/SupabasePeople.kt`, `T/data/FakeBackend.kt`
- Test: `T/data/SupabasePeopleTest.kt`

**Interfaces:**
- Produces, in `PeopleBackend`:
  - `@Serializable data class GuestbookNote(val id: String, val body: String, val at: String, val author: Person? = null, val plate: Bookplate? = null)`
  - `suspend fun guestbook(userId: String): List<GuestbookNote>` newest first, 30 at most
  - `suspend fun signGuestbook(userId: String, words: String)` with `forReader` = `Guestbook.error(...)` on a refusal
  - `suspend fun removeNote(id: String)` fails with `BackendError.GONE` when nothing was taken down
  - `suspend fun reportNote(id: String, reason: ReportReason, details: String?)` subject `guestbook`
- In `FakeBackend`: `var guestbooks: Map<String, List<GuestbookNote>>`, `var refusesNotes: String?`; questions `guestbook <userId>`, `signGuestbook <userId> <words>`, `removeNote <id>`, `reportNote <id> <reason> <details>`; `service.after("signGuestbook")`, `after("removeNote")`. A signed note is by `ME`, in front.

- [ ] **Step 1:** Tests: `the notes on somebody's page, the newest first` (asked with `Reads.GUESTBOOK_COLUMNS`, `profile_id=eq.ana`, `order=created_at.desc`, `limit=30`; an author the database left out is null; a bookplate this app can't draw is null); `signing a guestbook, and why not` (body trimmed, only `profile_id` and `body` sent; a 403 with the policy's words gives `forReader` "Only friends can sign this guestbook."); `taking a note down, and one that's gone`; `reporting a note` (subject_type `guestbook`). Run. Expected: doesn't compile.
- [ ] **Step 2:** Implement, as `answer`/`removeReply`/`reportReply` in `SupabaseActivity.kt` do. Run. Expected: PASS.
- [ ] **Step 3:** Commit.

### Task 3: What a page knows of its guestbook

**Files:**
- Create: `A/friends/SaidOnce.kt`
- Modify: `A/friends/ActivityStore.kt` (uses it), `A/friends/PersonModel.kt`
- Test: `T/friends/PersonModelTest.kt`; `T/friends/ActivityStoreTest.kt` stays as it is and green

**Interfaces:**
- Produces: `internal class SaidOnce { suspend fun say(place: String, words: String, known: Set<String>, yours: suspend () -> Map<String, String>?, wrong: (BackendError) -> String, send: suspend () -> Unit): Outcome }`. `yours` is what you said there by now, words by id; null when that can't be asked.
- `KnownPerson.notes: List<GuestbookNote>?` (null: not known), `PageCopy.notes`.
- `PersonModel.sign(words: String): Outcome`, `removeNote(id: String): Outcome`, `reportNote(id: String, reason: ReportReason, details: String): Outcome`. The first two end after the notes were asked again.

- [ ] **Step 1:** Move the doubt out of `ActivityStore.answer` into `SaidOnce`. Run `ActivityStoreTest`. Expected: PASS, unchanged.
- [ ] **Step 2:** Tests in `PersonModelTest`:
  - `the notes come with the page, and are kept with it` (also in the copy; a copy from before notes still opens)
  - `a friend who keeps their library has a guestbook all the same`
  - `once they share nothing with you only your own notes stay, before anything else is asked`
  - `notes that can't be asked leave the rest, and the page says it's old` (known notes stay; never known: null)
  - `books that can't be asked leave the notes`
  - `a note goes up once, also when the answer gets lost` (`after("signGuestbook")` throws lost: Saved, one `signGuestbook`; with the asking lost too: `Failed(OFFLINE)`, and the second try sends nothing when it's there)
  - `what the database says against a note is said` ("You've left a lot of notes today. Try again tomorrow."; otherwise "Couldn't post that note. Try again.")
  - `a note is taken down, and one that's gone already is too` (failure: "Couldn't remove that note. Try again.")
  - `notes of whoever you blocked aren't on the page nor in the copy`
  Run. Expected: doesn't compile.
- [ ] **Step 3:** Implement. In `load`: after `someone` answered, the notes kept are all of them when `seesShelf` and it's the same person, else those by `userId`; then notes and reading are asked side by side, each failure on its own, the first of them sets `old`. `page` leaves out notes of whoever `store.lists` has blocked, and so does `keep`.
- [ ] **Step 4:** Run `PersonModelTest`, `ActivityStoreTest`, `ReviewModelTest`. Expected: PASS. Bend: no `known`, drop own-notes rule, let a failing guestbook throw; each turns a test red. Commit.

### Task 4: The guestbook on the page

**Files:**
- Create: `A/friends/SaidRow.kt` (row and box out of `Replies.kt`), `A/friends/GuestbookPart.kt`
- Modify: `A/friends/Replies.kt`, `A/friends/PersonPanels.kt`, `A/friends/PersonPage.kt`, `A/shell/SubPage.kt` (`GridPage` makes room for the keyboard)
- Test: `T/friends/GuestbookTest.kt`; `ReviewPageTest` stays green

**Interfaces:**
- Consumes: Task 3's model.
- Produces:
  - `internal fun SaidRow(name: String, at: String, words: String, thing: String, covers: Boolean, now: Instant, face: @Composable () -> Unit, open: (() -> Unit)?, ink: Color, menu: SaidMenu?, badge: (@Composable () -> Unit)?, end: (@Composable () -> Unit)?)` and `internal class SaidMenu(val remove: String, val doRemove: () -> Unit, val report: () -> Unit)`
  - `internal fun WriteBox(draft: Draft, label: String, most: Int, near: Int, button: String, name: String = label, send: suspend (String) -> Outcome)`: counts from `near` letters before the end on; its box stays above the keyboard while it's written in
  - `internal class GuestbookMoves(val sign: suspend (String) -> Outcome, val remove: (id: String) -> Unit, val report: (id: String) -> Unit, val person: (username: String) -> Unit)`
  - `internal fun GuestbookPart(notes: List<GuestbookNote>?, first: String, me: String, yours: Boolean, friend: Boolean, covers: Boolean, now: Instant, draft: Draft, removing: Boolean, moves: GuestbookMoves)`
- `PersonDoors` gets `person: (username: String) -> Unit`.

- [ ] **Step 1:** Tests in `GuestbookTest`:
  - `a friend signs, and the note is there once the database has it` ("Sign Ana's guestbook", placeholder "You HAVE to read Piranesi next…", "0/280", "Post note" off while it's empty; afterwards the box is empty and "Just now" stands on the note)
  - `without a connection the words stay` ("You're offline." in the form, words still there)
  - `twice at once is one note`
  - `leaving with words in the box asks first`, and `not once you aren't friends anymore`
  - `somebody who isn't a friend reads, and can't sign`; `and sees nothing when there's nothing` 
  - `your own page says what it's for` ("Friends can leave you notes here: a rec, a hello, a “you HAVE to read this.”")
  - `on your page each note has a menu, and holding it opens it too` (Remove, Report; question "Remove this note?" / "It's deleted for good.")
  - `your own note can be removed, anybody else's reported` ("Report note")
  - `a bookplate signs: in the picture's place, or small beside the name`; `somebody who isn't here anymore is Someone, and leads nowhere`
  - `swear words are covered`
  - `notes that couldn't be asked aren't called none` ("Couldn't load the notes.")
  - `a hidden guestbook isn't there`
  - `everything is big enough` (`everyTargetIsBigEnough`)
  Run. Expected: doesn't compile.
- [ ] **Step 2:** Implement. The part stands when it's yours, you're friends, or you see their library and there's at least one note. Questions, the report sheet and what went wrong are `PersonPage`'s, so they stay when the part scrolls away. The draft is asked about only while the box is there.
- [ ] **Step 3:** Run `GuestbookTest ReviewPageTest PersonPageTest PagePanelsTest YourPageTest`. Expected: PASS. Bend three rules, see red. Commit.

### Task 5: "Sign guestbook" from a friend anywhere

**Files:**
- Modify: `A/friends/PersonRow.kt` (`PeopleDoors.guestbook`, `HeldFriend(friend)`), `A/friends/{FaceRow,PeoplePage}.kt`, `A/home/{FriendsNow,HomeScreen}.kt`, `A/friends/ActivityStore.kt` (`HomeNews.friends`), `A/friends/PersonModel.kt` (`settled`), `A/friends/PersonPage.kt`, `A/shell/{Places,MainScreen}.kt`, `android/app/src/main/res/drawable/signature.xml` (Material Symbols "signature", rounded)
- Test: `T/shell/PlacesTest.kt`, `T/friends/{PeoplePageTest,PersonPageTest,PersonModelTest}.kt`, `T/home/HomeScreenTest.kt`

**Interfaces:**
- `Places.landing: Landing?` with `data class Landing(val username: String, val panel: Panel)`; `fun land(username: String, panel: Panel)` opens their page and sets it; `fun landed()`. Any other way to another page forgets it.
- `PersonModel.settled: StateFlow<Boolean>`: everything was asked once since it opened, whatever came of it, and their shelves are laid out.
- `PersonPage(…, land: Panel? = null, landed: () -> Unit = {})`.

- [ ] **Step 1:** Tests: `a friend can be signed from where they're held` (menu: View profile, View book, Sign guestbook; opens `guestbook ana_reads`); on Home `somebody from a club has no guestbook to sign`; in `PlacesTest` `their page opens at a panel, once`; in `PersonModelTest` `it's settled once all was asked, also without a connection`; in `PersonPageTest` `it opens at the guestbook once what's above it is there`, `and at its top when that isn't shown`. Expected: doesn't compile.
- [ ] **Step 2:** Implement. The panel's place on the page: among those before the bookcase counted from the top, among those after it from the end.
- [ ] **Step 3:** Run those classes. Expected: PASS. Commit.

### Task 6: Pictures, the phone, and the feature is there

**Files:**
- Modify: `T/friends/FriendPictures.kt`, `T/friends/YourPagePictures.kt`, `android/phone/src/main/kotlin/live/bookworms/phone/YourPagePathTest.kt`, `src/domain/app-features.ts` (`guestbook` `android: true`), `A/friends/BookplateStep.kt` (its hint may say "It signs your guestbook notes.")

- [ ] **Step 1:** Pictures `guestbook` (a friend's, with the box, three notes: photo, bookplate as the picture, small bookplate) and `guestbook-yours`; look at them beside the iPhone's page.
- [ ] **Step 2:** Phone test `aFriendSignsTheGuestbookAndItsOwnerTidiesIt`: `watching` holds the other's face in Social, picks "Sign guestbook", writes, sees "Post note" above the keyboard, posts; the owner gets it from the service. The owner signs in, reaches it on their page, removes it from its menu, and it's gone for the friend. A stranger's try is refused by the service.
- [ ] **Step 3:** `npx vitest run --project unit src/domain`, `npx tsc --noEmit`, `npx eslint` on the changed files, `:phone:compileDebugKotlin`, the full Android check. Expected: green.
- [ ] **Step 4:** Commit.

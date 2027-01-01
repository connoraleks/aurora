# Android clubs, tenth piece: its room, its look, its card and its superlatives Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android whoever runs a club decorates its room, gives it a color, an emblem and a motto and switches its superlatives on, and everybody in it sees the titles and shares the club's card as a picture.

**Architecture:** Two sheets, each with one Save: the room's and the look's. Both open from Club settings, and the room's from "Decorate" under the room too. The bookplate editor of your page moves to `design` and serves both. Superlatives are asked with everything else the club's page asks and are a switch beside the chat's, through one small class for a club's switches. The card is one more `Moment` of the picture sheet. Words and choices come from `src/domain/{club-room,club-look,club-superlatives}.ts` through case files.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 5, `club-room`, `club-card`, `club-superlatives`: "Decorating the room uses the shelf, keepsake and color code of the Library and of your page."). The iPhone's: `ios/Aurora/Clubs/{ClubSettingsView,ClubRoomViews,ClubSuperlativesViews,ClubPeopleView}.swift`, `ios/Aurora/Domain/{ClubRoom,ClubLook,ClubSuperlatives}.swift`.

This is 5e. What a club shows who isn't in it (`club-showing`) is 5f, a pull request of its own.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- Nothing looks saved until the database said yes. Double taps do nothing. After a lost answer look before repeating.
- Each Save writes only its own columns: the room's `room_shelf` and `room_keepsakes`, the look's `color`, `emblem` and `motto`, a switch its one.
- An emblem, keepsake or shelf this app can't draw reads as none and isn't changed by another part's save.
- ✕ when a sheet closes, with "Save your changes?" when something is changed.
- A title says nothing a member may not see: it's the database's answer for you each time, and it's never kept on the phone.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.

## Facts about the database

`clubs.room_shelf` is `glass` (default), `oak`, `walnut` or `white`; `clubs.room_keepsakes` up to two, default candle and plant. Putting out one you haven't earned raises 42501 "keepsake not earned", except the candle, the plant and what was out already. `clubs.emblem` is a bookplate or null; `clubs.motto` one trimmed line of 1 to 60 characters or null; `clubs.color` "#rrggbb" or null. Who doesn't run the club updates no row. `club_superlatives(p_club)`: null for who isn't in it; `{enabled, can_edit, members, titles: [{key, amount, holders}]}`; no titles while it's off or the club has fewer than three members; a title whose holder you may not see, or are blocked with, is left out. `POST /api/v1/share-card` with `{"kind": "club_card", "clubId", "tz"}` draws the card for a member.

## Review Focus

1. Two people who run the club save its room or its look at once, or one saves while you have the sheet open; a lost answer; you stop being an admin, or leave, with the sheet open. (Tasks 3, 4)
2. A keepsake somebody else earned is out: you can keep it, take it away, and not put it back once saved without. (Tasks 1, 4)
3. A club without emblem, with a color and no emblem, a motto of 60 emoji, a name without letters to take initials from, a very light and a very dark color in Night and Paper. (Tasks 1, 4)
4. Titles: two holders, one whose profile is gone, a club of two, switched off with and without running it, somebody you blocked. (Tasks 1, 3)
5. The card for a club with nothing read yet, while offline, and the largest text at 320 dp on every new sheet. (Tasks 3, 5)

---

### Task 1: What it says and what there is to choose

**Files:** create `src/domain/shared-cases-club-looks.ts` (and its line in `shared-cases.ts`), `R/Superlatives.kt`, `RT/{SuperlativesTest,ClubLookTest}.kt`, `shared/cases/club-{superlatives,badges,room-choices,looks}.json` by `npm run -s cases`; modify `R/{RoomLook,ClubLook,SharePictures}.kt`, `RT/RoomLookTest.kt`, `RT/SharePicturesTest.kt`.

**Interfaces — Produces:**
- `enum class Superlative(key, title)` in the website's order; `data class Title(val which: Superlative, val amount: Int, val holders: List<String>) { val reason: String }`; `data class Superlatives(val on: Boolean, val members: Int, val titles: List<Title>) { val note: String? }` with `companion { DAYS = 90; MEMBERS_NEEDED = 3; of(json: JsonElement?): Superlatives? }` (unknown keys, amounts under 1, a second of one key and titles without holders left out; two holders at most).
- `Superlatives?.badge(userId: String, role: ClubRole, founder: String?): String?` — a title held, else "Founder", else the role's label.
- `RoomLook.choices(earned: Collection<Keepsake>, out: List<Keepsake>): List<Keepsake>`, `RoomLook.toggled(keepsake: Keepsake): RoomLook`, `RoomLook.SHELVES: List<ShelfStyle>`.
- `ClubLook.stored: ClubLook`, `ClubLook.isPlain: Boolean`, `ClubLook.sampleEmblem(club: String): Bookplate`.
- `Moment.ClubCard(clubId: String, club: String)`; `Moment.link(website): String?` is null for it.

- [ ] Case files: every title with one and with two holders, amounts 1, 12 and 12,345; notes for a club of two, of three, and with titles; badges for founder, owner, admin, member and a holder; choices with nothing, something else's and everything earned; toggling on, off and a third; looks stored from an emblem with odd initials, a motto with line breaks, 61 characters and 60 emoji, and a color in capitals. Kotlin tests replay them; expected FAIL (no such class), then PASS.
- [ ] `SharePicturesTest`: the card's label "Club card", note, alt, file name `the-night-owls-club-card.png`, no link. FAIL, implement, PASS.
- [ ] `/tmp/g.sh :rules:test`; `npx vitest run --project unit src/domain`; commit.

### Task 2: From and to the database

**Files:** modify `A/data/{ClubCareBackend,SupabaseClubCare,ClubsBackend,SupabaseClubs,SupabasePictures}.kt`, `T/data/{FakeBackend,SupabaseClubCareTest,SupabaseClubsTest,SupabasePicturesTest}.kt`; create `T/clubs/Titles.kt` (`FakeBackend.withTitles()`).

**Interfaces — Produces:**
- `ClubsBackend.superlatives(clubId: String): Superlatives?`
- `ClubCareBackend.saveRoom(clubId, look: RoomLook)`, `saveLook(clubId, look: ClubLook)`, `clubSwitches(clubId): ClubSwitches`, `setSwitch(clubId, which: ClubSwitch, on: Boolean)`; `enum class ClubSwitch(val column: String) { Chat("chat_on"), Superlatives("superlatives") }`, `data class ClubSwitches(val on: Map<ClubSwitch, Boolean>)`. They take `clubChat`/`setClubChat`'s place.
- `ClubCareBackend.NOT_EARNED`: whether an error is the keepsake's ("42501" with "keepsake" in it).

- [ ] Tests first against `PretendService`: the exact path, columns and body of each; no row back is `NOT_YOURS`; a room without keepsakes sends `[]`; a look without emblem, motto and color sends three nulls; answers with unknown keepsakes, titles and nulls are read; the picture's body. FAIL, implement, PASS, commit.

### Task 3: Titles on the club's page, who holds them, and the card

**Files:** create `A/clubs/SuperlativesPart.kt`, `A/clubs/ClubCardSheet.kt`, `T/clubs/{SuperlativesTest,ClubCardTest}.kt`; modify `A/clubs/{ClubModel,ClubPage,ClubPeople,ClubMembers,ClubRoomCard}.kt`, `A/share/SharePicture.kt`, `A/shell/MainScreen.kt`.

**Interfaces — Produces:** `KnownClub.titles: Superlatives?` (not in `ClubCopy`); `ClubDoors.decorate(clubId)` and `ClubDoors.switchOn(clubId)`; `ClubCardSheet(club: Club, studio: PictureStudio, invite: () -> Unit, close: () -> Unit)`.

- [ ] The members' rows on the club's page show `badge`. People has the titles under the members when they're on, or what they are and "Turn on superlatives" for who runs it while they're off. A row: one or two faces, the title, each name leading to its person ("You" for you), the reason. A title with a holder who isn't in the club or has no profile is left out. Large text stacks. Who you blocked since is gone at once.
- [ ] Under the room: "Decorate" for who runs it and "Club card" for everybody, 48 dp, in the card's own row. The card's sheet opens in Night or Paper as the app is, sends no link, and offers "Invite people" to who runs it.
- [ ] Tests for each line above, and that a failed `superlatives` leaves the page as it was; FAIL, implement, PASS, bends, commit.

### Task 4: The switches, the room's sheet and the look's

**Files:** create `A/clubs/{ClubSwitch,DecorateSheet,ClubLookSheet}.kt`, `A/design/PlateEditor.kt` (moved out of `A/friends/BookplateStep.kt`), `T/clubs/{OnSheets,DecorateSheetTest,ClubLookSheetTest,ClubSwitchTest}.kt`; modify `A/clubs/{ClubCare,ClubSettingsPage,ClubRoomCard}.kt`, `A/friends/BookplateStep.kt`, `A/design/ShelfChoices.kt`.

**Interfaces — Produces:**
- `class ClubSwitch…` named `Switched(ask, send, refused)`: what `ClubCare.setChat` does now, for any switch: moves at once, of quick taps the last one counts, goes back when refused. `ClubCare.chat`, `ClubCare.superlatives: StateFlow<Boolean?>`, `ClubCare.switch(which, on): Outcome`.
- `ClubCare.decorate(look: RoomLook): Outcome`, `ClubCare.dress(look: ClubLook): Outcome`, `ClubCare.earned: StateFlow<Set<Keepsake>?>`.
- `PlateEditor(plate: Bookplate?, name: String, enabled: Boolean, words: PlateWords, change: (Bookplate?) -> Unit)`.
- `DecorateSheet(care: ClubCare, club: Club, close)`, `ClubLookSheet(care: ClubCare, club: Club, close)`.

- [ ] The bookplate step keeps every test and picture it has after the move.
- [ ] Decorate: the shelf drawn as it will stand, four boards, the keepsakes you may set out with "1 of 2 set out", "Save your changes?" on ✕. It starts from the club as it is; what somebody else saved meanwhile comes in while you've changed nothing. A third keepsake takes the first one's place. Not earned, not yours and offline each say so and keep what you picked.
- [ ] The look: color (match or none, eight inks, any), emblem, motto with its count from 50 characters, the look drawn on the club's color above them. Save is off while the emblem has a problem. Removing the emblem keeps the color you picked.
- [ ] Club settings: "Club room" and "Club look" rows for who runs it, the Superlatives switch with its words (and "Titles start once the club has 3 members." in a smaller club). `switchOn` opens settings at that switch.
- [ ] Losing the right to change it closes the sheets with a line that says why. FAIL, implement, PASS, bends, commit.

### Task 5: Pictures beside the iPhone's

**Files:** create `T/clubs/RoomPictures.kt`; re-record what changed.

- [ ] The room's sheet, the look's sheet (plain, and with everything), People with titles and without, the club's card, settings; compared with `refs/pictures/main` of the iPhone; PASS, commit.

### Task 6: With two people on a phone

**Files:** create `android/phone/src/main/kotlin/live/bookworms/phone/ClubRoomPathTest.kt`; modify `android/phone/reader.mjs`, `.github/workflows/android.yml`, `src/domain/app-features.ts` (`club-room`, `club-card`, `club-superlatives` → `android: true`), `android/README.md`, `docs/architecture.md`.

- [ ] The owner changes the shelf and a keepsake, picks a color, makes an emblem and a motto, and switches superlatives on; a member sees the emblem and motto, has no "Decorate", makes the club's card, and is refused by the database on every one of those columns; a stranger is handed no titles. Phone module compiles, website tests, full Android check; PASS, commit.

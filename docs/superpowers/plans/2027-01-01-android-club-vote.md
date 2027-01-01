# Android clubs, seventh piece: the vote on the next book Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android a club picks its next book: everyone nominates, everyone ranks, and the count decides.

**Architecture:** One more interface of the backend and one more model per club, as for polls. The model knows the open round and the last one; everything that changes a round looks first after a lost answer, and the page is always what the database says, but for your own order on the ballot, which the phone keeps until it's sent. What each step says comes from `src/domain/book-vote.ts` through case files.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 5). The iPhone's: `ios/Aurora/Clubs/{VoteAndPollsViews,BallotViews,VoteSteps,VoteWinner,StartClubBook,BookSearchSheet,ClubWishlistsView,ClubCardView,ClubMenu}.swift`, `ios/Aurora/Library/DiscoverViews.swift`, `ios/Aurora/Services/{SocialAPI,WishlistsAPI,DiscoverAPI}.swift`; `src/domain/{book-vote,club-hub,club-books}.ts`.

This is 5b of five pieces of part 5. Sharing the vote as a picture comes with the other club pictures in 5e, and the card that asks for notifications in part 7.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- "Ranking books in a vote works by dragging and by buttons on every row."
- Nothing looks saved until the database said yes. Double taps do nothing. After a lost answer look before repeating: a club hears of a round, of voting and of a winner only once.
- Everybody sees only their own ballot, and how many voted. Who nominated is shown, but never by name when you blocked them: then it's "a member", without their reason, and the book stays, because hiding it would change the ballot.
- What ends votes or a round asks first, saying what's lost. A back arrow when going back, ✕ when a sheet closes. What a hold does, the ⋯ does too.
- Nothing about a vote in a log, a crash report or the usage stats beyond the screen's name ("Club vote").
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts`, `app-features.ts` and the What's new tests.

## Facts tried at the real database

`start_round` by who doesn't run the club 42501; a second open round 23505; a title over 120 or 0/11 each 23514. A nomination: all used 42501 ("you have used all your nominations"), there already 23505, a reason over 500 characters 23514, closed 42501 ("nominations are closed"). Withdrawing what isn't yours or after voting opened: no row. Ballot: not open 42501, a book that went 22023. `advance_round(p_round, p_from)` from another status than it has changes nothing and answers the status; without books 22023 "nominate at least one book first", without votes and more than one book 22023 "nobody has voted yet". `reopen_nominations` clears the ballots. Closing puts the winner in the club's books: read now when it reads none, otherwise up next. Results are empty until closed. Who left keeps their nomination and loses their ballot.

## Review Focus

1. Two admins at once, or a lost answer, on Open voting, Close voting, Start and Cancel: no step is jumped, nobody is told of an error when what they wanted happened. (Tasks 2, 3)
2. The books change under an open ballot (an admin removes one, or goes back to nominations and opens again): your order keeps what's still there, and a send that's refused says so and keeps the order. (Tasks 3, 5)
3. Your order on this phone: another account on it, another round, the app closed half way, voted on the iPhone meanwhile. (Task 3)
4. Odd sizes: one book, fifty books, a club of one, of forty; nobody voted; a tie; a title of three lines at the largest text; the ballot on a tablet. (Tasks 4, 5, 6)
5. You leave, stop running the club, or the round is cancelled while the page, the ballot or a question about it is open. (Tasks 3, 4, 5)

---

### Task 1: What each step says

**Files:** modify `src/domain/shared-cases-clubs.ts`, `R/{ClubWords,ClubBooks}.kt`; create `src/domain/shared-cases-vote.ts` (and its line in `shared-cases.ts`), `R/BookVote.kt`, `RT/BookVoteTest.kt`, `shared/cases/vote-*.json` and `club-vote-tile.json`, `club-winner.json` by `npm run -s cases`.

**Produces:** `enum class VoteStatus(val word: String) { Nominating, Voting, Closed; step: Int; of(word) }`; `data class VoteMember(id, name, isAdmin)`; `data class Put(byId: String?, club: Boolean)`; `object BookVote` with every function and constant of `book-vote.ts` under its name there (`nominated(members, puts): Pair<done, waiting>`, `nominatedLine`, `votedLine`, `ballotError(code)`, `nominatingHelp`, `votingHelp(ranked, left, changing)`, `onTheBallot`, `howYouVoted`, `nextPlace`, `trayTitle`, `firstPick`, `winnerWait`, `openVotingQuestion: Asks(question, detail)`, `backDetail`, `winnerLine`, `winnerIsNews(closedAt, place, now)`, `winnerTitle`, `pointsLine`, `tieLine(List<TiedBook>)`, `ballotOrder(kept, sent, books)`, `unsentLine(voted)`); `ClubWords.vote(turn): VoteTile(line, yourTurn)`, `ClubWords.roundAction(voting)`; `ClubBooks.finishedCount/waitsUntilStarted/startsWhen/winnerRow/startedLine`.

- [ ] Case files with the edges of each: 0, 1, 2, 3 and everybody of a club; you in it or not; no name; one book; a tie by lowest place, by first places, by order; kept order gone. Replay (doesn't compile), write, PASS, commit.

### Task 2: Asking the database

**Files:** create `A/data/{RoundsBackend,SupabaseRounds}.kt`, `T/data/SupabaseRoundsTest.kt`, `T/clubs/Votes.kt` (`withRound(status)`); modify `A/data/{Backend,SupabaseBackend,WishlistsBackend,SupabaseWishlists}.kt`, `T/data/FakeBackend.kt`.

**Produces:**
```kotlin
data class VoteRound(id, title, status: VoteStatus, each: Int, winner: String? /* book id */, closedAt: String?)
data class Nomination(id, book: SpaceBook, by: Person?, byId: String?, club: Boolean /* from the wishlists */, pitch: String?)
data class RoundResult(nominationId, points, firsts, ballots, lowest)
data class RoundDetail(round, nominations: List<Nomination>, ballot: List<String>, votesIn: Int, results: List<RoundResult>)
data class RoundTurn(val voting: Boolean, val done: Boolean)        // the tile's: done = voted, or put one forward
data class LastPick(val bookId: String, val nominations: Int)
data class OpenRound(val id: String, val clubId: String, val club: String, val title: String)
interface RoundsBackend {
    suspend fun rounds(clubId): List<VoteRound>; suspend fun roundDetail(round: VoteRound): RoundDetail
    suspend fun roundTurn(clubId): RoundTurn?; suspend fun lastPick(clubId): LastPick?
    suspend fun openRounds(): List<OpenRound>                        // those taking nominations, in your clubs
    suspend fun voteBooks(clubId): List<Wish>
    suspend fun startRound(clubId, title, each, books: List<String>)
    suspend fun advanceRound(id, from: VoteStatus); suspend fun reopenNominations(id); suspend fun cancelRound(id)
    suspend fun nominate(roundId, bookId, pitch: String?); suspend fun withdraw(nominationId)
    suspend fun castBallot(roundId, order: List<String>)
    suspend fun nominateTop(clubId, count)
}
```
Cancelling and withdrawing answer `NOT_YOURS` when no row changed.

- [ ] Tests of each request, of a nominator who can't be read, of a status this version doesn't know (the round is left out), of results out of order. FAIL, write, PASS, commit.

### Task 3: The vote, known and changed

**Files:** create `A/clubs/{VoteModel,KeptOrder}.kt`, `T/clubs/VoteModelTest.kt`.

**Produces:** `data class KnownVote(val open: RoundDetail?, val last: RoundDetail?, val wishes: List<Wish>, val known: Boolean, val old: Old?)`; `VoteModel(backend, club, friends, clubId, me, kept, notes, now)`: `page: StateFlow<KnownVote>`, `load()`, `start(title, each, books)`, `nominate(bookId, pitch)`, `withdraw(nomination)`, `advance(round)`, `goBack(round)`, `cancel(round)`, `cast(round, order)`, `nominateTop(count)`, all `: Outcome`; `order(detail): List<String>` and `keep(roundId, order)`. `KeptOrder(copies, userId)`: one small file per account with the orders by round, a round's entry gone once it's sent, equal to what was sent, or the round isn't among the club's open ones.

One change at a time, each ending with a fresh look. Refused or lost: look, and when what was wanted is there it's Saved. Words of the errors as in `SocialAPI.swift:2207-2340` and `WishlistsAPI.swift`.

- [ ] Model tests, one each: loads open and last; a blocked nominator has no name and no pitch and stays; out of the club drops all; start, start twice (23505 finds an open one: "Finish the open round first."), start lost; nominate (new, twice, used all, closed), lost; withdraw own, another's refused, gone already; advance when another admin was first is Saved; each refusal's words; cancel gone already; cast, refused 22023 keeps the order and reloads, 42501; the order survives a new model, not another account, and goes when sent; a vote from another phone shows when this one kept nothing. FAIL, write, PASS, mutations, commit.

### Task 4: The page while nominating

**Files:** create `A/clubs/{VotePage,VoteSteps,NominationRow,StartRoundSheet,NominateSheet}.kt`, `T/clubs/{VotePageTest,VotePictures}.kt`; modify `A/clubs/{WishedBook,ClubCard}.kt` (an end slot; `ClubDoors.vote`), `A/library/PickBook.kt` (books to offer before anything is typed), `A/shell/{Places,MainScreen}.kt`, `T/friends/OnPeople.kt`, `T/book/Crowd.kt`, `T/home/HomeScreenTest.kt`.

Order on the page, steps, rows, questions and words are the iPhone's (`VoteAndPollsViews.swift:1-680`): news, open round, "Choose from your wishlists", no round, last round. A step behind is a button that looks back.

- [ ] Page tests: the steps and what TalkBack hears; rows by you, a member, the wishlists, somebody who can't be named; Withdraw, Remove asks; who hasn't had a turn; used all; "Open voting" strong only when everybody had; every question with its words; start with and without ticked books, 51 ticked can't happen (8 offered); name too long is said; nominate from the wishlists, from search, a reason over 500 is said, ✕ asks; offline with and without a copy; a round cancelled under an open sheet. FAIL, write, PASS. Pictures `vote-nominating`, `vote-start`, `vote-nominate`. Commit.

### Task 5: The ballot

**Files:** create `A/clubs/{BallotCard,BallotSent}.kt`, `T/clubs/BallotTest.kt`; modify `A/design/Arranged.kt` only if a row needs more than it has.

Tap a cover to put it next; drag, or the handle's menu (up, to the top, down, to the end), to arrange; ✕ to leave one out; the empty place says what goes there. Sent: what you voted, the podium (2, 1, 3; your first large), the rest as a list, bars for who voted (16 at most), Change my vote.

- [ ] Tests: every tap, by touch and by TalkBack's actions, with "X, place N" and "X left out" spoken; the button off while nothing is ranked or nothing changed; changing and keeping the old vote; one book; the order after the phone turned and after the app closed; refused with changed books; fifty books still scroll; targets. FAIL, write, PASS. Pictures `vote-ballot`, `vote-sent`. Mutations. Commit.

### Task 6: The winner

**Files:** create `A/clubs/{VoteWinner,RoundResults,WaitingWinner}.kt`, `T/clubs/VoteWinnerTest.kt`; modify `A/clubs/{ClubModel,ClubBookCard,StartClubBook}.kt` (last pick beside the rest).

- [ ] Tests: news for a week or as long as it waits; read now, up next for who runs it and for a member, taken off the club's books; results with bars, tie, no votes, one book; starting it from here and from the club's page; "Last round" below when it isn't news. FAIL, write, PASS. Pictures `vote-winner`, `club-winner`. Commit.

### Task 7: The ways there

**Files:** modify `A/clubs/{ClubTiles,ClubPage,ClubCard,WishlistsPage,WishlistsModel,ClubBooksPage}.kt`, `A/discover/{Suggestions,SuggestionCards}.kt`, `A/shell/MainScreen.kt` and their tests.

- [ ] The Vote tile with its badge ("Your turn" for TalkBack); Home's and Clubs' card: "Vote" or "Nominate" as a button and in the ⋯; "or let the club vote on one" on a club without a book; the wishlists page: start or add the top 3, 5, 8 or 10, Nominate per row, the link to the round; a suggestion's ⋯: "Suggest to <club>'s vote" for each of your clubs taking nominations ("Suggested X to <club>."), on a club's own page only that club's. Tests first each, pictures again. Commit.

### Task 8: A phone, and the iPhone beside it

**Files:** create `android/phone/…/VotePathTest.kt`; modify `android/phone/reader.mjs`, `android/phone-test.sh`, `.github/workflows/android.yml`, `src/domain/app-features.ts` (`club-vote`), `docs/architecture.md`, `android/README.md`.

- [ ] Two people: one starts a round, both nominate, voting opens, both rank, one changes their mind, it closes, both see who won, and it's up next; a stranger gets nothing and can't vote. Pictures of every screen on all sizes beside the iPhone's (`club-vote`); words compared with `/tmp/words.py`; full Android check, website's unit tests. Commit.

Then the fresh reviewer and the PR.

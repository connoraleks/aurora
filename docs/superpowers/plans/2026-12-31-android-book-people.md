# Your people on a book's page, finish times and links into the app: Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A book's page on Android says who of your people has the book, what they thought and how fast they read it; links to bookworms.live open in the app; and Home's first steps include a friend.

**Architecture:** `BookModel` asks three questions together (`book_people`, `book_reviews`, `finish_times`) and keeps the answers as they came; one pure function makes the card's rows of them, without whoever you blocked and with the cheers you gave since. The card reuses 2c's `ReviewWords`, `CheerBar` and `ActivityStore.cheering`. A link is read by one rule (`WebLink`), kept by `AppModel` until somebody is in, and followed by `Places`.

**Tech Stack:** Kotlin, Jetpack Compose, supabase-kt; the website's Vitest for shared cases and `assetlinks.json`.

**Spec:** docs/superpowers/specs/2026-12-30-android-people-design.md, part 2, last pull request (2d). Starts from `android-feed` (2c).

## Global Constraints

- What you may see is the database's answer each time. Whoever you blocked is off the page at once, in every list on it, with their cheers and their newest reply.
- Spoiler shield and reviews that wait cover words and replies everywhere, TalkBack included.
- No button for a later part: a club's own lines (its race, Discussion, Meeting) and "Join or start a club" come with part 4. `finish-times` and `links-open-app` stay unticked until everything they name is there (4 and 6).
- A failed question never looks like "nobody": "None of your friends or clubs have this one yet." only when the database said so.
- Words are the iPhone app's in US English. 48 dp targets, 4.5:1 text, text grows with the phone, colors from the theme.
- Links: only `https://bookworms.live` addresses of a book, a person and `/audible` are claimed. Nothing in a link is trusted: an id must be a UUID, a username 3 to 24 of a-z, 0-9 and _.
- `/.well-known/assetlinks.json` says nothing until there is a key: a 404 without `ANDROID_APP_CERTS`.
- Nothing about anybody else in a log, a crash report or the usage stats.
- Case files are made from the website's code (`npm run -s cases`) before each shared rule's Kotlin.

## Review Focus

- A link tapped while signed out, in the middle of setting up, or while the app is closed: it waits and opens once you're in, once, and not again after a turn or from Recents. (Task 4)
- Your own link (`/people/<your username>`): leads to the You tab, also when who you are isn't known yet. (Task 4)
- Coming back from a review's page after a reply, or from somebody's page after blocking or unfriending them: the card is right at once. (Tasks 2 and 3)
- One person with two editions of the book, a person who isn't in `book_people` but left a public review, and yourself among them. (Task 1)
- Large text and a 320 dp phone: finish times' days go under the name. (Task 3)

---

### Task 1: What is said about your people and a book

**Files:** Create `src/domain/shared-cases-book-people.ts`, `android/rules/…/BookPeople.kt`, `FinishTimes.kt`, `WebLink.kt` and their tests; modify `src/domain/shared-cases.ts`; delete the days' words twice kept if `ReadingSpeed`/`BookWords` have them.

**Produces:**
- `enum BookStanding(key)` Reading, Finished, WantToRead, DidNotFinish; `data class BookPerson(@Serializable: user_id, username, display_name, avatar_url, status, progress_percent, format, rating, is_friend, updated_at)` with `val person: Person`.
- `object BookPeople { fun sorted(List<BookPerson>): List<BookPerson>; fun line(status, percent): String; fun note(status, format): String?; fun fold(List<Pair<name, status>>): String? }`
- `data class FinishTime(@Serializable: user_id, username, display_name, avatar_url, format, place, days, day, progress_percent)`; `object FinishTimes { NOTE; fun days(Int); fun format(Format?): String?; fun pace(List<FinishTime>, me): Pace?(text, who); fun reading(FinishTime): String; fun places(…)/stillReading(times, me) }`
- `sealed interface WebLink { Book(id); Person(username); Audible; companion fun of(address: String): WebLink? }`

- [ ] Cases `book-people-order`, `book-person-line`, `book-people-fold`, `finish-pace`, `finish-reading`, made by the website's `sortPeople`, `personLine`, `personNote`, `peopleFoldLine`, `paceNote`, `readingLine`, `formatText`. Run `npm run -s cases` and the website's case test.
- [ ] Kotlin tests that replay them (fail: nothing there), then the rules.
- [ ] `WebLinkTest`: a book in either case, `/books/<id>/share` is the book too (as the iPhone), `/people/sam_reader`; none for `/people/ab`, `/people/Sam%20Reader`, `/people/sam_reader/shelf`, `/books/add`, `http:`, another host, `/join/…`, and anything that isn't an address.
- [ ] Commit.

### Task 2: Asking for them

**Files:** Modify `data/BookBackend.kt`, `data/BookRows.kt`, `data/SupabaseBooks.kt`, `data/SupabaseActivity.kt` (its card row is shared), `book/BookModel.kt`, `FakeBackend.kt`; tests `SupabaseBooksTest`, `BookModelTest`.

**Produces:** `BookBackend.bookPeople(bookId): List<BookPerson>`, `bookReviews(bookId): List<ReviewCard>` (30, instead of `readerReviews`; `ReaderReview` goes), `finishTimes(bookId): List<FinishTime>`; `BookState.readers: BookReaders?`; `class BookReaders(people, cards, times, at: Long /* Ticks */)`, null until all of it was answered once.

- [ ] Tests: each question's name and `p_book`; a row that can't be read is left out; the model keeps what it had when one fails and says `failed`; asked again when the page comes back (`shown()`), after your books load anew, and when your shield, status or percent changed; an older answer never replaces a newer one; `Ticks` taken before the questions.
- [ ] Build it: one `Mutex`ed `readReaders()`; `ask()`, `shown()` (not the first time) and the loads collector call it.
- [ ] Commit.

### Task 3: The card

**Files:** Create `book/PeopleCard.kt` (instead of `ReaderReviews.kt`), `book/FinishTimes.kt`, `book/PeopleRows.kt` (pure); modify `book/BookPage.kt`, `book/StateCard.kt`, `friends/ReviewWords.kt` (`words: Boolean = true`), `shell/MainScreen.kt`; tests `PeopleRowsTest`, `PeopleCardTest` (instead of `ReaderReviewsTest`), `BookPageTest`, `BookPagePictures`.

**Produces:** `class BookCrowd(val activity: ActivityStore, val friends: FriendStore, val doors: PeopleDoors, val covers: Boolean)` as a parameter of `BookPage`; `PeopleRows.of(readers, me, blocked, cheering): PeopleRows(mine: ReviewCard?, featured: Row?, rest: List<Row>, times: List<FinishTime>)`, `Row(person, line, note, didntFinish, rating, card)`.

What it says, as `BookPeopleCard` on the iPhone:
- Title "With your people". Until it's known: a waiting mark. Not known and it failed: no card (the page says already that the rest didn't load).
- Yours first, once somebody cheered or answered it: "Your review", "Your rating" or "Your finish", stars, how many cheers, the way to its replies. Not your words: those are above.
- One written review in view. Everybody else folded into "Ana, Priya and Leo are reading it" with up to three faces; a tap shows each. Somebody alone needs no fold.
- A person: face and name lead to their page; "is 62% through", "Reading · audiobook", stars, tags, words behind the shield, cheers and Reply; "Report review" when there are words.
- Somebody whose public review you may read but who isn't in `book_people` comes after them.
- A review that waits says so (Android said it already; the iPhone leaves it out).
- Finish times, folded; open once you finished the book: place (ties share one), face, "You" or the name, how they read it, "9 days"; then who's reading ("Leo is on day 4, at 71%"); "First day to last day, the same for every format." Not there with nobody but you.
- In the first card while you read: "Priya finished it in 7 days" with their face; a tap opens Finish times and goes there.
- Nobody: "None of your friends or clubs have this one yet." and "Share it".

- [ ] `PeopleRowsTest` for all of the above that is a rule; RED, then GREEN.
- [ ] `PeopleCardTest`: folding, the shield, waiting, report, cheer and its count, Reply leads to the review, faces lead to pages, targets; `BookPageTest`: pace note opens the times, empty state shares the book's address, a failed answer isn't "nobody", blocked gone.
- [ ] Build; pictures beside the iPhone's (Night, Paper, large text, 320 dp, two columns).
- [ ] Commit.

### Task 4: Links open in the app

**Files:** Modify `AndroidManifest.xml`, `MainActivity.kt`, `shell/AppModel.kt`, `shell/Places.kt`, `shell/MainScreen.kt`, `BookWormsApp`; create `src/app/.well-known/assetlinks.json/route.ts` and its test; modify `.env.example`, `docs/sign-in.md` or `docs/google-play.md`; tests `AppModelTest`, `PlacesTest`, `MainScreenTest`, `ManifestTest` where there is one.

- One `autoVerify` filter for `https` + `bookworms.live`: `pathPrefix` `/books/`, `/people/`, `path` `/audible`. An address of these that the app has no page for (`/books/add`) goes on to the phone's browser and never comes back to the app.
- `AppModel.linked: StateFlow<WebLink?>`, `fun follow(link)`, `fun followed()`; kept in saved state; gone on sign-out only after it was followed, so a link that led to the sign-in waits.
- `Places.follow(link)`: to Home, with the page on top, and a tab's pages left as they were. `PersonKey` of your own username becomes the You tab as soon as your name is known.
- `assetlinks.json`: `ANDROID_APP_CERTS` is a list of SHA-256 fingerprints by commas; those that aren't one are left out; none is a 404. Permissions: `handle_all_urls` and `get_login_creds`, as the iPhone's file does both.

- [ ] Tests first for each line, then the code. Commit.

### Task 5: How to log from Audible

**Files:** Create `settings/AudiblePage.kt`, `AudibleKey` in `Places.kt`; modify `SettingsPage.kt`, `screenOf`; tests `SettingsPageTest`, `AudiblePageTest`, a picture.

Android has no sharing to the app yet (`share-screenshot`, a later stage), so its steps are its own: 1 "In Audible, open the player: the screen with the chapter and time left." 2 "Take a screenshot." 3 "Open the audiobook in Book Worms and tap Log progress." 4 "Pick Audiobook, then tap Fill in from a screenshot and choose it." 5 "Check the time it filled in and save. You can delete the screenshot then." "Not working?": "Couldn't read that picture" and "It doesn't know where you are" (log once with the audiobook's length). "Send these steps to a friend" shares `https://bookworms.live/audible`.

- [ ] Row "Log Audible from a screenshot" in Settings' Reading card; page; usage screen none (as `ChaptersKey`). Commit.

### Task 6: Home's first steps

**Files:** Modify `home/GettingStarted.kt`, `HomeScreen.kt`, `data/AccountBackend.kt` + Supabase, `MainScreen.kt`; tests `GettingStartedTest`/`HomeScreenTest`, pictures.

- Steps with their marks: "Add a book you're reading" (Add), "Add a friend" / "Friends see what you're reading and can cheer you on." (Find → people, ready to search). There until both are done or you close it; only once your books, your friends and whether you closed it are known. A request you sent counts.
- "Reading's better together": `invite_prompt_state`; after your first log, not closed, and no friend yet; one card at a time, this one first. "Invite a friend" shares your page's address with "Add me on Book Worms"; closing saves `signup_answers.invite_prompt_done_at` and shows again when that failed.
- [ ] Tests first, then the code, pictures. Commit.

### Task 7: The phone test, words for others, and up

- [ ] `FriendsPathTest`: a link to the book they share, opened from outside, shows the friend's words under With your people and their finish time; a link to a person opens their page. `DatabaseTest` questions tried first against the real rules.
- [ ] `src/domain/app-features.ts` stays as it is for `finish-times` and `links-open-app` (see Constraints); `docs/architecture.md`, `android/README.md`, What's new if a feature line changed.
- [ ] Full Android check, website tests; one fresh review; pull request.

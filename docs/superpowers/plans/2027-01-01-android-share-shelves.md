# Android, books between friends, fifth piece: sharing your own shelves Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** On Android a shelf of yours has its own page, with who can see it, its link, numbers and notes, and can be shared with friends; a friend's shelf can be cheered, answered, copied, added from and given a suggestion, as on the iPhone.

**Architecture:** Plain rules for the words and for reading the database's answer, replayed from the website's own code. What friends shared, and the cheers and answers on it, belong to `ActivityStore`. What changes your own shelves belongs to `MyShelves`. One model per page puts both together and holds what only the page does.

**Tech Stack:** Kotlin, Compose, supabase-kt, Robolectric, UiAutomator; vitest for the case files.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (part 6: `share-shelves`). The iPhone's: `ios/Aurora/Domain/SharedShelf.swift`, `ios/Aurora/Services/SharedShelvesAPI.swift`, `ios/Aurora/Shelf/SharedShelfView.swift`. The website's: `src/domain/shelves.ts`.

This is 6e. "Send to one friend" and what the bell says about shelves come with part 7. The links to buddy reads and to the lending shelf come with 6f.

Paths: `A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = `android/app/src/test/kotlin/live/bookworms/app`, `R` = `android/rules/src/main/kotlin/live/bookworms/rules`, `RT` = `android/rules/src/test/kotlin/live/bookworms/rules`.

## Global Constraints

- `minSdk` 29; colors from `Tokens` or the theme; targets of 48 dp; 4.5:1 text (`inkMuted`, never `inkFaint`, for words); text grows with the phone; words are the iPhone app's in US English.
- Nothing looks shared, sent, answered, copied or saved until the database said yes, or it's put back in sight. Double taps do nothing. After a lost answer it's looked at before anything can go twice.
- Who may open a shelf, answer it or suggest for it is the database's answer each time. A private book is never on anybody else's page; the app never works that out itself.
- Whoever you block is gone from every row, reply, cheer, suggestion and "Suggested by" at once. Nobody is told.
- Couldn't ask never reads as "That shelf isn't there anymore".
- Text that's too long is pointed out, never cut: replies 1,000, notes and reasons 280.
- Everything reachable by holding or dragging also has a visible button.
- No changes to the iPhone app, website pages or database. `src/domain` changes only in `shared-cases*.ts` and `app-features.ts`.

## Facts about the database

`shelf_page(p_shelf)`: null when it's gone, "Only me" or one of you blocked the other; else `id, name, description, numbered, visibility, shared_at, owner, count, my_read, missing (both null on your own), books [{entry_id (yours only), book, note, suggested_by, mine {status, percent}}], copied_from {owner, shelf}, viewer 'owner'|'friend'|'link'|'guest'`, for owner and friend `cheers, reply_count, last_reply, replies, can_answer, suggestions` (all for the owner, a friend's own), for the owner `copies {count, latest_name}`. `shelf_feed(p_users, p_days, p_limit)`: the same with the first five books.

`collections.visibility`, `.numbered`, `.shared_at` (stamped once; `shelf_private`, `shelf_empty`), `collection_books.note` (1 to 280, null clears). `cheers.collection_id` (twice is 23505). `shelf_replies` (`shelf_reply_rate_limit`, `shelf not found`), deleted by who wrote it or whose shelf it is. `shelf_suggestions` (once per friend and book `shelf_suggestions_once`, `shelf_suggestion_on_shelf`, `_rate_limit`, `_full`), deleted while it waits. `decide_shelf_suggestion(p_suggestion, p_add)`: yes puts it at the end with its reason as the note, and in your library when it's new there; 42501 once it's answered or taken back. `add_shelf_to_list(p_shelf)` gives how many. `save_shelf_copy(p_shelf)` gives the new shelf's id, and puts the missing books on Want to read (`shelf_copy_name`, "up to 100"). Reports: `shelf`, `shelf_reply`.

## Review Focus

1. The answer to "Save a copy", "Send to Priya", a reply or "Share" gets lost, and you tap again: one copy, one suggestion, one reply. (Tasks 3, 4)
2. Whose shelf it is, who answered, cheered or suggested a book is blocked while the page is open; a shelf copied from somebody you blocked. (Tasks 1, 3, 4)
3. Your own page while something changes under it: a half-typed note when a book is moved, the page is asked again or the phone turns; a book put on or taken off elsewhere; an order that couldn't be saved. (Tasks 4, 6)
4. A shelf that's deleted or closed while it's open, one you only have the link to, a library set to "Only me", no connection. (Tasks 4, 5, 6)
5. Long names and notes, a shelf of 300 books, 320 dp and double text, TalkBack: number, title, note and what can be done are all said and reachable. (Tasks 5, 6)

---

### Task 1: The words, and reading a shelf

**Files:** create `src/domain/shared-cases-shelves.ts` (and its line in `shared-cases.ts`), `R/SharedShelf.kt`, `RT/SharedShelfTest.kt`; modify `R/Cheers.kt`, `R/WebLink.kt`, `R/WebLinks.kt`, their tests; case files by `npm run -s cases`.

**Interfaces — Produces:**
- `@Serializable data class SharedShelf(id, name, description: String?, numbered, audience: ShelfAudience, sharedAt: String?, owner: Person, count: Int, myRead: Int?, missing: Int?, books: List<OnShelf>, copiedFrom: CopiedFrom?, viewer: ShelfViewer, cheers: List<GivenCheer>, replyCount: Int, lastReply: Last?, replies: List<Said>, canAnswer, suggestions: List<Suggested>, copies: Copies?)`, nested `OnShelf(copyId: String?, book: SpaceBook, note: String?, suggestedBy: Person?, mine: Mine?)`, `Mine(status, percent)`, `CopiedFrom(owner: Person?, shelfId: String?, name: String?)`, `Last(authorId, authorName, body, at)`, `Said(id, author: Person, body, at)`, `Suggested(id, from: Person?, book, note, at)`, `Copies(count, latestName)`; `enum class ShelfViewer { Owner, Friend, Link, Guest }`; `SharedShelf.of(json): SharedShelf?`, `SharedShelf.without(blocked: Set<String>)`, `SharedShelf.row()` (as it stands in Activity: five books, no replies and suggestions).
- `object SharedShelves`: `REPLY = 1000`, `NOTE = 280`, `SHOWN = 8`, `COVERS = 5`; `facts(shelf)`, `progress(shelf)`, `feedFacts(shelf)`, `more(shelf)`, `addMissing(missing)`, `added(count)`, `mark(mine)`, `line(audience)`, `said(audience, library: WhoSees?)`, `closed(audience, library)`, `closedNote(audience)`, `status(shelf, day)`, `copiedFrom(from)`, `shareError(message)`, `replyError(message)`, `suggestionError(message, owner)`, `copyError(message)`, `noReplies(mine, canAnswer, owner)`.
- `CheeredShelf(id, name)`, `ReceivedCheer.shelf`, key `s:<id>`, subject "your shelf <name>". `WebLink.Shelf(id, replies: Boolean)`, `WebLinks.shelf(id)`.

- [ ] Cases from every function of `shelves.ts` but `shelfMessage`, out of the website's own test cases, plus counts 0, 1, 1,000 and 12,345, percents 0.4 and 99.9, a shelf with everything and one with only what must be there, broken rows, a cheer on a shelf in `groupCheers`. Kotlin replays them: FAIL, implement, PASS.
- [ ] Own tests: the iPhone's own words (`line`, `closed`, `closedNote`, `copyError`, `noReplies`), `without` takes a blocked person out of cheers, replies and their count, the last reply, suggestions, `suggestedBy` and `copiedFrom`; `row`; `/shelves/<id>`, with `#replies`, in capitals, with more behind it, with no id. `:rules:test`, `npx vitest run --project unit src/domain`; commit.

### Task 2: From and to the database

**Files:** create `A/data/{SharedShelvesBackend,SupabaseSharedShelves}.kt`, `T/data/SupabaseSharedShelvesTest.kt`, `T/shelves/Shares.kt` (`FakeBackend.withShares()`); modify `A/data/{Backend,SupabaseBackend,ActivityBackend,SupabaseActivity,ShelvesBackend,SupabaseShelves}.kt`, `T/data/FakeBackend.kt`.

**Interfaces — Produces:** `interface SharedShelvesBackend { suspend fun sharedShelf(id): SharedShelf?; suspend fun shelfFeed(userIds: List<String>): List<SharedShelf>; suspend fun shareShelf(id); suspend fun noteOnShelf(id, copyId, note: String?); suspend fun answerShelf(id, words); suspend fun removeShelfReply(id); suspend fun suggestForShelf(id, bookId, note: String?); suspend fun takeBackSuggestion(id); suspend fun decideSuggestion(id, add: Boolean); suspend fun addShelfToList(id): Int; suspend fun copyShelf(id): String; suspend fun reportShelf(id, reason, details); suspend fun reportShelfReply(id, reason, details) }`; `ShelvesBackend.numberShelf(id, on)`, `MyShelf.numbered`; `Cheered.Shelf(id)`. A refusal comes with its words as `forReader` where the person reads the same ones whoever's shelf it is; a suggestion's comes with its name as `message`.

- [ ] Tests with `PretendService`: what's asked and sent (note null sent as null, no note on a suggestion left out as null), null for a closed shelf, an unreadable answer fails instead of reading as gone, one broken row of the feed left out alone, no row updated is `GONE`, each refusal. A received cheer on a shelf is read; one on a shelf that's gone is left out. FAIL, implement, PASS. Commit.

### Task 3: What friends shared, and what you say to it

**Files:** modify `A/friends/ActivityStore.kt`, `T/friends/ActivityStoreTest.kt`.

**Interfaces — Produces:** `FeedEntry.Shelf(shelf: SharedShelf)`; `class ShelfThread(val shelf: SharedShelf, val at: Long)`; `ActivityStore.shelf(id): ShelfThread?`, `answerShelf(id, words, known)`, `removeShelfReply(shelfId, id)`.

- [ ] The feed has the shelves friends shared among the rest by when they were shared; they're kept with it, go with a friend, and a copy from before they were there isn't whole. A cheer shows at once on both. Opening a shelf brings its row up to date, and takes it away when it's gone. A lost reply isn't put up twice. FAIL, implement, PASS. Commit.

### Task 4: One shelf's page, and what changes it

**Files:** create `A/shelves/ShelfPageModel.kt`, `T/shelves/ShelfPageModelTest.kt`; modify `A/library/MyShelves.kt`, `T/library/MyShelvesTest.kt`.

**Interfaces — Produces:**
- `MyShelves.number(id, on): Outcome`, `MyShelves.copyOf(shelfId, name, made: (id: String) -> Unit): Outcome`.
- `class ShelfPageModel(backend, activity, friends, mine, books: StateFlow<List<ShelfRow>?>, moves: Flow<Unit>, refresh: suspend () -> Unit, notes, id) : ViewModel` with `page: StateFlow<Page>`, `Page(shelf: SharedShelf? = null, at: Long = 0, gone = false, old: Old? = null)`, `load()`, `again()`, and each an `Outcome`: `share()`, `note(copyId, words)`, `decide(suggestion, add)`, `answer(words)`, `removeReply(id)`, `reportReply(id, reason, details)`, `report(reason, details)`, `suggest(bookId, words)`, `takeBack(id)`, `copy(made)`, and `addMissing(said: (String) -> Unit)`.

- [ ] `copyOf` after a lost answer finds the shelf that came meanwhile, by not having been there and its name, and only then says it failed; asked again it looks first. `number` like `show`. FAIL, implement, PASS.
- [ ] The page: null answer is gone, a failed one keeps what's there; your own takes its name, words, audience, numbers, order and books from `MyShelves` at once, with the notes the database has; a book put on there shows before the next answer; blocked people go, and it's asked again; asked again when your books change. Each change looks after a lost answer, and says what's wrong. FAIL, implement, PASS. Bend five rules, see the right tests fail, put them back. Commit.

### Task 5: Somebody else's shelf

**Files:** create `A/shelves/{ShelfPage,TheirShelf,ShelfBookRow,SuggestBookSheet}.kt`, `T/shelves/{OnShelf,TheirShelfTest,SuggestBookSheetTest}.kt`; modify `A/friends/Replies.kt` (`none: String`, `most: Int`, `write: Boolean`), `R/Usage.kt` if "Shelf" isn't there.

**Interfaces — Produces:** `ShelfPage(model, activity, mine, shelf: ShelfModel, adding, finder, fills, library: WhoSees?, covers, doors: ShelfPageDoors, atReplies, now, back)`; `ShelfPageDoors(person, book, shelf(id))`; `ShelfBookRow(entry, number, covers, open, under, end)`.

- [ ] Page tests: a friend's shelf says all the iPhone's words; link-only has no cheers, replies or suggesting; "Add 4 to Want to read", "Add" beside a book, "Save a copy" opens the copy and says so, a suggestion waits and is taken back; "Show all 12"; replies come into view from Activity; gone, offline, and a draft that Back asks about; 320 dp at double text, 48 dp. FAIL, implement, PASS.
- [ ] Sheet tests: find, pick, change, why (281 characters is pointed out), sending, refusals, lost answer, turned phone. FAIL, implement, PASS. Commit.

### Task 6: Your own shelf

**Files:** create `A/shelves/{OwnShelf,ShelfSharing,ShelfSuggestions,ShelfNotes}.kt`, `T/shelves/OwnShelfTest.kt`; modify `A/design/Arranged.kt` (`also: (T) -> List<Choice>`, `shown: Int`), `A/library/ShelfAudienceSheet.kt` (the link is offered), tests of both.

- [ ] Tests: who can see it with each library setting, and "Only me" closes the ways to share; numbers; sharing asks once and stays shared; copying the link; "Shared Dec 27. 4 cheers…"; suggestions, yes and no; cheers and replies once shared; a note written, emptied, too long, half typed while the book moves, the page is asked again and the phone turns, Back asks; moving by drag and by the handle's menu, taking off with Undo, one book alone can still be taken off; adding books; 300 books show 50 and then all, and "Move to the end" is the real end; 320 dp at double text, 48 dp. FAIL, implement, PASS. Commit.

### Task 7: The ways in

**Files:** create `A/shelves/SharedShelfRow.kt`; modify `A/friends/{ActivityCard,PersonRow,TheirBookcase,PersonPage}.kt`, `A/library/{ShelfMenu,LibraryHead,LibraryScreen}.kt`, `A/shell/{Places,MainScreen}.kt`, `A/search/SearchScreen.kt`, `AndroidManifest.xml`, their tests and `T/shell/LinksInTest.kt`.

**Interfaces — Produces:** `ShelfKey(id, atReplies = false)`; `PeopleDoors.shelf: (id: String, replies: Boolean) -> Unit`; `PersonDoors.shelf`.

- [ ] Activity has a friend's shelf with its covers, facts, cheers, replies and last reply; cheers on a shelf of yours lead to it, and Home's line names it. The Library's shelf menu has "Share this shelf" in place of "Who can see it…", somebody's bookcase "Open this shelf's page". A link opens it, `#replies` at the replies; back leads where you were. FAIL, implement, PASS. Commit.

### Task 8: Pictures, the phone, and the list of features

**Files:** create `T/shelves/SharedShelfPictures.kt`, `android/phone/src/main/kotlin/live/bookworms/phone/SharedShelfPathTest.kt`; modify `android/phone/reader.mjs`, `android/phone-test.sh`, `android/README.md`, `.github/workflows/android.yml`, `OwnShelvesPathTest.kt`, `src/domain/app-features.ts`, `docs/google-play.md`.

- [ ] Pictures of a friend's shelf, your own, the suggestion sheet and the Activity row; look at each beside the iPhone's, also at 320 dp and double text.
- [ ] Two made-up friends and a stranger: one numbers a shelf, writes a note, shares it; the other finds it in Activity, cheers, answers, suggests a book, saves a copy; the first puts it on the shelf. The stranger can read, answer, cheer or suggest nothing, and nobody but its owner can change it. A link opens it.
- [ ] `share-shelves` gets `android: true`; `docs/google-play.md` names what's shared. Commit.

## After the tasks

- [ ] `npx vitest run --project unit`, `npx next typegen && npx tsc --noEmit`, `npx eslint` on changed files: green.
- [ ] The full Android check: BUILD SUCCESSFUL.
- [ ] The iPhone's words without an Android source (`/tmp/words.py`): none but those of part 7.

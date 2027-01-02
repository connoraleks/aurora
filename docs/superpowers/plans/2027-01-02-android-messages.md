# Messages and Club Chat on Android Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Friends write to each other and a club chats on Android as on the iPhone: about a book and covered until you're there, with replies, reactions, a book's card, edits, deletes, reports, and sending a shelf to one friend.

**Architecture:** What a chat says, how its lines are stacked and how pages of it join is decided in the rules module, replayed from cases the website makes. One model per conversation holds what's loaded, the line of messages on their way, and the kept copy; one store holds the list. A live signal only says "ask again", so nothing depends on it.

**Tech Stack:** Kotlin, Compose (Material3 1.5.0), the `rules` module, supabase-kt with `realtime-kt` 3.9.0, Roborazzi pictures, UiAutomator on GitHub.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md` (features `message-friend`, `club-chat`, `message-about-book`, `chat-book-card`, `message-actions`), and the iPhone's own: `ios/Aurora/Messages/*.swift`, `ios/Aurora/Services/ChatAPI.swift`, `ios/Aurora/Domain/Chat.swift`, `SendShelfSheet` in `ios/Aurora/Shelf/SharedShelfView.swift`, `src/domain/chat.ts`, `supabase/migrations/20270325000200_chat.sql`.

`A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = its tests, `R` and `RT` = the rules module's.

## Global Constraints

- Words are the iPhone's, in US English. Nothing for a later part shows: no push switches or asks, no links into a chat from outside.
- A message shows at once and says when it couldn't be sent. It keeps one id for every try, so it can't arrive twice. What wasn't sent stays in its chat, also when the app was closed.
- A covered message's words are never on the phone: the database leaves them out, and nothing guesses them.
- Text over 2,000 letters is pointed out, never cut.
- What couldn't be asked is never said to be none: "No messages yet" only once the list was asked. Offline the last copy shows with the out-of-date line.
- Who you blocked is off the page at once, in every list. Leaving a club, blocking somebody, and a chat that's gone take its copy off the phone; signing out takes all.
- Every conversation, message, book and person id from a link or a stored row is a UUID before it's asked for; a username is 3 to 24 of a-z, 0-9 and _.
- Nothing of a message, and no conversation's id, goes to a log, a crash report or the usage stats.
- Nothing depends on a hold or a swipe: each message's actions are also TalkBack actions and its menu opens from a visible button or a tap; times also stand in the menu.
- Targets are 48 dp, text has 4.5:1, text grows with the phone; a chat is one column of at most 720 dp.
- `src/domain` changes: the cases and `app-features.ts`. Nothing under `ios/`, `.github/scripts` or `ios.yml` changes. No migration.

## Review Focus

1. The answer to a send is lost, and the reader taps Try again, sends a second one, or Android closes the app in between: each message arrives once, in the order written.
2. The live connection drops, or the phone comes back after an hour with more than 50 new messages: the chat has all of them without a hole, and the place of somebody reading earlier ones doesn't jump.
3. Somebody is blocked, unfriended, removed from the club, or the chat is switched off while it's open: no message goes out, the page says so in neutral words, nothing of theirs stays.
4. The picked book, a half-written message and the keyboard when the phone turns, when a menu or a sheet opens, and with double-size text on a small phone: nothing typed is lost and the newest message stays in sight.
5. A link in a message to another site, to a private or deleted book, or one that isn't an address: it opens in the browser or stays words, and never opens a place inside the app that wasn't meant.

---

### Task 1: What a chat says

**Files:**
- Create: `src/domain/shared-cases-chat.ts`, `R/Chat.kt` (what comes in), `R/ChatWords.kt`, `R/ChatRows.kt`, `R/ChatLinks.kt`, `RT/ChatTest.kt`
- Modify: `src/domain/shared-cases.ts`, `shared/cases/*.json`; `R/Notifications.kt` (`Badges.social` counts messages)

**Interfaces (produces):**
- `@Serializable` data classes with the database's names: `ChatBook(id, title, authors, coverUrl)`, `ChatPlace(id, title, authors, coverUrl, percent: Double)`, `ChatEvent`, `ChatReply(id, state, authorName, body)`, `ChatReaction(kind, count, mine)`, `ChatMessage`, `Conversation` (with `club: ChatClub?`, `friend: Person?`, `books: List<ChatPlace>`), `ChatPage(messages, next: ChatFrom?)`, `LoadedChat(messages, next)`. `ChatState { Open, Covered, Deleted, Hidden }` and `ChatWriting { Yes, NotFriends, OffMe, OffThem, No }`: a value this version doesn't know reads as `Hidden` and `No`. `Conversation.of(JsonElement?)`, `ChatMessage.of(JsonElement?)`, `ChatPage.of(JsonElement?)`: one unreadable message is left out, the others stay.
- `object Chat { LIMIT = 2000; PAGE = 50; LIST = 30; coverLine; coverHint; name(c); preview(c, me, filter, zone); eventLine; eventPlace(event, clubId, author): AppPlace?; writingNote; sendProblem(code, offline); placeLine(percent); gone(state); intro(c); subtitle(c, short); toggled(reactions, kind, on); reportNote(club); foot(message); day(at, zone, now); time(at, zone); stretch(...) }`
- `sealed interface ChatRow { Time(key, label); Said(key, message, first) }`, `ChatRows.of(messages, zone, now)`, `LoadedChat.of(page)`, `LoadedChat.latest(page)`, `LoadedChat.older(page)`
- `ChatLinks.parts(text): List<ChatLinks.Part(text, href?)>`, `ChatLinks.book(href): String?`, `ChatLinks.shared(text): SharedBookLink(id, words)?`

- [ ] **Step 1:** Cases from every function of `chat.ts` named above, with two time zones, a day change, a quiet hour, a run of 10 minutes, each event kind with and without its parts, each state, each writing, more than a page of news. Words that only the iPhone has are written out in `ChatTest`.
- [ ] **Step 2:** `ChatTest` replays them, and tests: an unknown state has no words, an unknown writing can't write; a page with one broken message keeps the rest; `https://bookworms.live.evil.example/books/<id>` is no book of ours; `social` counts messages. Run `:rules:test`. Expected: FAIL (doesn't compile).
- [ ] **Step 3:** Write the rules.
- [ ] **Step 4:** Run `:rules:test` and the website's `shared-cases.test.ts`. Expected: PASS. Commit.

### Task 2: Asking and telling the database

**Files:**
- Create: `A/data/ChatBackend.kt`, `A/data/SupabaseChat.kt`, `T/data/SupabaseChatTest.kt`, `T/messages/Chats.kt` (scene for the fake)
- Modify: `A/data/Backend.kt`, `T/data/FakeBackend.kt`

**Interfaces (produces):** `interface ChatBackend` with `conversations(before: String?, most: Int, search: String?): List<Conversation>`, `conversation(id): Conversation?`, `clubChat(clubId): Conversation?`, `messages(id, from: ChatFrom?): ChatPage`, `openConversation(friendId): String`, `send(id, clientId, body, replyTo?, bookId?)`, `editMessage(id, body)`, `deleteMessage(id)`, `coverMessage(id, bookId)`, `uncoverMessage(id)`, `revealMessage(id)`, `react(id, kind, on)`, `hideMessage(id, hidden)`, `readConversation(id)`, `muteConversation(id, muted)`, `reportMessage(id, reason, details?)`, `chatBooks(ids): Map<String, ChatBook>`, `chatNews(): Flow<String?>` (Task 3). `FakeBackend.withChats()`: `chat-ana` with Ana (friends), `chat-tide` of Tidewater with a covered message, a reply, an event.

- [ ] **Step 1:** `SupabaseChatTest`: each call's path and body; null for a chat that isn't yours; a list with one broken row keeps the others; the same client id twice sends the same body.
- [ ] **Step 2:** Run. Expected: FAIL. **Step 3:** Write it. **Step 4:** Run. Expected: PASS. Commit.

### Task 3: The live signal

**Files:**
- Create: `A/data/ChatSignal.kt`, `T/data/ChatSignalTest.kt`
- Modify: `android/gradle/libs.versions.toml`, `android/app/build.gradle.kts`, `A/data/SupabaseDoor.kt` (its address, key and a fresh token), `A/data/SupabaseChat.kt`

**Interfaces (produces):** `class ChatSignal(connect: () -> Line, wait: suspend (Duration) -> Unit)` with `fun heard(): Flow<String?>`: the id of a conversation that has news, or null for "anything may have changed". Null each time the line stands, and every 30 s while it doesn't. `interface Line { val standing: StateFlow<Boolean>; val news: Flow<String>; suspend fun open(); suspend fun close() }`, `SupabaseLine(address, key, engine, me, token)`: a Supabase client of its own with only `Realtime`, private channel `inbox:<me>`, event `chat`.

- [ ] **Step 1:** Tests with a pretend line: null when it stands; an id when told; null every 30 s while it doesn't stand, and then a new line is tried; closed once when nobody listens anymore; a payload without a UUID is null. With a pretend web socket: the join names `inbox:<me>`, is private and carries the token; both payload shapes are read; nothing is logged.
- [ ] **Step 2:** Run. Expected: FAIL. **Step 3:** Write it. **Step 4:** Run. Expected: PASS. Commit.

### Task 4: One conversation

**Files:**
- Create: `A/messages/ChatModel.kt`, `T/messages/ChatModelTest.kt`

**Interfaces (produces):** `class ChatModel(backend, copies, userId, friends, badges: suspend () -> Unit, id, clock)` with `state: StateFlow<ChatShown>` (`conversation: Conversation?`, `said: LoadedChat?`, `going: List<Outgoing>`, `cards: Map<String, ChatBook?>`, `trouble: Old?`, `gone: Boolean`, `older: Older { None, More, Asking, Failed }`), `watch()` (asks, then again with every signal), `load()`, `earlier()`, `read()`, `draft: TextFieldState`, `about: ChatPlace?`, `replyTo: ChatMessage?`, `send()`, `again(outgoing)`, `drop(outgoing)`, and the changes `react`, `cover`, `uncover`, `reveal`, `hide`, `delete`, `edit`, `mute`, `block`, `report`, each an `Outcome` with the iPhone's words. `data class Outgoing(clientId, body, replyTo: ChatReply?, book: ChatBook?, problem: String?)`.
- Kept under `chat <id>`: the conversation, the newest page, and what's on its way.

- [ ] **Step 1:** Tests: opening asks the conversation and the newest page; the copy shows first and is marked old when offline; a message shows at once and goes once its client id came; three written quickly go in order, the second waits for the first; a refusal keeps it with its words, and the later ones go on; a lost answer is tried again with the same id; what's on its way is there after the app closed, as not sent; refused because you can't write anymore asks the chat again; earlier pages join without a double, a failed one doesn't try by itself; more than a page of news starts over; a signal for another chat asks nothing; news during a load asks once more; reading tells once per newest message and only when told it's in sight; a reaction shows at once and goes back with its words; blocked people's messages go at once; gone takes the copy away; a cover change shows the database's answer; a book that can't be read is asked for once.
- [ ] **Step 2:** Run. Expected: FAIL. **Step 3:** Write it. **Step 4:** Run, and bend it: the client id, the order, the copy, the blocked set. Expected: PASS, then the right tests fail. Commit.

### Task 5: The chat's page

**Files:**
- Create: `A/messages/ChatPage.kt`, `A/messages/ChatList.kt`, `A/messages/Bubble.kt`, `A/messages/Composer.kt`, `A/messages/BookLinkCard.kt`, `T/messages/OnChat.kt`, `T/messages/ChatPageTest.kt`, `T/messages/ComposerTest.kt`
- Modify: `A/shell/Places.kt` (`ChatKey(conversation)`, `WriteToKey(personId, username, name)`), `A/shell/MainScreen.kt`

**Interfaces (produces):** `ChatPage(model, me, doors: ChatDoors, covers: Boolean, back)`; `class ChatDoors(person, club, book, place, settings)`; `Places.chat(conversation)`, `Places.writeTo(person)`: opens the chat known to be theirs, else asks for it and takes its place; the tab bar isn't there on a chat, the rail is.

- [ ] **Step 1:** Tests: the newest is in sight at first and follows new ones only from the foot; earlier ones come in above without moving what's read; "Latest messages" leads down; times, names and runs; covered, deleted, hidden, reply and its jump, an event and its place; a shared book's card with your shelf mark, and its words; a link leads to the browser; "Sending…", the problem, Try again, Remove; the intro at the very beginning only when everything was loaded; a chat that's gone; can't write, with "Open Settings"; the book menu with how far you are, kept for the next message, and "Not about"; too long is pointed out and can't be sent; Return sends on a keyboard, Shift+Return doesn't; what's typed is there after a turn and after going back and returning; 48 dp; TalkBack hears who said what and when.
- [ ] **Step 2:** Run. Expected: FAIL. **Step 3:** Write it. **Step 4:** Run with `.shell.MainScreenTest`. Expected: PASS. Commit.

### Task 6: What you can do with a message and a chat

**Files:**
- Create: `A/messages/MessageMenu.kt`, `A/messages/EditMessageSheet.kt`, `T/messages/MessageMenuTest.kt`
- Modify: `A/messages/ChatPage.kt`, `A/book/ReportSheet.kt` (`note: String? = null`)

- [ ] **Step 1:** Tests of who gets which choice (yours, others', covered by you or another, admin, can't write, deleted), the spoiler question with several books, Copy, edit (asks before leaving, keeps what you wrote when it fails), delete's question, hide and unhide, report with its note, More: open, mute, block with its question; each failure's words.
- [ ] **Step 2:** Run. Expected: FAIL. **Step 3:** Write it. **Step 4:** Run. Expected: PASS. Commit.

### Task 7: The list, a new message, and the counts

**Files:**
- Create: `A/messages/ChatsStore.kt`, `A/messages/ChatsPart.kt`, `A/messages/NewMessageSheet.kt`, `T/messages/ChatsStoreTest.kt`, `T/messages/ChatsPartTest.kt`
- Modify: `A/social/SocialPage.kt`, `A/shell/Places.kt`, `A/shell/MainScreen.kt`, `A/clubs/ClubPage.kt` and its model (the Chat row), `A/clubs/ReadingTab.kt`

**Interfaces (produces):** `class ChatsStore` with `shown: StateFlow<ChatsShown>` (`chats: List<Conversation>?`, `trouble`, `more`), `load(force)`, `more()`, `find(words)`, `watch()`, `of(personId): String?`, `read(conversation)`; kept under `chats`.

- [ ] **Step 1:** Tests: rows (name, age, preview, count, Muted), empty only once asked, search with nobody found, the newest search wins, Show more, an old copy offline, a blocked person's chat gone, reading lowers the row's count and the tab's; New message: friends by name, search, none, couldn't ask; the Messages half and Social's tab count messages; the club's Chat row: only when it's on, its last line or "Say hello", its count in the Reading tab unless muted, no status when it couldn't be asked.
- [ ] **Step 2:** Run. Expected: FAIL. **Step 3:** Write it. **Step 4:** Run with `.social.*`, `.clubs.*`, `.shell.*`. Expected: PASS. Commit.

### Task 8: Ways into a chat

**Files:**
- Create: `A/shelves/SendShelfSheet.kt`, `T/shelves/SendShelfTest.kt`
- Modify: the friend menu, a friend's page, a review's replies, a borrowed book's page, a shelf's share choices, `PeopleDoors`

- [ ] **Step 1:** Tests: "Message" for friends only; "Message <first> privately instead"; "Message" on a borrowed book; "Send to one friend": each friend's row, one id per friend for every try, "Sent. Open chat", a shelf only you can see, each refusal's words.
- [ ] **Step 2:** Run. Expected: FAIL. **Step 3:** Write it. **Step 4:** Run. Expected: PASS. Commit.

### Task 9: A real phone, pictures and papers

**Files:**
- Create: `android/phone/src/main/kotlin/live/bookworms/phone/ChatPathTest.kt`, `T/messages/ChatPictures.kt`
- Modify: `android/phone/reader.mjs`, `android/phone-test.sh` (realtime runs), `.github/workflows/android.yml`, `android/README.md`, `docs/google-play.md`, `src/domain/app-features.ts`, the What's new list for Android

- [ ] **Step 1:** `ChatPathTest`: one writes to the other on the phone; the other's answer, made at the database, shows without a touch; a message about a book the reader isn't far enough in is covered on the phone and has no words in the database's answer; a stranger is refused the conversation, its messages and sending; a friend who is no friend anymore can't be written to.
- [ ] **Step 2:** The five features get `android: true`; the website's tests pass.
- [ ] **Step 3:** Pictures of a friend's chat, a club's chat with a covered message, the list, the composer with a reply and a book, New message, Send a shelf; compared with the iPhone's code side by side, and looked at at 320 dp with double text.
- [ ] **Step 4:** Commit.

## Closing

- [ ] Merge main, run `/tmp/full.sh`'s checks (`:rules:test :app:verifyRoborazziDebug :app:assembleDebug :phone:assembleDebug`) and the website's unit tests, types and lint. Expected: all pass.

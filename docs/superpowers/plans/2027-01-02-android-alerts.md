# Alerts on Android Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** An Android phone gets the alerts an iPhone gets: asked for where they're worth having, chosen in Settings, and a tap leads to what it's about.

**Architecture:** The website gets a second sender, for Google beside Apple's, and the database's list of phones takes both kinds. What's sent to Android is data, and the app draws the alert itself, so one that arrives for somebody who isn't signed in anymore is dropped on the phone. One object in the app, `Alerts`, owns the permission, this phone's address at Google and its row in the list; another, `AlertTray`, owns what stands in the shade.

**Tech Stack:** Postgres, Node `crypto` and `fetch`, Kotlin, Compose, `firebase-messaging` 26.0.3 (no Analytics, no google-services plugin), `play-services-basement`, UiAutomator.

**Spec:** `docs/superpowers/specs/2026-12-30-android-people-design.md`, "Alerts" (feature `push`), and the iPhone's own: `ios/Aurora/Notifications/{PushAsk,NotificationsModel,NotificationsViews}.swift`, `ios/AuroraTests/PushAskTests.swift`, `src/lib/notify/{apns,deliver}.ts`.

`A` = `android/app/src/main/kotlin/live/bookworms/app`, `T` = its tests, `R` and `RT` = the rules module's.

**Google's side, read 2027-01-02** (firebase.google.com/docs/cloud-messaging/{error-codes,manage-tokens,migrate/tokens-to-fids}, and the service's own description at fcm.googleapis.com): `token` and `getToken()` are deprecated; a phone is named by its Firebase installation id, sent as `message.fid`, after `FirebaseMessaging.register()`, which tells `onRegistered(id)`. The manifest needs `firebase_messaging_installation_id_enabled`. The id is to be treated as opaque. 404 `UNREGISTERED`: gone. 403 `SENDER_ID_MISMATCH`: not ours. 429, 5xx: try again. 400: never. 4,096 bytes at most. Reserved keys: `from`, `message_type`, and what starts with `google.` or `gcm.notification.`. Scope `https://www.googleapis.com/auth/firebase.messaging`.

## Global Constraints

- Words are the iPhone's, in US English; only "iOS Settings" becomes "Android Settings".
- One migration, which changes no existing row. An iPhone in use today registers, gets its pushes and is taken off the list exactly as before.
- The server key goes into Vercel (`FIREBASE_SERVICE_ACCOUNT`), never into the repository, a log or an answer. The app's own four values come from the environment or a Gradle property, never from a file here. Without them the app has no push and shows no button for it; without the server key the website sends Android nothing and everything else as before.
- No Google Analytics. Nothing is asked of Google before the reader said yes.
- What passes through Google: the title and text of the alert, where it leads, its id and kind. No user id and no email address.
- Signing out, or in as somebody else, takes the phone off the list first. An alert for anybody but who's signed in is never shown.
- Nothing in an alert is trusted: where it leads goes through `AppPlace.of`.
- The app's own card first, twice at most, by `PushAsk`'s rules; then Android's question, once. After a "no" only Settings has a button.
- No push address, conversation id or word of an alert in a log, a crash report or the usage stats.
- 48 dp targets, 4.5:1, text grows. `src/domain` changes: `app-features.ts` and the What's new Android list. Nothing under `ios/`, `.github/scripts` or `ios.yml`.

## Review Focus

1. The phone changes hands, or the session ended while it was offline, and an alert for the one before arrives: it isn't shown, and nothing of it stays in the shade.
2. Notifications are switched on or off in Android's own settings, not in the app: the app notices when it's opened again, puts the phone on the list or takes it off, and the card never comes back.
3. An alert is tapped while the app is closed, signed out or not set up, or leads somewhere this version doesn't know: it waits for the same person and then opens, or the notifications page does.
4. Registering fails or Google gives the phone a new address: it's tried again on the next start or return, and the old address doesn't keep getting alerts.
5. A title or text of thousands of letters or emoji, or many messages in one chat: the alert is still sent, cut between letters, and the chat has one alert, not thirty.

---

### Task 1: The list of phones takes both kinds

**Files:**
- Create: `supabase/migrations/20270418000100_android_push.sql`
- Test: `supabase/tests/notifications.test.ts`, `supabase/tests/chat.test.ts`

**Interfaces (produces):**
- `register_push_device(p_token text, p_environment text default 'production', p_app_version text default null, p_platform text default 'ios')`, the only one of that name; `unregister_push_device(p_token text)` as before.
- `claim_notification_deliveries` gives each device as `{token, environment, platform}`.
- `push_devices.platform in ('ios','android')`; a token is `^[0-9a-f]{32,200}$` for ios, 16 to 2,000 of `[A-Za-z0-9_:.~+/=-]` for android.

- [ ] **Step 1:** Tests: an Android address keeps its case, is registered with `p_platform => 'android'`, moves to whoever signs in next, and is taken off by the address as it is; one with a space, one of 15 and one of 2,001 letters, a platform `'windows'`, and an Android address sent as an iPhone's are refused; an iPhone's in capitals is still lowered when registered and when taken off; ten phones at most counts both kinds; an iPhone's call with one, two and three named arguments works; anon may call neither; a claimed message lists an Android phone at version `0.1 (1)` with `platform: 'android'` and still no iPhone at `1.2.1 (21)`. Run `npx vitest run --project db supabase/tests/notifications.test.ts supabase/tests/chat.test.ts`. Expected: the new ones FAIL.
- [ ] **Step 2:** The migration: new constraints, drop the three-argument function and create the four-argument one with the grants it had, replace `unregister_push_device` and `claim_notification_deliveries`. An iPhone's token is lowered, no other.
- [ ] **Step 3:** Run them again, and `supabase/tests` whole. Expected: PASS. Commit.

### Task 2: The website sends through Google too

**Files:**
- Create: `src/lib/notify/fcm.ts`, `src/lib/notify/fcm.test.ts`
- Modify: `src/lib/notify/deliver.ts`, `src/lib/notify/deliver.test.ts`, `.env.example`, `docs/notifications.md`

**Interfaces (produces):**
- `fcmConfig(): FcmConfig | null` from `FIREBASE_SERVICE_ACCOUNT` (the JSON file's contents); what can't be read is null and says only that it couldn't be read.
- `interface AndroidPush { fid: string; data: Record<string, string> }`, `sendAndroid(cfg, messages): Promise<PushResult[]>` in the order given, `fcmResult(status, body): PushResult`, `fitted(data): Record<string, string>` (at most 3,800 bytes as JSON, `body` cut first, then `title`, between letters, ending in "…").
- The data of an alert, which Task 3 reads: `title`, `body` (left out when there's none), `href`, `id` (the notification's), `kind`, `group` (`group_key`, or the id), `reader` (the first 16 hex letters of SHA-256 of `<user id>:<fid>`).
- Each goes as `{ message: { fid, data, android: { priority: "HIGH", ttl: "172800s" } } }`.

- [ ] **Step 1:** `fcm.test.ts` with a key made in the test and a `fetch` of its own: the signed claim has the account's email, the scope, `https://oauth2.googleapis.com/token` and an hour; one access token serves many sends and is asked anew five minutes before it ends; no token means every message "failed"; `fcmResult` for 200, 404 with `UNREGISTERED`, 404 without, 403 with `SENDER_ID_MISMATCH`, 403 without, 400, 400 whose violation names `message.fid` (gone), 401, 429, 500, 503, 0; a thrown `fetch` is "failed"; nothing it logs contains an address, a title or the key; `fitted` with 5,000 emoji keeps every other key and no broken letter; at most 50 at a time.
- [ ] **Step 2:** `deliver.test.ts`: a reader with one of each gets one of each with the same words; `platform` left out is an iPhone; without the Google key Android phones are left alone and owed nothing, without Apple's key Android's still go; a failed one is owed and a second try goes only to it; a gone one is removed by its exact address; a second try of something read sends nothing.
- [ ] **Step 3:** Run both. Expected: FAIL. Write `fcm.ts`, split `deliver.ts` by platform. Run `npx vitest run --project unit src/lib/notify`. Expected: PASS. Types, lint, commit.

### Task 3: What the phone decides about an alert

**Files:**
- Create: `R/PushAsk.kt`, `R/Alert.kt`, `RT/PushAskTest.kt`, `RT/AlertTest.kt`
- Modify: `R/AppPlace.kt`, `RT/AppPlaceTest.kt`

**Interfaces (produces):**
- `@Serializable data class PushAsk(noes: Int = 0, lastNo: String? = null, place: Place? = null, days: Int = 0, lastSeen: String? = null)` with `enum Place { Home, Club, Vote, Chat }`, `isLast`, `shows(at, now: Instant, zone: ZoneId)`, `seen(at, now, zone): PushAsk`, `notNow(now): PushAsk`, `companion { MOST = 2; DAYS_UP = 3; REST = 14 days }`.
- `data class Alert(id, title, body: String?, kind, group, path: String?)` with `Alert.of(data: Map<String, String>, userId: String, address: String): Alert?` (null without an id or a title, and when `reader` isn't this one at this address), `category: NotifyCategory`, `conversation: String?` (a UUID, of a message's).
- `AppPlace.Chat(val id: String)` and `AppPlace.Messages` from `/messages/<uuid>` and `/messages`; `AppPlace.ofAlert(kind, path): AppPlace?` (a recommendation leads to `Friends`, as in the list).

- [ ] **Step 1:** Port the five tests of `PushAskTests.swift` that aren't about the iPhone's old card, in UTC from `1_798_000_000`, and one more: the same day is the phone's own day. `AlertTest`: whose it is by `reader` computed in the test with the website's formula, another reader's is null, one without `reader` is null, kinds to categories, `/messages/../x` and a bad id lead nowhere. Run `:rules:test`. Expected: doesn't compile.
- [ ] **Step 2:** Write them. Run `:rules:test`. Expected: PASS. Commit.

### Task 4: This phone on the list

**Files:**
- Create: `A/push/PushLine.kt` (`PushLine`, `Reach`), `A/push/FirebaseLine.kt`, `A/push/PushReceiver.kt` (Firebase's service), `A/push/Alerts.kt`, `T/push/AlertsTest.kt`, `T/push/PushManifestTest.kt`
- Modify: `android/gradle/libs.versions.toml`, `android/app/build.gradle.kts` (`FIREBASE_PROJECT`, `FIREBASE_APP`, `FIREBASE_KEY`, `FIREBASE_SENDER` from `AURORA_FIREBASE_*`), `AndroidManifest.xml`, `acknowledgements.json` through its task, `A/data/NotificationsBackend.kt`, `A/data/SupabaseNotifications.kt`, `T/data/FakeBackend.kt`, `A/BookWorms.kt`, `A/shell/AppModel.kt`, `A/MainActivity.kt`, `T/shell/AppModelTest.kt`

**Interfaces (produces):**
- `NotificationsBackend.registerPhone(address: String, version: String)`, `unregisterPhone(address: String)`.
- `enum class Reach { Yes, NoGoogle, Nowhere }`; `interface PushLine { val reach: Reach; suspend fun address(): String; suspend fun hangUp() }` (`address` throws `IOException`).
- `class Alerts(line, phone: PhoneSays, told: SharedPreferences, backend, scope, clock)`, `interface PhoneSays { val allows: Boolean; val mustAsk: Boolean }` (Android 13 and up must ask), `val state: StateFlow<AlertState?>` with `enum AlertState { Nowhere, NoGoogle, NotAsked, Off, On }`, `val ask: StateFlow<PushAsk>`, `fun asks(at): Boolean`, `seen(at)`, `notNow()`, `answered(yes: Boolean)`, `look()` (on every return to the app), `entered(userId)`, `suspend leaving()` (3 s at most), `left()`, `moved(address)`, `fun whose(): Pair<String, String>?` (user id and address registered).
- `AppModel(…, alerts: Alerts? = null)`: `leaving()` before `backend.signOut()`, `left()` in `leave()`, `entered` in `enter`.

What's on: Android 13 and up: the permission. Before: a yes to the app's card or in Settings, and the phone not refusing. `NotAsked` while neither Android nor the reader has answered. After any answer but yes: `Off`.

- [ ] **Step 1:** `AlertsTest` with a pretend line, phone and the `FakeBackend`: nothing asks Google or the database before a yes; a yes registers once with the app's version; each later start registers again; a failed one is tried at the next `look()`, and says nothing; switched off in Android's settings: `look()` takes the phone off the list and hangs up; switched on there: registers; `moved` with another address registers it and takes the old one off; `leaving` takes it off before the sign-out and gives up after 3 s; `left` forgets whose it was and hangs up even when the database couldn't be told; somebody else entering while the first is still being taken off: the last word is the second's; `whose()` is null until the database has it; on a phone before 13 nothing is registered until the yes, though the phone allows it; a refusal is for good, a new `Alerts` on the same preferences included. `PushManifestTest`: auto-init is off, the installation id is on, Firebase's own start-up provider is gone, no Analytics class and no `AD_ID` permission in the app. Run. Expected: doesn't compile.
- [ ] **Step 2:** Write them. Everything that talks to Google or the database goes one after another (a `Mutex`), and looks at the newest wish when its turn comes.
- [ ] **Step 3:** Run `.push.* .shell.AppModelTest .data.SupabaseNotificationsTest`. Expected: PASS. Commit.

### Task 5: The alert in the shade, and where it leads

**Files:**
- Create: `A/push/AlertTray.kt`, `android/app/src/main/res/drawable/alert.xml` (the worm in one color), `T/push/AlertTrayTest.kt`, `T/push/AlertTapTest.kt`
- Modify: `A/push/PushReceiver.kt`, `A/push/Alerts.kt`, `A/shell/AppModel.kt`, `A/shell/Places.kt`, `A/shell/MainScreen.kt`, `A/BookWormsApp.kt`, `A/MainActivity.kt`, `A/notifications/NotificationStore.kt`, `A/messages/ChatModel.kt`

**Interfaces (produces):**
- `class AlertTray(context)`: `channels()`, `show(alert)`, `read(ids: Set<String>)`, `readChat(conversation)`, `readAll()` (all but messages), `clear()`. One alert for each `group`; a later one of it takes its place and sounds again.
- `Alerts.arrived(data)`; `Alerts.news: SharedFlow<Alert>` for the open app; `Alerts.openChat: String?` (no alert for the chat in front).
- `AppModel.follow(alert: Tapped)`; `data class Tapped(kind: String, path: String?)`, kept like a link until you're in and set up, and dropped when somebody leaves.
- `Places.news: Tapped?`, taken by `MainScreen` once (`toNews(AppPlace.ofAlert(...) )`, otherwise the notifications page).

- [ ] **Step 1:** `AlertTrayTest`: nine channels with the names of Settings, messages loud and the others usual; two messages of one chat are one alert with the later words; two requests are two; `read` takes only its own; `readAll` leaves messages; the text hides on a locked phone that hides such things (`VISIBILITY_PRIVATE`); an alert of somebody else, or when nobody is registered, shows nothing. `AlertTapTest` through the whole app: a tap opens the chat, the vote, the friends for a recommendation, the page for what nobody knows; signed out it waits, and is dropped when somebody signs out; a turned phone doesn't open it again; an arriving alert asks for the news again; news read in the list leaves the shade; an open chat gets no alert and opening one takes its alert away. Run. Expected: FAIL.
- [ ] **Step 2:** Write it. Run `.push.* .shell.* .notifications.* .messages.ChatModelTest`. Expected: PASS. Commit.

### Task 6: Asking, and choosing in Settings

**Files:**
- Create: `A/push/PushAskCard.kt` (`PushAskCard(place, friendsOnly)`, `PushAskBanner(name)`), `A/push/LocalAlerts.kt`, `T/push/PushAskCardTest.kt`, `T/push/PushPictures.kt`
- Modify: `A/home/HomeScreen.kt`, `A/clubs/ClubPage.kt`, `A/clubs/VotePage.kt`, `A/messages/ChatPage.kt`, `A/settings/NewsCard.kt`, `A/settings/SettingsPage.kt`, `A/goals/FinishBy.kt`, `A/friends/ScheduleSheet.kt`, `A/shell/MainScreen.kt` (an unread line also brings the card of what you earned), and their tests and pictures

**Interfaces (consumes):** Task 4's `Alerts`. `LocalAlerts` is null where there are none, and then nothing of this shows.

- [ ] **Step 1:** Tests: the card in its four places with the iPhone's words, `friendsOnly` on Home without a club, no card on Home with neither; "Turn on" asks Android (a launcher the test answers) and the card goes whatever was said; "Not now", and "Don't ask again" the second time; seen counts only when half of it is on screen; one place at a time; the banner only once something was said and while you can write. Settings: the switch for Push in all nine groups, with Email only where it was, a change saves that one switch; `NotAsked` has "Turn on notifications", `Off` has "Allow notifications in Android Settings" and opens them, `On` neither, `NoGoogle` a line "This phone doesn't have Google's services, so alerts can't reach it.", `Nowhere` no word of push and no switch for it. The two reminder lines say the iPhone's words when alerts are on, and today's otherwise. Run. Expected: FAIL.
- [ ] **Step 2:** Write them; record the pictures and look at each, also at 320 dp with double text. Run the full Android check. Expected: PASS. Commit.

### Task 7: Said, tried on a phone, and closed

**Files:**
- Create: `android/app/src/debug/kotlin/live/bookworms/app/push/PretendLine.kt` (used when `AURORA_FIREBASE_PROJECT` is `pretend`, and only in debug builds), `android/phone/src/main/kotlin/live/bookworms/phone/AlertsPathTest.kt`
- Modify: `src/app/privacy/page.tsx`, `docs/google-play.md`, `docs/notifications.md`, `android/README.md`, `src/domain/app-features.ts` (`push`: `android: true`), the What's new Android list if an entry is about alerts, `android/phone-test.sh`, `android/phone/reader.mjs`, `.github/workflows/android.yml`

- [ ] **Step 1:** The privacy page says that Google delivers them on Android, with the same words about what they show; `google-play.md` says what the row "Device or other IDs" is now. Run the website's tests. Expected: PASS.
- [ ] **Step 2:** `AlertsPathTest`, two readers: the card on Home, Android's own question, the phone in the database's list under this reader; an alert for a message handed to the app as Google would, in the shade, tapped from outside the app, the chat open and the alert gone; signed out, the row is gone, and the same alert again shows nothing. The stranger can't read or take off that row.
- [ ] **Step 3:** The whole website and Android checks, types, lint. Merge main. Expected: PASS. Then the fresh review, and the pull request with auto-merge.

## After this plan

Real alerts need Connor's Firebase project: the app's four values for its builds and the server key in Vercel. Until then the code is there and quiet. A first real send is tried once both are there.

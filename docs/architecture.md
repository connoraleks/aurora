# Architecture

## One backend, many clients

```
 Web (Next.js)  ──cookie session──┐
                                  ├──►  Supabase  (Auth · Postgres + RLS · RPCs)
 iOS app (ios/) ──bearer──────────┤          ▲
 Android (android/) ──bearer──────┘          │
                                             │ same access token
 /api/v1/* route handlers ───────────────────┘  (cookie or bearer, see src/lib/supabase/request.ts)
```

- **Authorization lives in Postgres.** Every table has RLS; helpers in the private `app` schema
  (`is_club_member`, `is_club_admin`, `is_blocked_pair`, `viewer_position`…) keep policies short.
  Nothing in the web app is trusted to filter data, so a native client talking straight to Supabase
  with the user's token gets exactly the same rules.
- **Roles are per club** (`club_memberships.role`: owner / admin / member) and are checked on every
  query. Nothing about permissions is cached in a cookie (the old app's 30-day stale-admin problem).
- **Privileged changes go through RPCs** (`create_club`, `redeem_club_invite`, `set_club_member_role`,
  `transfer_club_ownership`) so invariants such as "exactly one owner" hold no matter the client.

## Auth

- **Email one-time code** (6 digits) is the default for everyone. It works the same in a browser and a
  native app, unlike magic links. Template: `supabase/templates/sign-in-code.html`.
- **Sign-in options**: email + password, a 6-digit email code (also how accounts are created and how a
  forgotten password is reset), and Apple/Google. Apple and Google buttons appear when the provider is
  on in Supabase (`GET /auth/v1/settings`), so no redeploy is needed. Apple is required on iOS once any
  other social login is offered. Setup and session notes: `docs/sign-in.md`.
- **Web:** `@supabase/ssr` cookie session, refreshed in `src/proxy.ts` on every request. Pages use
  `getClaims()`, which verifies the JWT rather than trusting the cookie.
- **Native (phase 2):** the SwiftUI app in `ios/` (see `ios/README.md`) uses `supabase-swift` for the
  same email-code flow, then either query Supabase directly or call `/api/v1/*` with
  `Authorization: Bearer <access_token>`. OAuth redirects go to `aurora://auth-callback`, already in
  the redirect allow-list.
- **iOS reader engine:** the app reads EPUBs with its own Swift package, ReaderKit
  (`ios/Packages/ReaderKit`): EPUB parsing, the book's CSS cascade and embedded fonts, TextKit
  typesetting and pagination. Positions are character offsets in each chapter's canonical text
  (stable across font size, page size and layout mode), and only the resulting percent is synced,
  forward-only, as an `in_app` progress event. Book files never reach our servers.
- **Exact place on every device (iPhone):** the page itself, not only its percent, is kept in
  `reading_places` under the file's own key (`PlaceSync`, rules in `Domain/ReadingPlace.swift`). The
  page read last wins, ahead or behind; progress logged another way since wins over it. It never
  moves the shelf or a spoiler gate: those follow the forward-only sync above.
- **Book files in the reader's own iCloud (iPhone, opt in):** `CloudLibrary` keeps ebooks and
  comics in the app's iCloud Drive folder (container `iCloud.com.connoraleks.aurora`; rules in
  `Domain/CloudShelf.swift`, file access in `Library/CloudFiles.swift`). The copy in Application
  Support stays the one that is read. A book only in iCloud is a `LocalBook` with `isAway`, and
  `OpenBookView` downloads it first, so nothing else needs to know. Beside the files, in
  `Records/`, is one small JSON file for each book: which library book it is (never on our
  servers), and `removedAt` once it was removed from every device. A file deleted by hand in the
  Files app keeps its copy on the device and isn't sent up again unless asked. Audiobooks stay on
  the phone.
- **Every place books are (iPhone):** iCloud, a folder in Files, a home server and Dropbox are each a
  `BookPlace` (`Library/BookPlace.swift`): which books it has, whether it answers now, bring one
  here, let go. `BookPlaces.shared` does the rest once for all of them: downloads and their
  progress, a book's mark and menu, joining books the reader tracks (`PlaceShelf.joins`, by
  `FileMatch`'s strict rule), and Settings > Where your books live (`PlacesView`). Rules are in
  `Domain/PlaceBook.swift`. A server's or Dropbox's book that isn't downloaded is `isAway` like one in
  iCloud, with `sourceKey` saying where it is; its files are only ever read, and it isn't copied
  to iCloud. Which books a place has, its address and its sign-in never leave the phone: sign-ins
  are in the Keychain for this device only (`Services/PlaceSignIns.swift`), and errors shown or
  reported never carry an address. Plain http is for private addresses only (`ServerAddress`, and
  the same names in Info.plist). Audiobookshelf's requests and answers are in
  `Domain/Audiobookshelf.swift`, read from the source of version 3.0.1; Dropbox's are in
  `Domain/Dropbox.swift` (docs/dropbox.md). What the app remembers of them is in `PlaceRecords`.
- **Borrowing a clubmate's book file (iPhone to the owner's iCloud):** sharing a book puts a copy of it in the
  owner's own iCloud through CloudKit, in pieces of 2 MB, and makes Apple's share of it, open to whoever has its
  address (`CloudShares`). The database keeps that address and gives it only with a copy (`open_book_file`). The
  borrower's app joins the share by itself and reads the pieces a page or a chapter needs (`RemoteFile`), keeping none
  on disk. `OpenCopy` holds the copy while the book is open and closes it when the database says so. An offline copy is
  a `LocalBook` with a last day (`BookLendingStore`): past it, or once it is asked back, it locks and the file is
  deleted, online or not, and the phone reports that so the copy is free. A copy in iCloud that is no longer shared is
  deleted by the owner's app. The operator's switch ends all of it from the database. docs/book-lending.md has more.
- **iOS audiobook player:** `ios/Aurora/Audio` plays the listener's own DRM-free audio files
  (M4B, M4A, MP3) with AVFoundation, in the background and from the lock screen. It logs the
  same way as the reader: forward-only `in_app` progress events, with `format = 'audiobook'`
  and `position_seconds`, so listening counts as listening everywhere the website and the app
  show progress. Time converts to a percent of the book through the book's text chapter list
  when the file's chapter names match it (`AudioPlace` in `ios/Aurora/Domain/Audiobook.swift`),
  so an EPUB and an audiobook linked to the same book hand the place to each other by chapter.
  Audio files never leave the phone, and nothing new is stored on the server.

## Android app

Being built, and public only when it can do everything the iPhone app does: `src/domain/app-features.ts`
lists that and says how far it is. The design is
`docs/superpowers/specs/2026-12-28-android-base-design.md`, and for books and reading
`docs/superpowers/specs/2026-12-29-android-books-design.md`, and for people and clubs
`docs/superpowers/specs/2026-12-30-android-people-design.md`, and for the reader
`docs/superpowers/specs/2027-01-02-android-reader-design.md`; building and testing it is `android/README.md`.

- **Its own app** in Kotlin and Compose (`android/`), talking to Supabase with the reader's token like
  the iPhone app. `rules` is plain Kotlin: what the website and iPhone also work out. `app` is the screens.
- **The reading engine** (`reader`) is ReaderKit's twin. A place in a book is a chapter's file and a count of
  UTF-16 units into its text (`{"href":…,"index":1,"offset":42,"v":2}`), so both have to make exactly the same
  text of a chapter: they're held to one set of recorded answers (`ReaderKitTests/Answers`).
- **One door to the service:** screens know the `Backend` interface (`data/Backend.kt`), and only
  `SupabaseBackend` knows Supabase. Everything that goes wrong there is a `BackendError`, worded by
  `SignInWords` in the rules or as offline.
- **Nothing is copied by hand.** Rules answer the same recorded cases on every platform
  (`shared/cases/*.json`, written by the website's own code with `npm run cases`); colors and sizes are
  `Tokens.kt` (`npm run tokens`), column lists `Reads.kt` (`npm run reads`).
- **What the phone keeps:** the sealed sign-in, and the last copy of what was loaded, a folder an account
  (`SavedCopies`), so pages open at once and without a connection. All of it is outside Android's
  backup and is deleted on signing out, with the covers it had shown.
- **Your books are in one place:** `ShelfModel` has the copies every screen shows, and only
  `BookActions` changes them. A change shows at once and is put back when it fails; two changes to one
  book go one after the other; after an answer that got lost the book is read again before anything is
  repeated. What a page needs besides (details, log, chapters) is its `BookModel`, which ends with the page.
- **Logging** keeps what was typed until the service has it. There is no queue for logs without a connection.
- **A screenshot of Audible** is read by the website's reader (tesseract.js) in a hidden page that has
  only the app's own files and no network (`log/PlayerPicture.kt`). The build gets it from npm, by checksum.
- **Finding and adding:** searches, Discover, awards, comics, copies and imports are the website's own
  answers (`/api/v1/*`, `data/Website.kt`), so the phone asks no catalog itself. Every page adds a book
  through `Adding`, which knows what's in your library, says where a book went, and gives one copy for
  two taps. `Dismissals` holds what you turned down on every page at once. An import goes on when you
  leave its page (`ImportModel`), twenty rows at a time, and stops where it is without a connection.
- **Settings** are the account's, so every device has the same. `SettingsModel` shows a choice as you make
  it, saves that one column alone, and puts it back when it couldn't. What the app thanks others for is
  `assets/acknowledgements.json`, written by `npm run notices:android` from what a release is built from.
- **Your theme** is worked out once, in `AppThemeStore`, and worn by the whole app through `Theme`.
  `ThemeSheet` is where you pick it: nothing changes before you save, and only what you changed is sent.
  In the app's own look Home and the Library glow with the book you're reading (`rememberCurrentReads`);
  a theme with colors or books of its own lights every page alike.
- **What's new and newer versions** are the website's answers (`/api/v1/whats-new?platform=android`,
  `/api/v1/app-version`). An entry reaches Android once every feature it names is there
  (`src/domain/whats-new-android.ts`). What this phone was told is kept in `ThisPhone`, apart from what
  is yours, so signing out doesn't bring it back. What's new waits for a quiet second (`NewsTeller`).
- **Usage stats and crash reports** (`usage`): what may be in one is decided in the rules (`Usage.kt`,
  `CrashReport.kt`), out of fixed lists, so nothing typed can get in. Screens and models only know
  `Counts`. `UsageStats` waits for what the account's switch says and keeps nothing on the phone but who
  was counted and which screens today. `CrashReports` writes a report to a file and sends it, a crash the
  next time the app opens; Android's own record tells it when the app stopped answering. Neither uses a
  library. The switch stops both at once, also when it can't be saved yet.
- **Friends** are in one place too: `FriendStore` has who your friends are, who asked, whom you asked and
  whom you blocked, and every screen that names somebody draws from it (`WithPeople`, `NextStep`), so a
  request accepted on one page is accepted on all. A change shows at once and is put back when it fails.
  Somebody else's page (`PersonModel`) asks the database what you may see each time it comes up; the last answer is
  kept like the rest, and goes when you block them or their page is gone. Their bookcase is the Library's
  own (`TheirBooks` hands their copies to `LibraryView`), their numbers are Books in numbers with a
  `NumbersReader`, and nothing on them can change a book of theirs.
- **Somebody's page and yours are one page** (`PersonPage`): the You tab hands it an `OwnPage`, and only what is
  yours to do differs. What shows on it is what the database answered for whoever asks (`Someone`), so nothing is
  hidden here that shouldn't have come; its last copy is `PageCopy`. Whoever dressed it, the theme colors that page
  alone (`Worn`): the tabs, the sheets and every other page keep yours.
- **What you put on your page** is `YourPage`: `CustomizePage` lists its steps, and each opens as a sheet of its own
  (`PageSteps`), from there or from the panel it's about. A step saves only its own columns, so two of them never
  undo each other, and your page asks again after every save. How others see your bookcase (`OthersSee`) is a save
  of its own too: how your Library stands for you stays as it is.
- **Your picture** is kept by one `MyPicture`: a drawing or your bookplate becomes a 512-pixel file first, with the
  same name the website and the iPhone give it, so every app knows what it is. `PictureChooser` is what the sheet in
  Settings chooses from. When your bookplate is your picture, saving it anew in Customize your page draws that file
  again. A page draws the bookplate itself where there's no other picture (`ProfilePicture.plateStandsFor`).
- **Make it yours** (`MakeItYoursSheet`) is six steps over the models that own what they change, so `MakeItYours` only
  holds what you picked and hasn't been saved yet. It opens by itself once for each account: `AtTheStart` asks the
  database (`signup_answers.make_it_yours_seen_at`, shared with the website and the iPhone) and decides what a start
  of the app may open, the walkthrough or What's new, never both. A made-up reader in a test has had it already.
- **What friends do** is `ActivityStore`: Social's Activity, Home's Reading now and cheers, and every cheer and
  answer you give. It draws from `FriendStore`'s lists, so whoever you end it with goes from every page at once,
  and a new friend is asked for at once. A cheer you just gave lies over whatever a page loaded (`Cheering`) until an
  answer that was asked for later says it itself. An answer to a review is on the page only once the database has it.
  What waits for you (a spoiler shield, a book you read together) is left out by the database or covered in
  `ReviewWords`, the one place that draws somebody's review.
- **Your people on a book's page** (`BookReaders`, `PeopleRows`): who has it, what they said and how many days it took
  them are three questions and one answer, asked again when something you did could change them.
- **Your clubs** are in `ClubStore`: which you're in, what each is up to and who asked you into one, for Social, Home,
  Search and the steps of a first day alike. Starting and joining go through it too, so an answer that got lost is looked
  for before anything is sent twice. A club's own page and its People page are one `ClubModel`, which asks the database
  each time the page comes up. Once you aren't in it anymore, every page of that club closes with one line
  (`Places.leaveClub`) and its copy goes. Somebody whose reading you may not see has no place on the line and no number,
  never a 0. What the club reads is changed by `ClubReads`, one change at a time, and after an answer that got lost it
  looks at the club before it says anything. `PickBookSheet` finds the book, one of yours, a catalog's, a comic's issue or one
  typed in, and only what's chosen goes in the catalog. The club on Home's first card is `CardClubs`. An invite's link opens `JoinClub`, and only its code is kept, not what it promised. Who runs a club looks
  after it in three places: `ClubInvites` (the sheet that asks people in and makes links), `ClubCare` (its settings, and
  for everybody the way out) and `ClubReports` (what members reported). Each asks the club again after a no, because
  somebody else may have done the same, or changed what you may do.
- **A club's discussion** of a book is one `DiscussionModel`. What you may read is the database's answer each time, asked
  again when your place or your spoiler shield changed, and none of it is kept on the phone. Going back a few pages, or
  blocking somebody, takes off at once what you'd no longer be given, before the new answer is there. What a comment is
  about is a `Spot` (`Passages`, rules), and a page, a chapter or a line that several talked about is one passage.
  Your visit is saved once you've seen the comments, and then they're no longer new anywhere (`ClubStore.seen`).
- **A club's meetings** are one `MeetingsModel`: what's coming is asked and kept with the club's page (`ClubModel`), what's
  over and a meeting opened by itself are asked when they're shown. Your answer shows at once and goes back after a no. A
  meeting is told to everyone in the club, so after an answer that got lost the one you planned is looked for before it's
  sent again (`MeetingsModel.save`). Times are shown on the phone's clock, and on the club's too where that's another
  (`MeetingTimes`, rules). It goes into the phone's calendar through Android's own page for a new event, which needs no permission.
- **A club's polls** are one `PollsModel`, and its wishlists one `WishlistsModel`. Neither is kept on the phone, only the
  numbers its page says of them (`ClubNumbers`, with whether the club's vote waits for you). A vote shows at once and goes back after a no, and what somebody
  you blocked asked, voted or brought is left out from that moment on. The club is told of a poll, so after an answer that got lost the one
  you started is looked for before it's sent again. The books several want are the database's answer, and the rows of
  what the others want are the website's (`/api/v1/clubs/<id>/wishlists`), in the same cards as Discover.
- **A club's vote on its next book** is one `VoteModel`: the open round, the last one that ended, and what the wishlists
  have for the next. What each step says is worded with the website and the iPhone app (`BookVote`, rules). The order you're
  making stays on the phone until you send it, and goes once it's in. Votes show only once the database has them, and after
  an answer that got lost, or a no, the round is looked at before anything is said. Everything else that leads to a vote
  (a suggestion's menu, the wishlists, the club's card and its page) asks or changes it through the same calls (`OpenVotes`).
- **A club's library** is one `ClubLibraryModel`: its free books, and what members who show it have of them. Your own
  place comes from your library and never from there. Free books are found and added at the website
  (`/api/v1/books/free`, `/api/v1/clubs/<id>/library`), which knows who has an edition; taking one off is the database's
  to allow. An edition opens its own page in the browser until Android has the reader. Its shelves are the Library's
  (`LabeledCovers`), walnut when your own bookcase has none.
- **A club's goal** is one `ClubGoalModel` for a club and a year: how far along it is, who added most, and next year's in
  December. The database counts. Who added what is asked each time and never kept on the phone. Its words come from the
  rules (`ClubGoal`). `/clubs/<id>/goal` and `/goal` (every club you're in, `ClubGoalsModel`) open from their links. What
  a club earned together (`Trophies`, rules) is on its page and, two of them, in its room.
- **How a club looks** is saved by `ClubCare`: its room (`DecorateSheet`) and its color, emblem and motto (`ClubLookSheet`),
  each in one go and only the columns that changed, on top of what somebody else picked meanwhile (`RoomLook.on`,
  `ClubLook.on`, rules). The emblem is made in the same `PlateEditor` as a bookplate. Its switches are `ClubSwitches`. Who
  holds a title is the database's answer for you each time (`club_superlatives`) and never kept on the phone. The club's
  card is one more picture of the website's (`Moment.ClubCard`).
- **What a club shows outsiders** (`ClubShowing`, rules) is asked each time and never kept: `ShowingModel` knows whether
  Share is there, and `sharing(…)` is the button with the link's sheet for the vote's page and the club's books. A link
  that comes once you left the page opens nothing. The same link, followed, shows the books in `JoinClubSheet`, and a
  book's page opens in its place (`Places.peek`), which brings the invite back once it's closed.
- **Where you are** is `Places`: the open tab and the pages on each, kept when Android closes the app.
- **A link to bookworms.live** comes in through `AppModel.follow`, which waits until you're signed in and set up. `WebLink`
  (rules) says which addresses have a page here; the manifest claims only those, and anything else goes on to the browser.
  Which phones open them without asking is up to `/.well-known/assetlinks.json` (`docs/sign-in.md`).

## Data model (phase 1 social core)

| Area | Tables | Notes |
|---|---|---|
| Settings | `user_settings` (owner-only), `profiles.favorite_genres`, Storage bucket `avatars` | Night or Paper and the cover glow (`theme`, `backdrop_style`, `backdrop_intensity`: only you see them, picked with your page's theme in Customize your page > Theme, which is the one place for every look choice; Settings only links there; a backdrop with colors fills every screen as strongly as the faintest text can be read on, `washStrength` in `src/domain/app-theme.ts` and `AppTheme.swift`, and the cover glow then lends its hue but not its brightness; `profile_pages.card_style` / `card_color` give cards a look of their own: see-through, solid, your accent or any color, `cardFill`), reading defaults (applied to new shelf entries by trigger), privacy: `shelf_visibility` feeds `app.can_see_reader`, `friend_requests_from` gates the friendship insert policy. A missing row means defaults. `profile_access()` tells the UI what a viewer may do. `delete_my_account()` hands owned clubs on, then deletes the auth user (App Store 5.1.1(v)). Export: `GET /api/v1/me/export`. Shelf look: `bookcase_shelf` (none, oak, walnut, white or glass boards under each row of covers), `bookcase_back` (what's behind the books and keepsakes of each row, so pale ones stand out from the page: none, blur, wood or color, blur to start with; Blur is a soft shade around each book and keepsake in a deep shade of the page's color, `shelfBackColor`, never a panel behind the row, since a panel's end cuts into a colorful page, Wood a panel in the shelf's own darker wood, and Color a panel that follows the Cards setting, `shelfColorBack`; a back comes only with a shelf style) and `bookcase_keepsakes` (up to seven small drawn objects standing among the books, each tied to a stamp by `app.keepsake_stamp()`). `bookcase_keepsake_spots` holds where each was put: a section key, the book it stands in front of and its order among keepsakes in the same gap (dragged there, or a shelf picked from its menu); without a spot it finds its own shelf. The bookends are two keepsakes: `bookend_left` (Beginnings: start your first book) and `bookends`, the right one (Bookworm: finish it), which keeps the pair's old key for apps that don't know the left one. `profile_bookcase()` hands them to whoever can see the bookcase, without naming a private book a keepsake stands before, and leaves out any keepsake whose stamp the owner doesn't hold, so a keepsake can't be shown without earning it. `src/domain/shelf-look.ts` and `ios/Aurora/Domain/ShelfLook.swift` share the lists, the board colors and the drawings (`keepsake-art.ts` / `KeepsakeArt.swift`, our own; tests on both sides keep them and the migration in step). App icon (iPhone only, kept on the device, not in the account): twelve icons in Settings → Appearance, where it changes only when you pick one; Shelf is the app's own `AppIcon` (since 2026-12-18; the website's favicon, Apple touch icon and web-app icons are drawn from it by the same script) and the rest are alternate icon sets drawn by `scripts/app-icons.mjs` (Spring, Summer, Autumn and Winter Shelf are the same shelf drawn with a season; Night, the launch icon, is kept as a picture, not drawn), listed in `AppIconChoice.swift` and in `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` (a test keeps the three in step). |
| People | `profiles`, `friendships`, `blocks` | Profile auto-created on sign-up. One friendship row per pair. A block hides both people from each other everywhere and ends the friendship. A reader can make a bookplate (`profiles.bookplate`, jsonb): a frame, an ink, a line drawing and up to three initials, each from a fixed list that `app.is_bookplate()` checks, so nothing is uploaded and there is nothing to moderate beyond a short list of refused initials. Whoever can read the profile row can read it. It stands in for a missing photo on the profile and guestbook notes, sits beside a photo, and is stamped beside bookworms.live on the reader's own share pictures. `src/domain/bookplate.ts` and `ios/Aurora/Domain/Bookplate.swift` share the lists, the layout numbers and the drawings' paths (Lucide, ISC; a test on each side keeps them in step). |
| Clubs | `clubs`, `club_memberships`, `club_invites` | Invites expire (default 7 days, max 90), have a use limit, a role, and can be revoked. Only the owner can mint admin invites. A club can have a look: an emblem (`clubs.emblem`, a bookplate checked by the same `app.is_bookplate()`, so nothing is uploaded) and a motto (`clubs.motto`, one trimmed line of at most 60 characters). The owner and admins set them in club settings (the existing admin update policy); members read them, and `preview_club_invite()` returns them to someone holding an invite code. The motto prints on the plate's paper in the emblem's ink. The page's color is `clubs.color` (#rrggbb), or null to match the emblem (see Club room). They show on the club's page, its card on the Clubs list and Home, the invite page and the club's share pictures (stamped with the emblem instead of the sharer's bookplate). `src/domain/club-look.ts` and `ios/Aurora/Domain/ClubLook.swift` share the rules; both platforms read the two columns in a separate query that tolerates their absence. |
| Reading | `books`, `user_books`, `progress_events`, `club_books` | `books` is shared metadata only (Google Books / Open Library / Hardcover ids). Progress is an append-only log in pages, percent or audio seconds, normalised to a percent. The latest event updates the shelf. `club_books.started_at` is stamped by a trigger whenever a book becomes the club's current one ("Reading since December 19 · 8 days"). Any log can carry `minutes` (time read: from the reading timer or typed in). |
| Reading timer | `reading_timers` (one row a reader) | A clock for reading anywhere, kept on the account so the website and iPhone show the same one. `start_reading_timer(p_user_book)` (replaces a running one), `pause_reading_timer()`, `resume_reading_timer()`; the row is deleted when the log it fills in is saved, or on Discard. Elapsed = now (or `paused_at`) - `started_at` - `paused_seconds`. iPhone mirrors it on the Lock Screen and in the Dynamic Island (Live Activity `ReadingTimerAttributes`; Pause/Resume run `ToggleReadingTimerIntent`). |
| One entry per book | `books.merged_into`, `app.find_book()`, `app.join_books()`, `app.book_joins`, `app.books_kept_apart` | A book has one row in `books`, whichever edition each reader has, so its readers, clubs and quotes meet. Every way of adding one (`upsert_book()`, `import_book()`) looks by exact id first, then by title and author: accents, apostrophes and ½ / 1/2 don't matter; a different author, subtitle, series number, a box set or graphic novel, or a very different length keeps two books apart, and anything uncertain stays apart. `match_books()` applies the same rules to search results ("In your library"). Entries already split are joined, never deleted: the joined row points at the kept one through `merged_into`, its ids and old `/books/:id` links lead there, rows saved against it go to the kept one (`a_current_book` triggers), and `app.book_joins` keeps what moved so `app.unjoin_books()` can take it back. A nightly pass (`aurora-join-split-books`) joins pairs that only become recognizable later. A pair is left alone when one reader, club or vote has both. Comics keep to Metron's ids. An edition's own cover and length live on the reader's copy (`user_books.cover_url`, `total_pages`). Never insert into `books` directly. |
| Lending shelf | `lendable_books`, `book_loans`, `my_lending()`, `my_borrowing()`, `friends_lending()`, `free_to_share()` | Paper books and comics friends lend each other: the thing on somebody's shelf, never a file. The owner marks a copy (More on the book's page), friends ask, and the owner says yes to one person at a time while the rest wait in the order they asked. The copy is always its owner's: asking for it back sets `kept_at`, so it stays with them until they lend it again. Every change goes through a definer function (`set_lending`, `ask_to_borrow`, `answer_loan_request`, `ask_for_book_back`, `keep_loan_longer`, `return_loan`, `cancel_loan_request`, `ready_to_lend`), which checks it and tells the other person; the tables are read-only and hold no book, so joining editions moves nothing. A private copy leaves the shelf, an ended friendship drops its requests, and only the owner is always told who has the book: others see the holder, their percent and who waits by the same rule as any friend's book (`app.lending_shows()`). Saying yes puts the book in the borrower's library. The cron job `aurora-loan-reminders` sends one reminder before the day and one word to the owner after it. `free_to_share()` lists catalog books with a free public domain edition, which are sent as recommendations. |
| Private books | `user_books.private`, `app.hidden_copies()`, `app.hidden_books()`, `app.keeps_private()`, `app.my_people()`, `app.shared_copies()` | A copy switched to Private (More on the book's page, both platforms) is seen only by its owner: the shelf row, its progress logs, shelves, quotes, Reading now, cheers, buddy-read percent, Top 8, profile page picks, a book's readers, the book page's shared quotes, the portrait's genres and series, and club wishlist overlap all leave it out (RLS policies plus the definer functions). Friend notes never give it away either: a private copy stamps nothing on `friend_notes` (no `outcome`, no `reached_at`), so the sender sees what they would if the book weren't on the shelf; the reader still gets the note, and `app.friend_note_reached` remembers that they were told. Weekly picks leave private books out of what is sent to the model. It still counts in numbers others can see (streak, books this year, goal, stamps, portrait, leaderboards), the way StoryGraph hides a book but keeps it in stats, so `reader_summary()` and `club_leaderboard()` are security definer. Share pictures never show a private book's cover or title, and the finished-book picture is refused for it. Both platforms read `private` in a separate call that tolerates the column's absence. A function that runs with the owner's rights and shows other readers' books never re-writes this rule: it reads `app.shared_copies()` (the copies of `app.my_people()`, your friends and clubmates whose shelves are open to you, that aren't private) in place of `user_books`; for one named reader it asks `app.can_see_reader(reader)` and checks the copy's `private` flag. `supabase/tests/who-may-see.test.ts` plays a friend of a reader with private books and of one with a hidden shelf, reads every table and calls every read-only function, and fails if one names a hidden book; it also lists every owner's-rights function that reads `user_books` with how it decides, so a new one has to be placed. |
| Streak fixes | `streak_fixes`, `fix_streak_day(p_day, p_tz)`, `unfix_streak_day(p_day)` | "Missed a day?" on Stats: mark a day from the past 7 as read when you read but forgot to log. Up to 4 fixed days in any 30 (`app.streak_fix_limits()`). A fixed day only keeps streaks going (current and longest everywhere, the On a roll stamp, the streak and month pictures); it adds no pages, reading days, rings, league or duel points. Rows are owner-only; others see only the streak number. `src/domain/streak-fix.ts` and `ios/Aurora/Domain/StreakFix.swift` share the rules (a test keeps them and the migration in step). |
| Reading history | no storage; `reading_log(p_tz, p_from, p_to)` | Your reading day by day, at `/stats/history` and on iPhone behind Stats (`HistoryView`): a month as a calendar shaded like the year of squares, and under the picked day each book with its log entries, which can be deleted there as on the book's page. `reading_log` lists the reader's own entries for a range of days (imports left out) with what each one counted, from the same pass that totals the days (`app.reader_contributions`, which now names the entry of each amount), so a day's entries always add up to its square on Stats. `src/domain/history.ts` groups them into days and books and writes every line of words; the page and `GET /api/v1/history?month=YYYY-MM&tz=` (for the iPhone, which only lays out the month's weeks itself: `HistoryCalendar`) share it. |
| Book tags | `book_tags` | Your own short labels on a copy ("comfort read", "borrowed from Mom"). Private: only the owner can read or write them (RLS), and they are not on profiles, friends' bookcases or share pictures. Up to 10 a copy, 24 characters each, one tidy line; other capitals are the same tag. `my_book_tags()` answers every copy's tags in one object. They show on the book's page (a Tags row in More, ribbons under the title) and narrow the Library to one tag (`/shelf?tag=`, the Library menu on iPhone). `src/domain/book-tags.ts` and `ios/Aurora/Domain/BookTags.swift` share the rules; both platforms read tags in a separate call that tolerates the table's absence. |
| Finish moment | `user_settings.finish_moment` | What plays when you finish a book today: a quiet Finished stamp with the date (the default), the stamp with confetti, or nothing. Chosen in Settings (Appearance on the website, Finishing a book on iPhone) and saved on the account; the buzz as it lands is per iPhone. It plays for "I finished it", logging to the end and switching to Read today, not for a book shelved as read before or a single comic issue; in the iPhone reader it waits until the book is closed. The website watches the copy on the book's page (`FinishWatcher`) and draws on the page body; the iPhone app plays from `FinishMoment.shared` over the app's root. It never takes a tap or the focus, reduced motion gets a still stamp and no confetti, and screen readers hear "Finished". `src/domain/finish-moment.ts` and `ios/Aurora/Domain/FinishMoment.swift` share the rules and the same fixed confetti; both read the choice in a separate call that tolerates the column's absence. |
| Club room | `clubs.room_shelf`, `clubs.room_keepsakes`, `clubs.color`, `club_books.read_year`, `read_month`, `is_favorite`, `club_room()`, `add_past_club_books()`, `set_club_favorite()` | A club's page is three tabs under one header card (`src/domain/club-tabs.ts` and `ios/Aurora/Domain/ClubTabs.swift`). The header has the club's covers across it, drawn by the same `CoverBanner` as a profile's: what it read together, the current and next books, then books in common until there are enough. Reading has this week's book with everyone's place in it, the next meeting with its RSVP, and a row for each thing that can wait for you (chat, vote, books, meetings, polls, and reports for an admin); the tab counts what's waiting while another is open. Shelf has the club's room (a lit shelf with the month under each book), its numbers, its library and wishlists, and books in common. Members has everyone with their place, the leaderboard, and trophies with the year's goal. The tabs stay at the top while the page scrolls; on the website `?tab=` opens one. Android still has the page before the tabs. The shelf holds only books the club read together: the one it finished last, the ones before it, and its favorite (`is_favorite`, one a club at most, with a gold star), which keeps a place however old it is. When the club read a book is a month and a year, a year, or unknown; a trigger writes it down when the club finishes a book in the app, and the owner and admins change it on the club's Books page. There, and under the shelf, they also add what the club read before Book Worms or outside it (`add_past_club_books`): those arrive finished, so nobody gets an alert and nobody's own library changes, and a book the club has in any edition isn't added twice. Books several members finished that the club doesn't have are offered as ideas. The page is in the club's color in Night and Paper (`clubTheme`): the one its owner or an admin picked, else its emblem's ink; a club with neither keeps the app's look. Either way it glows with the club's own covers, the current book's at the top and the finished ones' along the bottom, as a profile does with its Top 8, as strong as the viewer's Cover glow setting. The emblem and motto always print in the emblem's ink. The owner and admins pick the shelf and up to two keepsakes in club settings: the candle and the plant are free, any other has to be earned by whoever puts it out (a trigger on `clubs` checks). `club_room(club, tz)` answers one json object, only for a member: how many books its members have read, each member's count this year and in all, and the books two or more of them have finished. A member counts only for viewers who may see their library, nobody across a block does, and a private copy never makes a book show up in common. The club card (`club_card` in `/api/v1/share-card`) is a picture of the same numbers that names nobody. `src/domain/club-room.ts` and `ios/Aurora/Domain/ClubRoom.swift` share the rules and words, and `club-past-books.ts` and `ClubPastBooks.swift` those of the shelf's books; both apps show the page without those cards if the call fails. |
| Club superlatives | `clubs.superlatives`, `club_superlatives()` | A few friendly titles a club hands out for its last 90 days: Conversation starter (comments), Meeting regular (said going to meetings already held), Sees books through (club books finished), Page turner (pages read) and Tastemaker (nominations the club voted in). Off until the owner or an admin flips the switch in club settings. Only firsts are named: a title needs a minimum amount and a real lead, two members can share one, three or more level means nobody holds it, a club of fewer than three hands out none, and there is never a title for doing least. Nothing is stored; `club_superlatives(club)` counts on read and answers one json object. Nothing new is revealed: the two reading titles only count members whose reading the club's quests count and are shown only to people allowed to see the holder's reading, and a title whose holder is in a block with the viewer is left out. They show in the People part of the club's page; `src/domain/club-superlatives.ts` and `ios/Aurora/Domain/ClubSuperlatives.swift` share the names and wording, and both ask in a separate call that tolerates the function's absence. |
| Library card | no storage | One picture of your own page to share: your bookplate, your name and @handle, your reader portrait's headline, the year you joined, how many books you've finished and your Top 8's covers, with your page's address at the foot. It is a picture of the reader's own page, so it names them, so a "Show my name" switch sits on it: off, the card drops the name, the handle and the page address, leads with the portrait's headline and carries only bookworms.live. Drawn by `POST /api/v1/share-card` (`kind: "library_card"`, `named`) like the other pictures, from the reader's own rows, so nothing new is stored or revealed; the portrait and the Top 8 are extras that can be missing. It wears the theme on the reader's page: the page's color, a card on it in the Cards setting's color, the name in the accent (`src/domain/card-theme.ts`, which also colors the back and the Wallet card; without a theme the card keeps the app's own look), and it opens in Night or Paper, whichever the app is in. The button is on your own profile (`LibraryCardShare`, iPhone `LibraryCardSheet`); `src/domain/share-card.ts` and `ios/Aurora/Domain/ShareCard.swift` share the wording. The iPhone app opens `bookworms.live/people/<username>` links on that person's page. |
| Checkout card | no storage | The library card's back, picked with Front / Back where the card is shared: an old library's checkout card in its pocket, with a line for each of the latest finishes (seven on a square, ten on a tall one): the day stamped in, the title and the stars. `kind: "checkout_card"`, `named` on `POST /api/v1/share-card`; `src/domain/checkout-card.ts` words it, `checkoutCard` in `src/lib/reading-pictures.tsx` draws it, `ios/Aurora/Domain/CheckoutCard.swift` mirrors the words. It follows the front's name switch. Finishes without a date, comic issues and private books have no line. |
| Wallet card | no storage | The library card as an Apple Wallet pass: name, books read, year joined, portrait headline, the latest finishes as spines on a shelf (`loadStackCard`, private books and comic issues left out), and a code that opens the reader's page. `GET /api/v1/wallet-card` makes and signs it for the signed-in reader only; it is a copy that doesn't update, and adding it again replaces it. `src/domain/wallet-card.ts` says what is on it, `src/lib/wallet-pass.ts` signs it, `ios/Aurora/Design/WalletCardButton.swift` is the button, under the library card. It needs a certificate from Apple; without one it isn't offered (`docs/wallet-card.md`). |
| Public page | `user_settings.public_page` | What someone without an account sees at `/people/<username>`, the address on a library card. Off by default; the reader switches it on from the library card or in Settings → Privacy, and it stays closed while their reading is set to "Only me". `public.public_page(p_username)` is the one door: a SECURITY DEFINER function anyone may call, which returns name, photo, bookplate, the year they joined, the count of books read, the portrait's headline facts, theme, Top 8, up to three books being read (whole percents) and up to eight finished ones with stars, and null for a closed page, an unknown name or a block alike. It never returns a private book, a date, a review, a quote or a friend. `src/proxy.ts` shows signed-out visitors `src/app/card/[username]/page.tsx` at the same address (rewritten, not redirected), and `/card/<username>/picture` is the library card as the link's preview. Someone signed in who can't see the shelf gets the same books inside the normal page. Pages ask search engines not to index them. |
| Shared book links | `book_link_preview()` | `/books/<id>` is the link sent with a quote (text or picture), a finished book, a club's pick and the book page's own Share. Someone signed in, or with the app, lands on the book. Everyone else sees `src/app/book-card/[bookId]/page.tsx` at the same address (`src/proxy.ts` rewrites it, as for a public page): the catalog's cover, title and author, and how to join. Nothing about who sent it, who reads it or the quote itself, which is never stored with the link. Chats show the link as the app card, `/book-card/<id>/picture` (`src/lib/app-card.tsx`, a JPEG under 300 KB so WhatsApp shows it). Text shared from the app gets the link on its last line (`quoteShareText(…, link)`, `QuoteCopy.withLink`); copying on iPhone leaves it off. |
| Help me pick | `pick_votes`, `pick_vote_books`, `pick_vote_ballots` | Two to four books from a reader's library put up for a vote, at `/pick/<code>`. No client reads or writes the tables; every door is a SECURITY DEFINER function. `start_pick_vote`, `my_pick_vote`, `close_pick_vote` and `delete_pick_vote` are the asker's (signed in, one open vote at a time, never a private book); `pick_vote` and `cast_pick_vote` answer anyone with the link, signed in or not, and nobody across a block. A ballot is one per account, or one per browser: a random id in an httpOnly cookie (`pick_voter`, `/pick` only), stored hashed. Counts stay hidden until you've voted or it's over, and nothing ever says who voted for what. The website asks at `/shelf/discover/ask`, the app in `PickVoteSheet`; friends always vote on the website. |
| Bookmark, stack and top shelf | no storage | Three share pictures drawn as things (`src/domain/reading-pictures.ts` words and measures them, `src/lib/reading-pictures.tsx` draws them, `POST /api/v1/share-card` serves them, `ios/Aurora/Domain/ReadingPictures.swift` mirrors the labels). The bookmark is what was read today (the Today ring's amount; a day of only listening says its time) with the book most of it was in, on a ribbon with a transparent background so it can be pasted over a photo; it has one shape. The stack is the last seven finishes lying down, each as thick as the bookcase's spine rule makes it, in the colors kept in `cover_palettes`, beside a ruler in true inches; comic issues are left out. The top shelf is the seven best-rated books, the latest finish first when stars tie. None names the reader, and a private book is never on one: its pages still count in the bookmark's total. |
| Year in color | no storage | A share picture with a square for every day of a year, in the color of the book read that day (`src/domain/year-color.ts` picks the books and words it, `yearColor` in `src/lib/reading-pictures.tsx` draws it, `kind: "year_color"` on `POST /api/v1/share-card`, `ios/Aurora/Domain/YearColor.swift` mirrors the words). A book with logs has the days it was logged; a book brought in finished has the days from its start to its finish, or only the finish day when the start is unknown or over a year earlier. Logged days beat those, and a shorter book beats a longer one read alongside. Colors are the covers' own from `cover_palettes`, moved away from the background when they would sink into it. A day in a private book is a plain square and the book is never named. Offered on Stats once the year has 30 reading days or 5 finished books, and in January for the year before. |
| Club finish | no storage | A share picture of a book the club has finished: each member's rating as a dot over a line of five stars, how much the club agreed, the average and what's next (`src/domain/club-finish.ts` words it, `ClubFinish` in `src/lib/share-card.tsx` draws it, `kind: "club_finish"` on `POST /api/v1/share-card`, `ios/Aurora/Domain/ClubFinish.swift` mirrors the words). It leaves the club, so nobody is named and no comment is quoted. The ratings are read as the person sharing it, under RLS: a member whose reading the club can't see, a private copy or a block leaves that rating out, and the sharer's own private copy is left out too. It needs two ratings. The button is on the club's Books page for the latest finished book and on every finished book's discussion. |
| Reading match | no storage | A share picture for two friends: how close their ratings are, up to four books both gave five stars (else four or more) and the one they're furthest apart on (`src/domain/reading-match.ts` scores and words it, `readingMatch` in `src/lib/reading-pictures.tsx` draws it, `kind: "reading_match"`, `friendId` and `named` on `POST /api/v1/share-card`, `ios/Aurora/Domain/ReadingMatch.swift` mirrors the words). A book counts in full when both gave it the same stars, down to nothing at three stars apart; it takes three books both have rated, in any edition (`keysFor`), and single comic issues don't count. Only for accepted friends, from ratings read as the person sharing it under RLS, so a friend's private books and a library kept to themselves are out, and the sharer's own private books are left out too. Covers are the sharer's. It carries someone else's ratings out of the app, so it says "Me" and "A friend" until the sharer switches on both first names. The button is on a friend's page, when their library is shared with you. |
| Meetings | `meetings`, `meeting_rsvps` | Stored in UTC with the organiser's IANA timezone for display and `.ics` (`/clubs/:id/meetings/:id/ics`, membership enforced by RLS). Times are typed in the organiser's zone and converted in `src/domain/meetings.ts`. |
| Make it yours | `signup_answers.make_it_yours_seen_at` | When the walkthrough was opened, on any device. It opens by itself once, until this is set: after signing up, or the next time an older account comes by. Private to the reader |
| Home | `user_settings.home_order`, `home_hidden` | Arrange Home: the reader's order for Home's cards (current, league, friends, week, also, clubs, next) and the ones switched off; empty means the usual Home. The greeting, the news (cheers, New for you) and the first-day cards aren't on the list: with Continue reading first it sits right under the greeting, ahead of the news and the short strips (`homeLead` / `HomeArrangement.lead`); with another card first the news stay under the greeting. `src/domain/home-arrangement.ts` and `ios/Aurora/Domain/HomeArrangement.swift` hold the rules (a card never placed goes after the card it usually follows; where two cards fit side by side, full-width cards get a row and the others pair up in order). On iPhone the usual order with every main card showing keeps the layout tuned for it; any other arrangement uses the rows. The iPhone remembers the last arrangement in `UserDefaults` (`home.arrangement`) so Home opens in it. |
| Goals | `reading_goals` (a year in books), `reading_measure_goals` (a year in pages or hours), `user_settings.daily_goal_pages`, `daily_goal_unit` (pages or minutes), `daily_goal_minutes`, `week_days_goal` | One goal a year: saving one kind removes the other (triggers), and a books goal stays in `reading_goals` so older apps keep working. Progress is never stored: `reader_goal(p_user, p_year, p_tz)` works it out for whoever `app.can_see_reader` allows (books finished, comic issues aside; pages read plus listening counted as pages; whole hours of logged minutes, where audiobook listening counts its own time; imports never count toward pages or hours), and the Goal getter and Overachiever stamps use the same numbers. `set_reading_goal(p_year, p_unit, p_target)` saves or (null target) removes it. The rings are worked out on the website (`src/domain/rings.ts`): pages or minutes a day (`daily_goal_unit`), and the reader's own number of reading days a week (1 to 7, default 5; the Regular stamp stays at 5). `/api/v1/stats` sends `yearGoal` (any unit) and keeps `goal` for a books goal, which older iPhone apps read. In December it also sends `upcomingGoal` (next year and the goal set for it so far), so next year's goal can be set ahead on the website and iPhone (`upcomingGoalYear` in `src/domain/stats.ts`, `UpcomingGoal.year(on:)` in Swift); with no goal this year, the goal cards offer next year's instead. |
| Comics | `books.comic_kind` (issue / collected / graphic_novel / manga), `issue_number`, `metron_id`, `metron_series_id` | A comic is a book with a kind. Single issues come from Metron (`src/lib/metron.ts`, needs `METRON_USERNAME` + `METRON_PASSWORD` or `METRON_API_TOKEN`; 20 requests a minute shared by everyone, so responses are cached a day and each issue is saved once through `upsert_comic()`). Trades, graphic novels and manga come from the normal ISBN search; `set_book_comic_kind()` marks them. `mark_books_read()` catches up on a run. Single issues don't count as books (goal, profile, leaderboard, Bookworm achievement: `app.counts_as_book`); their pages still count and stats show them as issues. |
| Chapters | `book_chapters` (+ `books.audible_asin`, `audio_seconds`) | Two lists per book, metadata only: `text` (chapter starts as a percent, measured by the iPhone reader or typed in) and `audio` (starts in seconds, from Audnexus by Audible ASIN or typed in). A recording without a chapter list (a short story) only gives `audio_seconds`. Written only through `set_book_chapters()` by people reading the book. `src/domain/chapters.ts` matches the lists by title so audiobook time, chapter, page and percent convert into each other. |
| Discussion | `comments`, `passages`, `passage_reactions` | A comment is anchored to a percent (and an optional chapter label). A passage is a spot the club talks about: a sentence (`text`, up to 1,000 characters), `pages`, a `chapter`, or a stretch of the audiobook (`audio`). It holds where it starts and ends as percents, never a page number (editions differ: each app works out "Pages 108 to 109" with the viewer's own page count). Comments point at it (`comments.passage_id`) and reactions hang off it. Written only through `mark_passage()`, which reuses the passage when somebody marks the same words close by, and `set_passage_reaction()`; read through `club_passages()` (what the iPhone reader draws on the page, and the discussion's cards) and `passage_thread()` (one spot, for the reader). A passage nobody comments on or reacts to is gone. The words and the emoji both apps show are in `src/domain/passages.ts` and `ios/Aurora/Domain/Passages.swift`; the iPhone finds the words in its own copy with `PassageFinder`. |
| Messages and club chats | `conversations`, `conversation_state`, `messages`, `message_reactions`, `clubs.chat_on`, `user_settings.messages_from` | One chat per club and one per pair of friends, at `/messages` and on the iPhone app's Social tab. Both apps read and write only through functions (`my_conversations`, `conversation`, `club_chat`, `chat_messages`, `open_conversation`, `send_message` and the rest in `20270325000200_chat.sql`), which ask who may see what each time. A message tied to a book keeps its words back until the reader reaches the writer's place or finishes the book. A line about a meeting is read from the meeting each time (`app.chat_event_now`), so it shows the time it is at now, or that it was canceled, and moving, renaming or canceling one signals the club's open chats. The live signal goes out on a private channel per reader (`inbox:<user id>`) and says only which chat has news; the app then fetches it, and checks every 30 seconds when the signal is down. Reports keep a copy of the message and up to five before it (`app.report_messages`), cleared 90 days after the report is settled. Notified in the app and by push, never by email. A message that shares a book's page by its link shows the book as a card (`sharedBook` in both), read as the reader (`src/lib/chat-books.ts`, `ChatModel.loadBooks`), so a book private to someone else stays a link. The words both apps show are in `src/domain/chat.ts` and `ios/Aurora/Domain/Chat.swift`. |
| Quotes | `quotes` | A passage (1,000 characters at most), an optional note, a place (percent plus a chapter or page label) and who sees it: `shelf` (whoever `app.visible_readers()` lets see your library) or `private`. Typed, pasted or scanned on a book's page, or selected in the iPhone reader (`source`). `quotes_select` hides a shared quote from anyone reading the book who hasn't reached its percent (`app.my_book_positions()`, which matches editions and counts a club's current book as being read); the apps cover quotes from books the viewer hasn't started. `book_quotes()` feeds a book's page, `reader_quotes()` a profile (three pinned first). Highlights are not stored here: they are the reader's own marks (the row below). Reported quotes go to operators. A quote can be shared as a picture: `POST /api/v1/quote-card` draws it (`src/lib/quote-card.tsx`, square or tall, Night or Paper) from the text it is sent and stores nothing, so the reader can share a selection without saving it. Posting a quote to a club makes an ordinary comment at the quote's percent. Reading moments are shared the same way: `POST /api/v1/share-card` draws a finished book, a streak, a club's current or next pick, a year in books (imported finishes count), a month in books or the reader portrait from the reader's own rows under RLS (`src/lib/share-cards.ts` loads, `src/lib/share-card.tsx` draws, `src/domain/share-card.ts` words it; iPhone `ShareCardSheet`). The month in books is the monthly wrap: the reader picks one of the last twelve months, up to four of its numbers (books finished, pages, time listened, days read, longest streak, biggest day, top rated book) and whether its covers show; `GET /api/v1/month-wrap` lists the months with what each number would say, so the website's picker on Stats and the iPhone's `MonthWrapSheet` offer the same choices (`src/domain/month-wrap.ts`, `ios/Aurora/Domain/MonthWrap.swift`). Books count by finish date, imports included; pages, time and days only from what was logged. Every picture carries bookworms.live and never the reader's name, and a club picture shows a meeting's time, never its place. The friends feed reads `quotes` under the same policy, one line per friend, book and day. |
| Reader marks | `annotations` | The highlights, notes, bookmarks and saved words a reader makes in the iPhone reader, kept with their account so they follow them to another device. Private: owner-only policies, no sharing (sharing a passage is a saved quote). A mark holds a place (`chapter_index`, `char_offset`, `length`) and, for a highlight or saved word, the passage (2,000 characters at most); 5,000 live marks a book file. It belongs to a book file by `book_key` (the file's own identifier) and carries `book_id` when that file is linked to a catalog book, which is how `my_book_marks()` lists "Your highlights" on a book's page (any edition; highlights and notes only). Devices agree by last change: the phone makes the id, `updated_at` is the reader's clock and `app.annotations_guard()` skips a write older than the row; removing a mark empties the row and sets `deleted_at` (no delete grant) so other devices hear of it; `synced_at` is the server's clock and `annotations_since()` pages what a device is missing. The phone keeps its own file per book (`AnnotationStore`) and `AnnotationSync` pushes and pulls (after a change, when the app comes forward, on sign-in); Settings > Reading can turn it off for that iPhone. The website edits a highlight's note and removes highlights (`src/app/(app)/books/mark-actions.ts`), stamped after the last change so they win. |
| Exact place | `reading_places` | Where a reader is in each ebook or comic file, for their other devices: a chapter and character, or a comic's page, with the percent for a copy it doesn't fit. Owner-only policies, no delete grant, 20,000 rows a reader. `app.reading_places_guard()` skips a write older than the row. In "Download my data" as `reader_places` |
| Club activity | `book_rounds`, `round_nominations`, `round_ballots`, `polls`, `poll_options`, `poll_votes` | Rounds go nominating → voting → closed via `advance_round()`, which takes the step the caller saw (a repeat tap does nothing), won't close a vote between several books before anyone has voted, tallies Borda points (`round_results()`; books with as many points go by the better lowest ranking, then by 1st places, then by who was nominated first, and a closed round keeps its winner on top) and adds the winner to `club_books`. An admin can go from voting back to nominating with `reopen_nominations()`: the books stay and the ballots go, since the books can change. Ballots are private; totals appear only once closed, and until then `round_votes_in()` tells members how many have voted, never who. Leaving the club takes your ballot out of a round that's still open. What the page says at each step (who has nominated, what comes next, what won) is worded once per app: `src/domain/book-vote.ts` and `ios/Aurora/Domain/BookVote.swift`. The winner leads the page for a week. Polls are created with `create_poll()`; single-choice votes replace the previous one. |
| Club library | `club_library_books` (+ `books.standard_ebooks_id`, `librivox_id`) | The club's books in one place (`/clubs/:id/library`, `ios/Aurora/Clubs/ClubLibraryView.swift`): the ones in `club_books`, which each member opens from their own copy, and free ones anyone in the club can open. Any member adds a book, only one with a Standard Ebooks or LibriVox edition (out of copyright in the US; a Project Gutenberg number alone doesn't count); whoever added it or an admin takes it off. `GET /api/v1/books/free` searches, `POST /api/v1/clubs/:id/library` looks the free editions up (`ensureFreeEdition()`) and adds. A row is a pointer: never a file, where a member keeps theirs, or which books they have. `reason` leaves room for books an author lets a club share. `src/domain/club-library.ts` words it, mirrored in `ClubLibrary.swift` |
| Borrowed book files | `shared_files`, `shared_file_clubs`, `file_readers`, `file_requests`; `app.book_lending`, `app.book_lending_clubs` | A member shares a file with a club from their own iCloud, and that is one copy: a club has as many copies of a book as members sharing it, and no number is kept. A clubmate opens it straight from there: `open_book_file` takes whichever copy is free (`app.copies_for`) and says whose it is and where, `keep_book_open` every few seconds holds it and says when to close, `close_book_file` lets go, and a minute of silence does too. The owner opening their own takes it back from whoever has it. To read offline a clubmate asks (`ask_for_offline`, 1, 3 or 7 days), the owner answers (`answer_offline_request`), and `take_book_offline` starts the days; that copy is out for everyone until they pass or `return_book_file`. No client writes these tables. `club_book_files` and `my_book_lending` read. Leaving, a block, unsharing and the switch close a borrowed book. A share ends for good when its owner leaves the club or takes the book out of their library, and `my_shared_books` lists them all in Settings ("Books you share"). Who has a copy is named only to those who may see that person's reading (`app.who_has_it`). The switch (`operator_set_book_lending`, `operator_set_club_lending`, on `/reports`) is off, chosen clubs, or every club, which is how it starts. `src/domain/book-lending.ts` words it, mirrored in `BookLending.swift` |
| Club wishlists | `club_wishlists` (+ `round_nominations.from_overlap`), `app.club_wishes()` | A member opts in per club, bringing their Want to read list or one custom shelf. `app.club_wishes(p_club)` is the one answer to "what does this club want, as far as I may see it": a book shows when somebody who wants it lets you see their shelf (`app.my_people()`), or when at least two people besides you want it. So a hidden shelf only adds to a book several want, and what it alone wants is never shown; private copies (`app.shared_copies()`) and blocked people never count. `club_wishlist_overlap()` returns the books two or more members want (you included), ranked by how many; `club_wishlist_books()` returns all of them, newest first. Editions match on Open Library work id, then title (subtitle dropped) + first author's surname (`app.book_title_key`). The page's rows ("You might like these", with the reason from what you've read, and "Jonah wants to read") are made once in `src/domain/club-wishlists.ts` + `src/lib/club-wishlists.ts`: the website page draws them, the iPhone reads `GET /api/v1/clubs/:id/wishlists`, and both use Discover's cards. "Want to read" on a card there also puts the book on the shelf you brought (`put_on_club_wishlist()`). Until voting opens, the Next book vote page shows `club_vote_books()` (your own wishes too, most wanted first, then each member's in turn) and an admin starts the round with the ones they pick: `start_round()` is the only way a round starts, on both apps. A picked book on one list is the admin's own nomination, up to the number each member gets; one on more lists is the club's (`from_overlap`), with no name on it. While nominations are open each member can nominate from the same list. Admins can also add the top overlaps to a round with `nominate_wishlist_overlaps()`. Books put in that way don't use up the admin's own nominations (`from_overlap`). A round closed with no votes shows its book as "Chosen without a vote", without points. |
| Notifications | `notifications`, `push_devices`, `user_settings.notify` / `time_zone` | Written by triggers, spoiler-safe, folded per discussion. In-app list and badges on both apps, iPhone push (APNs) and email (Resend) sent by `/api/v1/notifications/deliver`. See `docs/notifications.md`. |
| Competition | `user_settings.league_joined_at`, `league_results`, `duels`, `club_quests`, `club_quest_members` (+ `progress_events.recorded_at`) | All scored in pages read (`app.competition_pages`: percent moved x page count, 400 a book a day, furthest point only, no imports, and only logs recorded within two days of when they say they happened). The weekly friend league is opt in (`set_league_joined()`, board from `friend_league()`); duels go through `create_duel()` / `respond_duel()` / `cancel_duel()` and are listed by `my_duels()`; quests start by themselves for clubs of two or more and are read with `club_quests()`. Nothing runs on a schedule: weeks, duels and quests are settled when someone involved next syncs achievements or opens the board. |
| Moderation | `reports` (+ `blocks`, `profiles.filter_profanity`; `my_blocks()` lists your blocks, since profiles RLS hides blocked people from both sides) | Club content reports route to that club's admins; user and club reports go to operators via the service role. |

Books are added through `upsert_book()`, which matches on ISBN, Open Library or Google Books id
before inserting, so the same book added twice (or from two sources) stays one row. Search goes
through `/api/v1/books/search` (Open Library first, Google Books as fallback; optional
`GOOGLE_BOOKS_API_KEY`). Deleting a progress event rolls the shelf back to the latest remaining one.

A book's series (`books.series_*`) comes from an import, else from Hardcover or, for a book
whose audiobook is known, Audible (`src/lib/book-series.ts`): twice an hour a job
(`aurora-series-catch-up` → `POST /api/v1/books/series/catch-up`; `series_catch_up_batch()` picks
them) asks about books on anyone's shelf, each at most once a month. A book that becomes Read joins
its reader's stack of the same series by itself, or later, once its series is known: a stack is of a
series when it is named after it or when every book in it belongs to it. The database does this
(`app.series_stack()`), so neither app has to, and a book taken out of a stack stays out.
`books.series_count` is how many of the series' books are out, announced ones left off
(`booksOut()` in `src/domain/hardcover.ts`): the same job counts each series once a week, and when
the catalog gets another book of it (`series_to_count()`, `save_series_counts()`,
`app.series_counts`).

Covers come from an Open Library edition, chosen in `src/domain/covers.ts`: the reader's
language (Accept-Language), no audiobook tiles, large print or study guides, the work's own
cover when it passes, else the earliest edition (the original art). When that picture is the
Internet Archive's scan of a library's copy (dark, often with a barcode or a "Withdrawn" sticker;
Open Library notes where each picture came from), a clean picture of the same edition takes its
place if there is one: same ISBN or same record, book-shaped and not tiny. Books start with
`cover_checked_at` null; after the home or shelf page renders (and when the iPhone app calls
`POST /api/v1/books/refresh-covers`), a few unchecked books on the reader's shelf get their
cover re-picked through `refresh_book_cover()`. A book Open Library has no picture of gets
Hardcover's or Google Books' picture of the same book (`src/lib/fallback-cover.ts`: same ISBN, or
the same full title and author). A book that still has none is looked up again by a job every ten
minutes (`aurora-cover-catch-up` → `POST /api/v1/books/covers/catch-up`; `cover_catch_up_batch()`
picks them: daily in a book's first month here, weekly after that), which also checks books that
are on nobody's shelf, such as one opened from a suggestion.

A suggested book shows the cover it will have once it's added (`src/lib/suggested-covers.ts`):
the catalog's when it was checked, else the pick kept in `work_covers` (one per Open Library work
and language, the server's only), else for now the edition the search found. Works without a pick
are looked up after the page is sent, then by the same job, and checking a newly added book takes
the kept pick over instead of choosing again. On top of that, readers choose cover art
for their own copy (`/books/:id/cover`, `GET/POST /api/v1/books/:id/covers` →
`set_my_book_cover()`, stored in `user_books.cover_url`). It shows wherever their copy does:
their shelf, bookcase, book page, activity and "reading now". A club shows
`club_books.cover_url`: the club owner's cover art by default (kept in step by triggers), or
one the owner or an admin picked (`set_club_book_cover()`, `cover_chosen`); else the shared
cover. Art a reader or club picks comes from `covers.openlibrary.org` only (or a reader's own upload).

The book page (`/books/:id`; `BookDetailView` and `BookPreviewView` on iPhone) is one scroll
under a compact header: where you are and what to do next, your people, about the book, what
readers say, your copy, your reading log. What it says about the book comes from
`loadBookDetails()` in `src/lib/book-details.ts` (`GET /api/v1/books/:id/details` for the app):
the first visit looks the description up from the Open Library work, then its editions, then
Google Books, and saves it with `set_book_details()` (`books.description_source`,
`details_checked_at`); later visits read the row. Only English text counts (`isEnglish()` in
`src/domain/book-page.ts`): a work's one description can be in any language. A saved one in
another language is looked up again on the next visit (`replace_book_description()`). Subtitles follow the title:
`workSubtitle()` in `src/domain/work-language.ts` drops a translation's subtitle from an English book. Catalog facts like this are saved by the server with its own key
(`saveToCatalog()` in `src/lib/catalog-writes.ts`): readers can't call `set_book_details()`,
`replace_book_description()`, `set_book_subjects()`, `set_book_sources()` or `set_book_apple_books()` themselves. `book_people()` lists the friends and clubmates who have the book (any
edition of it), limited to readers `app.visible_readers()` lets the viewer see.

"Get a copy" on that page says where a reader can get the book as a file they own.
`loadGetACopy()` in `src/lib/book-sources.ts` (`GET /api/v1/books/:id/copies` for the app)
asks Open Library once per book for its free public-domain editions (Standard Ebooks, Project
Gutenberg, LibriVox) and its publishers, and saves them with `set_book_sources()`
(`books.gutenberg_id`, `standard_ebooks_id`, `librivox_id`, `publishers`,
`sources_checked_at`). An audiobook Open Library doesn't list comes from LibriVox's own list. Both ebook
libraries are links to a book's page: Project Gutenberg asks for that, and Standard Ebooks answers a direct link to a file with its donation page. The iPhone app also
downloads a Gutenberg ebook in one tap, through Gutenberg's catalog for reading apps (`/ebooks/<id>.opds`, `FreeEbookDownloader`), which allows it for an app that names itself with a
contact address and asks no more than a person browsing would; it asks for that with `?downloads=gutenberg`, so 1.3 and older get the link. `getACopy()` in `src/domain/get-a-copy.ts` turns that into the card:
free copies, Libby and hoopla for borrowing with a library card (plain links to their search, marked as not a purchase, so the iPhone app shows
them on every App Store; OverDrive forbids showing Libby in a web view or using its logo without written permission), store links (title-and-author searches, with a referral code where `src/domain/referrals.ts` has one) and an honest
DRM label. While Audible's link earns, its row also has a small "New to Audible?" sign-up line
(`CopyLink.offer`, website only until Amazon approves the iPhone app). No store publishes a per-book DRM flag, so only Libro.fm (always DRM-free) and
publishers known to sell without DRM get a good label; everything else says to check before
buying. Kindle, Audible and Apple Books come last, marked "Has DRM": their books only open
in their own apps, so readers log progress here by hand. Apple Books has no search page to
link to, so the first visit also asks Apple's search (`itunes.apple.com/search`) for the
book's id and saves it with `set_book_apple_books()` (`books.apple_books_id`,
`apple_books_checked_at`); a book Apple doesn't list gets no Apple Books row.
The server sends the whole card so stores and wording change without an app release.
The iPhone app shows groups marked `purchase` only on the US App Store (guideline 3.1.1(a));
free copies, and links marked `allowedEverywhere` (Apple's own store), show everywhere. Aurora stores ids and names only: a free ebook is downloaded by
the reader's own phone straight from Project Gutenberg into their own library.

"Give to Priya", in the menu on a friend's bookcase, is for a book on their want-to-read list
(never a comic). `loadGift()` in `src/lib/give-a-book.ts` checks that they are your friend and
that you can see the book there, then `giftChoices()` in `src/domain/give-a-book.ts` lists three
stores with a gift option: a print book, an audiobook and an ebook. The website shows them at
`/books/:id/give/:username`; the iPhone app asks `GET /api/v1/books/:id/gift?to=username` and
shows a sheet, on the US App Store only. Referral codes follow the same rules as "Get a copy".
Nothing is saved and the friend isn't told. It is the only other place with store links that earn.

Imports read the CSV export Goodreads, StoryGraph or Hardcover gives a reader (parsed in
`src/domain/imports.ts`, saved through `import_book()`); nobody is asked for a password or an
API key. They write `user_books` with `source` set accordingly, and no `progress_events`.
The app's own `HARDCOVER_API_TOKEN` is only for catalog lookups (search, covers, series).

## Spoiler gating

A comment is visible to you when you're a club member, it isn't from someone across a block, it isn't
hidden by an admin, and **its anchor is at or behind your position** in that book. Your position is
your shelf's `progress_percent`, or 100% if you've finished or turned `spoiler_shield` off. You always
see your own comments. Replies inherit at least their parent's anchor, and edits can only move a
comment later, never earlier. `discussion_summary()` tells the UI how many comments are still locked
without revealing them.

This is enforced in the `comments_select` policy, so it holds for every client. `src/domain/spoilers.ts`
mirrors the rule for UI copy.

A passage opens at its own end, never at the writer's logged place, and so does everything on it: its
words, its reactions and its comments. Reading a table directly shows only your own marks. The iPhone
reader sends the page on screen (`p_reached`), because the shelf hears of a page a little later; the
database counts at most 5 points past your logged place, so no app can ask for the whole book.
Ends are rounded up to 0.01 on both sides: a mark can open slightly late in another edition, never early.

The discussion page is `/clubs/:clubId/books/:clubBookId`. A new comment there says what it is about
("Page 112, where I am", other pages, another place, or a chapter) and opens at the end of that. Locked
comments show only as a count ("3 comments further ahead"), with a one-click "show everything"
that turns the shield off for that book. Other people's text passes through the profanity filter
when the viewer has it on.

## Not here yet (later work)

Porting features from the old app (prompts, ratings and reviews, badges), imports, an operator queue for user and club reports (they have no club admin to go to),
and the data migration from the old MongoDB backups.

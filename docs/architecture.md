# Architecture

## One backend, many clients

```
 Web (Next.js)  ──cookie session──┐
                                  ├──►  Supabase  (Auth · Postgres + RLS · RPCs)
 iOS app (ios/) ──bearer──────────┘          ▲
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
  forward-only, as an `in_app` progress event. Book files never leave the phone.
- **iOS audiobook player:** `ios/Aurora/Audio` plays the listener's own DRM-free audio files
  (M4B, M4A, MP3) with AVFoundation, in the background and from the lock screen. It logs the
  same way as the reader: forward-only `in_app` progress events, with `format = 'audiobook'`
  and `position_seconds`, so listening counts as listening everywhere the website and the app
  show progress. Time converts to a percent of the book through the book's text chapter list
  when the file's chapter names match it (`AudioPlace` in `ios/Aurora/Domain/Audiobook.swift`),
  so an EPUB and an audiobook linked to the same book hand the place to each other by chapter.
  Audio files never leave the phone, and nothing new is stored on the server.

## Data model (phase 1 social core)

| Area | Tables | Notes |
|---|---|---|
| Settings | `user_settings` (owner-only), `profiles.favorite_genres`, Storage bucket `avatars` | Night or Paper and the cover glow (`theme`, `backdrop_style`, `backdrop_intensity`: only you see them, picked with your page's theme in Customize your page > Theme, which is the one place for every look choice; Settings only links there), reading defaults (applied to new shelf entries by trigger), privacy: `shelf_visibility` feeds `app.can_see_reader`, `friend_requests_from` gates the friendship insert policy. A missing row means defaults. `profile_access()` tells the UI what a viewer may do. `delete_my_account()` hands owned clubs on, then deletes the auth user (App Store 5.1.1(v)). Export: `GET /api/v1/me/export`. Shelf look: `bookcase_shelf` (none, oak, walnut, white or glass boards under each row of covers) and `bookcase_keepsakes` (up to six small drawn objects standing among the books, each tied to a stamp by `app.keepsake_stamp()`). `bookcase_keepsake_spots` holds where each was put: a section key, the book it stands in front of and its order among keepsakes in the same gap (dragged there, or a shelf picked from its menu); without a spot it finds its own shelf. `profile_bookcase()` hands them to whoever can see the bookcase, without naming a private book a keepsake stands before, and leaves out any keepsake whose stamp the owner doesn't hold, so a keepsake can't be shown without earning it. `src/domain/shelf-look.ts` and `ios/Aurora/Domain/ShelfLook.swift` share the lists, the board colors and the drawings (`keepsake-art.ts` / `KeepsakeArt.swift`, our own; tests on both sides keep them and the migration in step). App icon (iPhone only, kept on the device, not in the account): eight icons in Settings → Appearance; Shelf is the app's own `AppIcon` (since 2026-12-18; the website's favicon, Apple touch icon and web-app icons are drawn from it by the same script) and the rest are alternate icon sets drawn by `scripts/app-icons.mjs` (Night, the launch icon, is kept as a picture, not drawn), listed in `AppIconChoice.swift` and in `ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES` (a test keeps the three in step). |
| People | `profiles`, `friendships`, `blocks` | Profile auto-created on sign-up. One friendship row per pair. A block hides both people from each other everywhere and ends the friendship. A reader can make a bookplate (`profiles.bookplate`, jsonb): a frame, an ink, a line drawing and up to three initials, each from a fixed list that `app.is_bookplate()` checks, so nothing is uploaded and there is nothing to moderate beyond a short list of refused initials. Whoever can read the profile row can read it. It stands in for a missing photo on the profile and guestbook notes, sits beside a photo, and is stamped beside bookworms.live on the reader's own share pictures. `src/domain/bookplate.ts` and `ios/Aurora/Domain/Bookplate.swift` share the lists, the layout numbers and the drawings' paths (Lucide, ISC; a test on each side keeps them in step). |
| Clubs | `clubs`, `club_memberships`, `club_invites` | Invites expire (default 7 days, max 90), have a use limit, a role, and can be revoked. Only the owner can mint admin invites. A club can have a look: an emblem (`clubs.emblem`, a bookplate checked by the same `app.is_bookplate()`, so nothing is uploaded) and a motto (`clubs.motto`, one trimmed line of at most 60 characters). The owner and admins set them in club settings (the existing admin update policy); members read them, and `preview_club_invite()` returns them to someone holding an invite code. The motto prints on the plate's paper in the emblem's ink, which is the club's color. They show on the club's page, its card on the Clubs list and Home, the invite page and the club's share pictures (stamped with the emblem instead of the sharer's bookplate). `src/domain/club-look.ts` and `ios/Aurora/Domain/ClubLook.swift` share the rules; both platforms read the two columns in a separate query that tolerates their absence. |
| Reading | `books`, `user_books`, `progress_events`, `club_books` | `books` is shared metadata only (Google Books / Open Library / Hardcover ids). Progress is an append-only log in pages, percent or audio seconds, normalised to a percent. The latest event updates the shelf. Any log can carry `minutes` (time read: from the reading timer or typed in). |
| Reading timer | `reading_timers` (one row a reader) | A clock for reading anywhere, kept on the account so the website and iPhone show the same one. `start_reading_timer(p_user_book)` (replaces a running one), `pause_reading_timer()`, `resume_reading_timer()`; the row is deleted when the log it fills in is saved, or on Discard. Elapsed = now (or `paused_at`) - `started_at` - `paused_seconds`. iPhone mirrors it on the Lock Screen and in the Dynamic Island (Live Activity `ReadingTimerAttributes`; Pause/Resume run `ToggleReadingTimerIntent`). |
| One entry per book | `books.merged_into`, `app.find_book()`, `app.join_books()`, `app.book_joins`, `app.books_kept_apart` | A book has one row in `books`, whichever edition each reader has, so its readers, clubs and quotes meet. Every way of adding one (`upsert_book()`, `import_book()`) looks by exact id first, then by title and author: accents, apostrophes and ½ / 1/2 don't matter; a different author, subtitle, series number, a box set or graphic novel, or a very different length keeps two books apart, and anything uncertain stays apart. `match_books()` applies the same rules to search results ("In your library"). Entries already split are joined, never deleted: the joined row points at the kept one through `merged_into`, its ids and old `/books/:id` links lead there, rows saved against it go to the kept one (`a_current_book` triggers), and `app.book_joins` keeps what moved so `app.unjoin_books()` can take it back. A nightly pass (`aurora-join-split-books`) joins pairs that only become recognizable later. A pair is left alone when one reader, club or vote has both. Comics keep to Metron's ids. An edition's own cover and length live on the reader's copy (`user_books.cover_url`, `total_pages`). Never insert into `books` directly. |
| Private books | `user_books.private`, `app.hidden_copies()`, `app.hidden_books()`, `app.keeps_private()` | A copy switched to Private (More on the book's page, both platforms) is seen only by its owner: the shelf row, its progress logs, shelves, quotes, Reading now, cheers, buddy-read percent, Top 8, profile page picks, a book's readers, the book page's shared quotes, the portrait's genres and series, and club wishlist overlap all leave it out (RLS policies plus the definer functions). Friend notes never give it away either: a private copy stamps nothing on `friend_notes` (no `outcome`, no `reached_at`), so the sender sees what they would if the book weren't on the shelf; the reader still gets the note, and `app.friend_note_reached` remembers that they were told. Weekly picks leave private books out of what is sent to the model. It still counts in numbers others can see (streak, books this year, goal, stamps, portrait, leaderboards), the way StoryGraph hides a book but keeps it in stats, so `reader_summary()` and `club_leaderboard()` are security definer. Share pictures never show a private book's cover or title, and the finished-book picture is refused for it. Both platforms read `private` in a separate call that tolerates the column's absence. |
| Streak fixes | `streak_fixes`, `fix_streak_day(p_day, p_tz)`, `unfix_streak_day(p_day)` | "Missed a day?" on Stats: mark a day from the past 7 as read when you read but forgot to log. Up to 4 fixed days in any 30 (`app.streak_fix_limits()`). A fixed day only keeps streaks going (current and longest everywhere, the On a roll stamp, the streak and month pictures); it adds no pages, reading days, rings, league or duel points. Rows are owner-only; others see only the streak number. `src/domain/streak-fix.ts` and `ios/Aurora/Domain/StreakFix.swift` share the rules (a test keeps them and the migration in step). |
| Book tags | `book_tags` | Your own short labels on a copy ("comfort read", "borrowed from Mom"). Private: only the owner can read or write them (RLS), and they are not on profiles, friends' bookcases or share pictures. Up to 10 a copy, 24 characters each, one tidy line; other capitals are the same tag. `my_book_tags()` answers every copy's tags in one object. They show on the book's page (a Tags row in More, ribbons under the title) and narrow the Library to one tag (`/shelf?tag=`, the Library menu on iPhone). `src/domain/book-tags.ts` and `ios/Aurora/Domain/BookTags.swift` share the rules; both platforms read tags in a separate call that tolerates the table's absence. |
| Finish moment | `user_settings.finish_moment` | What plays when you finish a book today: a quiet Finished stamp with the date (the default), the stamp with confetti, or nothing. Chosen in Settings (Appearance on the website, Finishing a book on iPhone) and saved on the account; the buzz as it lands is per iPhone. It plays for "I finished it", logging to the end and switching to Read today, not for a book shelved as read before or a single comic issue; in the iPhone reader it waits until the book is closed. The website watches the copy on the book's page (`FinishWatcher`) and draws on the page body; the iPhone app plays from `FinishMoment.shared` over the app's root. It never takes a tap or the focus, reduced motion gets a still stamp and no confetti, and screen readers hear "Finished". `src/domain/finish-moment.ts` and `ios/Aurora/Domain/FinishMoment.swift` share the rules and the same fixed confetti; both read the choice in a separate call that tolerates the column's absence. |
| Club superlatives | `clubs.superlatives`, `club_superlatives()` | A few friendly titles a club hands out for its last 90 days: Conversation starter (comments), Meeting regular (said going to meetings already held), Sees books through (club books finished), Page turner (pages read) and Tastemaker (nominations the club voted in). Off until the owner or an admin flips the switch in club settings. Only firsts are named: a title needs a minimum amount and a real lead, two members can share one, three or more level means nobody holds it, a club of fewer than three hands out none, and there is never a title for doing least. Nothing is stored; `club_superlatives(club)` counts on read and answers one json object. Nothing new is revealed: the two reading titles only count members whose reading the club's quests count and are shown only to people allowed to see the holder's reading, and a title whose holder is in a block with the viewer is left out. They show in the People part of the club's page; `src/domain/club-superlatives.ts` and `ios/Aurora/Domain/ClubSuperlatives.swift` share the names and wording, and both ask in a separate call that tolerates the function's absence. |
| Library card | no storage | One picture of your own page to share: your bookplate, your name and @handle, your reader portrait's headline, the year you joined, how many books you've finished and your Top 8's covers, with your page's address at the foot. It is the one share picture that names its reader, so a "Show my name" switch sits on it: off, the card drops the name, the handle and the page address, leads with the portrait's headline and carries only bookworms.live. Drawn by `POST /api/v1/share-card` (`kind: "library_card"`, `named`) like the other pictures, from the reader's own rows, so nothing new is stored or revealed; the portrait and the Top 8 are extras that can be missing. The button is on your own profile (`LibraryCardShare`, iPhone `LibraryCardSheet`); `src/domain/share-card.ts` and `ios/Aurora/Domain/ShareCard.swift` share the wording. The iPhone app also opens `bookworms.live/people/<username>` links on that person's page once the site lists that path for the app (it doesn't yet). |
| Meetings | `meetings`, `meeting_rsvps` | Stored in UTC with the organiser's IANA timezone for display and `.ics` (`/clubs/:id/meetings/:id/ics`, membership enforced by RLS). Times are typed in the organiser's zone and converted in `src/domain/meetings.ts`. |
| Home | `user_settings.home_order`, `home_hidden` | Arrange Home: the reader's order for Home's cards (current, league, friends, week, also, clubs, next) and the ones switched off; empty means the usual Home. The greeting, the news (cheers, New for you) and the first-day cards aren't on the list: with Continue reading first it sits right under the greeting, ahead of the news and the short strips (`homeLead` / `HomeArrangement.lead`); with another card first the news stay under the greeting. `src/domain/home-arrangement.ts` and `ios/Aurora/Domain/HomeArrangement.swift` hold the rules (a card never placed goes after the card it usually follows; where two cards fit side by side, full-width cards get a row and the others pair up in order). On iPhone the usual order with every main card showing keeps the layout tuned for it; any other arrangement uses the rows. The iPhone remembers the last arrangement in `UserDefaults` (`home.arrangement`) so Home opens in it. |
| Goals | `reading_goals` (a year in books), `reading_measure_goals` (a year in pages or hours), `user_settings.daily_goal_pages`, `daily_goal_unit` (pages or minutes), `daily_goal_minutes`, `week_days_goal` | One goal a year: saving one kind removes the other (triggers), and a books goal stays in `reading_goals` so older apps keep working. Progress is never stored: `reader_goal(p_user, p_year, p_tz)` works it out for whoever `app.can_see_reader` allows (books finished, comic issues aside; pages read plus listening counted as pages; whole hours of logged minutes, where audiobook listening counts its own time; imports never count toward pages or hours), and the Goal getter and Overachiever stamps use the same numbers. `set_reading_goal(p_year, p_unit, p_target)` saves or (null target) removes it. The rings are worked out on the website (`src/domain/rings.ts`): pages or minutes a day (`daily_goal_unit`), and the reader's own number of reading days a week (1 to 7, default 5; the Regular stamp stays at 5). `/api/v1/stats` sends `yearGoal` (any unit) and keeps `goal` for a books goal, which older iPhone apps read. In December it also sends `upcomingGoal` (next year and the goal set for it so far), so next year's goal can be set ahead on the website and iPhone (`upcomingGoalYear` in `src/domain/stats.ts`, `UpcomingGoal.year(on:)` in Swift); with no goal this year, the goal cards offer next year's instead. |
| Comics | `books.comic_kind` (issue / collected / graphic_novel / manga), `issue_number`, `metron_id`, `metron_series_id` | A comic is a book with a kind. Single issues come from Metron (`src/lib/metron.ts`, needs `METRON_USERNAME` + `METRON_PASSWORD` or `METRON_API_TOKEN`; 20 requests a minute shared by everyone, so responses are cached a day and each issue is saved once through `upsert_comic()`). Trades, graphic novels and manga come from the normal ISBN search; `set_book_comic_kind()` marks them. `mark_books_read()` catches up on a run. Single issues don't count as books (goal, profile, leaderboard, Bookworm achievement: `app.counts_as_book`); their pages still count and stats show them as issues. |
| Chapters | `book_chapters` (+ `books.audible_asin`, `audio_seconds`) | Two lists per book, metadata only: `text` (chapter starts as a percent, measured by the iPhone reader or typed in) and `audio` (starts in seconds, from Audnexus by Audible ASIN or typed in). Written only through `set_book_chapters()` by people reading the book. `src/domain/chapters.ts` matches the lists by title so audiobook time, chapter, page and percent convert into each other. |
| Discussion | `comments` | Anchored to a percent (and optional chapter label). Tagging a comment with a chapter anchors it at that chapter's end. |
| Quotes | `quotes` | A passage (1,000 characters at most), an optional note, a place (percent plus a chapter or page label) and who sees it: `shelf` (whoever `app.visible_readers()` lets see your library) or `private`. Typed, pasted or scanned on a book's page, or selected in the iPhone reader (`source`). `quotes_select` hides a shared quote from anyone reading the book who hasn't reached its percent (`app.my_book_positions()`, which matches editions and counts a club's current book as being read); the apps cover quotes from books the viewer hasn't started. `book_quotes()` feeds a book's page, `reader_quotes()` a profile (three pinned first). Highlights are not stored here: they are the reader's own marks (the row below). Reported quotes go to operators. A quote can be shared as a picture: `POST /api/v1/quote-card` draws it (`src/lib/quote-card.tsx`, square or tall, Night or Paper) from the text it is sent and stores nothing, so the reader can share a selection without saving it. Posting a quote to a club makes an ordinary comment at the quote's percent. Reading moments are shared the same way: `POST /api/v1/share-card` draws a finished book, a streak, a club's current or next pick, a year in books (imported finishes count), a month in books or the reader portrait from the reader's own rows under RLS (`src/lib/share-cards.ts` loads, `src/lib/share-card.tsx` draws, `src/domain/share-card.ts` words it; iPhone `ShareCardSheet`). The month in books is the monthly wrap: the reader picks one of the last twelve months, up to four of its numbers (books finished, pages, time listened, days read, longest streak, biggest day, top rated book) and whether its covers show; `GET /api/v1/month-wrap` lists the months with what each number would say, so the website's picker on Stats and the iPhone's `MonthWrapSheet` offer the same choices (`src/domain/month-wrap.ts`, `ios/Aurora/Domain/MonthWrap.swift`). Books count by finish date, imports included; pages, time and days only from what was logged. Every picture carries bookworms.live and never the reader's name, and a club picture shows a meeting's time, never its place. The friends feed reads `quotes` under the same policy, one line per friend, book and day. |
| Reader marks | `annotations` | The highlights, notes, bookmarks and saved words a reader makes in the iPhone reader, kept with their account so they follow them to another device. Private: owner-only policies, no sharing (sharing a passage is a saved quote). A mark holds a place (`chapter_index`, `char_offset`, `length`) and, for a highlight or saved word, the passage (2,000 characters at most); 5,000 live marks a book file. It belongs to a book file by `book_key` (the file's own identifier) and carries `book_id` when that file is linked to a catalog book, which is how `my_book_marks()` lists "Your highlights" on a book's page (any edition; highlights and notes only). Devices agree by last change: the phone makes the id, `updated_at` is the reader's clock and `app.annotations_guard()` skips a write older than the row; removing a mark empties the row and sets `deleted_at` (no delete grant) so other devices hear of it; `synced_at` is the server's clock and `annotations_since()` pages what a device is missing. The phone keeps its own file per book (`AnnotationStore`) and `AnnotationSync` pushes and pulls (after a change, when the app comes forward, on sign-in); Settings > Reading can turn it off for that iPhone. The website edits a highlight's note and removes highlights (`src/app/(app)/books/mark-actions.ts`), stamped after the last change so they win. |
| Club activity | `book_rounds`, `round_nominations`, `round_ballots`, `polls`, `poll_options`, `poll_votes` | Rounds go nominating → voting → closed via `advance_round()`, which tallies Borda points (`round_results()`) and adds the winner to `club_books`. Ballots are private; totals appear only once closed. Polls are created with `create_poll()`; single-choice votes replace the previous one. |
| Wishlist overlap | `club_wishlists` (+ `round_nominations.from_overlap`) | A member opts in per club, bringing their Want to read list or one custom shelf (works whatever their shelf privacy). `club_wishlist_overlap()` returns only books on 2+ members' lists, ranked by how many, so a book only one person wants is never shown. Editions match on Open Library work id, then title (subtitle dropped) + first author's surname (`app.book_title_key`). Admins seed a round with `nominate_wishlist_overlaps()`; those nominations don't use up the admin's own. |
| Notifications | `notifications`, `push_devices`, `user_settings.notify` / `time_zone` | Written by triggers, spoiler-safe, folded per discussion. In-app list and badges on both apps, iPhone push (APNs) and email (Resend) sent by `/api/v1/notifications/deliver`. See `docs/notifications.md`. |
| Competition | `user_settings.league_joined_at`, `league_results`, `duels`, `club_quests`, `club_quest_members` (+ `progress_events.recorded_at`) | All scored in pages read (`app.competition_pages`: percent moved x page count, 400 a book a day, furthest point only, no imports, and only logs recorded within two days of when they say they happened). The weekly friend league is opt in (`set_league_joined()`, board from `friend_league()`); duels go through `create_duel()` / `respond_duel()` / `cancel_duel()` and are listed by `my_duels()`; quests start by themselves for clubs of two or more and are read with `club_quests()`. Nothing runs on a schedule: weeks, duels and quests are settled when someone involved next syncs achievements or opens the board. |
| Moderation | `reports` (+ `blocks`, `profiles.filter_profanity`; `my_blocks()` lists your blocks, since profiles RLS hides blocked people from both sides) | Club content reports route to that club's admins; user and club reports go to operators via the service role. |

Books are added through `upsert_book()`, which matches on ISBN, Open Library or Google Books id
before inserting, so the same book added twice (or from two sources) stays one row. Search goes
through `/api/v1/books/search` (Open Library first, Google Books as fallback; optional
`GOOGLE_BOOKS_API_KEY`). Deleting a progress event rolls the shelf back to the latest remaining one.

Covers come from an Open Library edition, chosen in `src/domain/covers.ts`: the reader's
language (Accept-Language), no audiobook tiles, large print or study guides, the work's own
cover when it passes, else the earliest edition (the original art). Books start with
`cover_checked_at` null; after the home or shelf page renders (and when the iPhone app calls
`POST /api/v1/books/refresh-covers`), a few unchecked books on the reader's shelf get their
cover re-picked through `refresh_book_cover()`. A book Open Library has no picture of gets
Hardcover's or Google Books' picture of the same book (`src/lib/fallback-cover.ts`: same ISBN, or
the same full title and author). A book that still has none is looked up again by an hourly job
(`aurora-cover-catch-up` → `POST /api/v1/books/covers/catch-up`; `cover_catch_up_batch()` picks
them: daily in a book's first month here, weekly after that). On top of that, readers choose cover art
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
the first visit looks the description up from the Open Library work, then Google Books, and
saves it with `set_book_details()` (`books.description_source`, `details_checked_at`); later
visits read the row. Catalog facts like this are saved by the server with its own key
(`saveToCatalog()` in `src/lib/catalog-writes.ts`): readers can't call `set_book_details()`,
`set_book_subjects()`, `set_book_sources()` or `set_book_apple_books()` themselves. `book_people()` lists the friends and clubmates who have the book (any
edition of it), limited to readers `app.visible_readers()` lets the viewer see.

"Get a copy" on that page says where a reader can get the book as a file they own.
`loadGetACopy()` in `src/lib/book-sources.ts` (`GET /api/v1/books/:id/copies` for the app)
asks Open Library once per book for its free public-domain editions (Standard Ebooks, Project
Gutenberg, LibriVox) and its publishers, and saves them with `set_book_sources()`
(`books.gutenberg_id`, `standard_ebooks_id`, `librivox_id`, `publishers`,
`sources_checked_at`). `getACopy()` in `src/domain/get-a-copy.ts` turns that into the card:
free copies, store links (plain title-and-author searches, no affiliate codes) and an honest
DRM label. No store publishes a per-book DRM flag, so only Libro.fm (always DRM-free) and
publishers known to sell without DRM get a good label; everything else says to check before
buying. Kindle, Audible and Apple Books come last, marked "Has DRM": their books only open
in their own apps, so readers log progress here by hand. Apple Books has no search page to
link to, so the first visit also asks Apple's search (`itunes.apple.com/search`) for the
book's id and saves it with `set_book_apple_books()` (`books.apple_books_id`,
`apple_books_checked_at`); a book Apple doesn't list gets no Apple Books row.
The server sends the whole card so stores and wording change without an app release.
The iPhone app shows groups marked `purchase` only on the US App Store (guideline 3.1.1(a));
free copies, and links marked `allowedEverywhere` (Apple's own store), show everywhere. Aurora stores ids and names only: a free ebook is downloaded by
the reader's own phone straight from the publisher's site into their own library.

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

The discussion page is `/clubs/:clubId/books/:clubBookId`. New comments default to the writer's
own position; they can lower it to talk about earlier parts, or add a chapter label. Locked
comments show only as a count ("3 comments further ahead"), with a one-click "show everything"
that turns the shield off for that book. Other people's text passes through the profanity filter
when the viewer has it on.

## Not here yet (later work)

Porting features from the old app (prompts, ratings and reviews, badges), imports, an operator queue for user and club reports (they have no club admin to go to),
and the data migration from the old MongoDB backups.

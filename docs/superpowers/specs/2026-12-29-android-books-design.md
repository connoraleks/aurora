# Book Worms for Android: books and reading

Status: approved by Connor, December 29, 2026. The stage before it is `2026-12-28-android-base-design.md`, which decides how the whole Android app is put together. Nothing here changes that.

## What this is

The second stage of the Android app. When it's done, someone can keep all their reading in it: open a book, log where they are, find and add books, arrange their Library, and see their stats and goals. It covers every line of `src/domain/app-features.ts` with the stage `books`: 70 on December 29, 2026.

**Why now:** it is next in the order Connor approved, and it is the first stage that makes the app useful to somebody.

## Goals

- Everything on the list below can be done on Android with the same result as on the iPhone, because both write the same rows through the same database functions.
- The two apps never show different numbers for one book.
- The first people can try the app after part 2, not at the end of the stage.

## Not in this stage

- Friends, clubs, messages, notifications and profiles. Where the iPhone's book page or Home shows people, Android leaves that card out until the people stage.
- Opening a book's file. Where the iPhone shows Continue for a book on the phone, Android shows Log progress and I finished it, as the iPhone does for a book without a file.
- Widgets, the timer on the lock screen, and sharing a screenshot into the app from Audible. They are in "Android's own surfaces".
- Keeping a log made without a connection to send later. The iPhone app can't do that today, so neither does Android. The sheet stays open with what was typed and says why it wasn't saved.
- Changes to the iPhone app, the website's pages or the database.

## What would make it a failure

- Logging takes more taps than on the iPhone.
- A change looks saved and isn't.
- Something can only be reached by holding or dragging, so many people never find it.

## Approaches

| Way | For | Against |
| --- | --- | --- |
| All of it in one pull request | One review | Weeks before anyone can try anything, and far too much to check at once |
| **Four parts, in the order a reader meets them** (my pick) | Each part is usable, tested and compared with the iPhone by itself | Buttons for later parts have to stay hidden, so some pages gain things over time |
| One screen at a time, across all areas | Small pieces | Half-finished paths: a search that can't add, a page that can't log |

## The four parts

Each is one pull request that Connor merges.

### 1. A book and your place in it (18)

`book-page`, `log-progress`, `log-note`, `book-status`, `finish-date`, `finish-moment`, `reading-log`, `chapters`, `rate-review`, `reader-reviews`, `edit-details`, `spoiler-shield`, `private-book`, `remove-book`, `home-continue`, `home-also-up-next`, `audible-screenshot`, `reading-timer`

- Tapping a cover in Library or on Home opens the book's page: header, state card, About this book, More, in the iPhone's order.
- Log progress is one sheet for every format, by page, percent, chapter, time left or time listened, with a note and the time read. It opens on the way that suits the format.
- Home shows the book you're in with Log progress, then the others you have going and what's next.

### 2. Finding and adding books (16)

`search`, `add-from-search`, `add-by-hand`, `already-read`, `author-page`, `favorite-author`, `discover`, `more-like-this`, `awards`, `book-awards`, `ask-friends-to-pick`, `get-a-copy`, `library-card-borrow`, `comic-details`, `import-library`, `getting-started`

- Search is one box for your own books, the catalogs, authors and comics. People, clubs and pages of the app that don't exist yet join it as their stages arrive.
- Someone new gets the first steps on Home, and can bring their books from Goodreads, StoryGraph, Hardcover or Audible.

**After this part the first testers can start.**

### 3. The whole Library (20)

`library-search`, `library-group`, `library-sort`, `library-filter`, `library-views`, `library-fold`, `own-shelves`, `shelf-add-books`, `own-order`, `stacks`, `stack-series`, `series-shelf`, `bookcase-look`, `keepsakes`, `library-select`, `library-undo`, `book-menu`, `tags`, `cover-art`, `export-library`

- The two rows Connor picked stay: My books / Discover and +, then the shelf's name, search and one options button.
- Covers, spines and list; shelf styles and keepsakes; own order, stacks and shelves.

### 4. Stats, goals and sharing (16)

`home-week`, `arrange-home`, `stats`, `history`, `books-in-numbers`, `streak-fix`, `goal-year`, `goal-daily`, `goal-books`, `goal-more`, `finish-by`, `share-stats`, `save-quotes`, `share-quote`, `share-book`, `save-share-picture`

- Finish times and reading speed (pull request 563) join this part once they are in the iPhone app.
- Share pictures are drawn by the website already, so Android shows and shares the same ones.

## What is different on Android

| On the iPhone | On Android | Why |
| --- | --- | --- |
| Hold a cover for its menu | The same, and the same choices are always behind a visible ⋯ on the book's page | Holding is easy to miss |
| Swipe a row for its actions | The same, with the choices in the row's menu too | Nothing may depend on a swipe |
| Apple's date, photo and share sheets | Android's own | They are what people know, and the photo picker needs no permission |
| A screenshot of Audible is read by Apple's text recognition | Read on the phone by Tesseract, the open-source reader the website already uses | See below |
| "Undo" at the bottom after a move | The same, above the tabs | |
| Leaving a form with something typed asks first | The same, for Back as well | Back closes sheets on Android |

**Reading screenshots.** The feature list says "Google's on-phone library" (ML Kit). Google's own page about it, read December 29, 2026, says it sends Google the phone's model, an identifier for each installation, and usage figures, and names no way to switch that off (https://developers.google.com/ml-kit/android-data-disclosure). It doesn't list the picture or its text among them. Our privacy page only promises that screenshots are read on the device and not uploaded, so ML Kit could be allowed, but it would tell Google about our readers' phones for one small feature. So Tesseract is tried first, on made-up pictures laid out like Audible's player in its light and dark versions. If it misreads times the website gets right, the choice goes to Connor. The feature list's line is corrected in part 1.

## When something goes wrong

- **No connection:** the last copy of your books and stats still shows, with the line saying it may be out of date. A book's page shows what that copy knows (cover, place, status) and says the rest couldn't be loaded. Saving says there's no connection and keeps what you typed.
- **A save fails:** what changed on the screen goes back, and the app says so. Nothing looks saved until the database has said yes, or it is put back visibly.
- **Saved twice:** a second tap while a save is running does nothing. When the answer to a save was lost, the app reloads the book before it lets you try again, so a log isn't written twice.
- **Progress going backwards:** allowed, as on the iPhone. A lower place saves and can be undone in the reading log.
- **A catalog doesn't answer:** the rest of the results show, with a line naming what's missing.
- **The book was joined with another, or removed on another device:** the page follows the join, or says the book is no longer in your library.

## How it is checked

- Every shared rule this stage needs gets a case file made by the website's code (`npm run cases`) before its Kotlin is written: durations and chapter times, the log's summary and percent, chapters merged from text and Audible, search matching, book tags, series and shelf order, shelf looks and keepsakes, month wrap, streak fix, goals and pace, share-picture choices.
- Rules that exist only in Swift (`FinishPlan`, `YearGoal`, `ReadingHistory`, `SearchMatch` and a few more) are checked first for the website function that gives the same answer under another name. Where there is none, their Swift tests are ported with them.
- Screens are drawn and compared without a phone, as in the base.
- The run on the simulated phone grows with each part: log a book by page, finish it and undo it; search and add; import a small file; make a shelf and move a book; set a goal.
- Each part ends with its screens beside the iPhone's in one picture, attached to the pull request's message. Connor doesn't have to OK pictures before a part is built, because the look was settled in the base. The exception is a screen that can't look like the iPhone's: that is shown first.
- After part 4, both apps are compared screen by screen for the whole stage.

## Done means

- Every line above says `android: true`, and the check that lists what the iPhone reads and Android doesn't has nothing left for these areas.
- Each part passes the Android checks, the simulated phone and the contrast, 48-point and largest-text checks from the base.
- The part's own fresh-eyes review has no open finding that a reader would notice.

## Testers

Google Play's internal test needs no finished store page and can start at once, for a small group of trusted people. The closed test that a new personal account has to run before going public is separate: at least 12 testers for 14 days in a row (https://support.google.com/googleplay/android-developer/answer/14151465, read December 29, 2026). It comes at the end, as planned.

Before the first tester gets the app, after part 2:

- **A Google Play developer account** (Connor).
- **The key that signs the app**, as a GitHub secret with a copy for Connor.
- **Crash and error reports for Android** by the rules in `AGENTS.md`, built from a short list and never scrubbed, with the privacy policy and Google Play's data answers updated first.
- **One real sign-in** with Google and one with Apple, on a real Android phone. The first tester can do both.

## Left to the builder

File and class names; how `Backend` is split once it grows (by area, still one door to Supabase); how long pages are kept on the phone; which Tesseract build is used; the order of work inside a part.

Things to know:

- `Places` keeps only the open tab when Android closes the app. Part 1 adds the first page that opens, so it has to add pages to what is saved.
- Books are added only through `upsert_book()`, `import_book()` or the website's routes, never straight into `books`.
- A cover is always asked for the shared way (AGENTS.md, covers). Part 1 also brings the small copies of covers that the base left out.
- The iPhone's finish moment, share sheet and book page read "is this mine, is it private" before offering anything to share. Android must ask the same.

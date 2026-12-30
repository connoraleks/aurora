# Book Worms for Android: people and clubs

Status: waiting for Connor's approval, written December 30, 2026. The stages before it are `2026-12-28-android-base-design.md`, which decides how the whole Android app is put together, and `2026-12-29-android-books-design.md`. Their rules still hold.

## What this is

The third stage of the Android app, and the largest: friends, clubs, messages, notifications, your own page and Settings. It covers every line of `src/domain/app-features.ts` with the stage `people` (83 on December 30, 2026) and the two lines the books stage left: `finish-times` and `get-a-copy`.

**Why now:** it is next in the order Connor approved. A book club is what Book Worms is for, so this is the stage after which somebody with an Android phone can be a full member of one.

## Goals

- A club can have members on both phones, and nobody can tell from the club who has which.
- Everything listed below has the same result as on the iPhone, because both apps write the same rows through the same database functions.
- Spoilers stay hidden by the database, exactly as they are now. Android never receives a comment it then hides.
- Reporting, blocking and deleting your account work from the first part that needs them, because Google Play asks for all three.

## Not in this stage

- Opening a book's file. So a club's shared files (`club-lending`, `club-share-file`), comments made on a passage while reading, and reading a classic from the club's library wait for the reader stage. Passages others commented on do show in the discussion, as on the website.
- Google Wallet, Home Screen widgets, the app's icon choices and actions held on the icon. They are in "Android's own surfaces".
- Joining the store page, the invite page's "get the Android app" and the switch from "no Android app needed" on the website. They come with the release.
- Changes to the iPhone app or to the website's pages, except the privacy page (what Google receives), the support page (Android's words) and the file that lets links open in the app.

## What would make it a failure

- Somebody blocked can still reach the person who blocked them, from any screen.
- Something private shows: a private book, a hidden shelf, a spoiler, or who is reading when they chose not to say.
- A message is lost, or sent twice.
- A club needs an iPhone for something, such as starting the next book or closing a vote.

## Approaches

| Way | For | Against |
| --- | --- | --- |
| Clubs first, then everything else | The heart of the app comes soonest | A club page leads to people, their pages and messages in nearly every row. Much of it would lead nowhere for weeks of work |
| Show everything first, add what you can do afterwards | Every page exists early | Pages you can only look at. Nobody could use one part by itself, and Google Play's safety rules would be broken in between |
| **Seven parts, each a finished area, in the order they need each other** (my pick) | Each part can be used, tested and compared with the iPhone by itself | Rows and buttons for later parts stay out until their part, so some pages gain things over time |

## The seven parts

Each part is one or more pull requests, which merge by themselves once their checks pass. Share pictures come with the page they are made from: a friend's in part 2, your portrait and library card in part 3, a club's in part 4, a vote's in part 5.

### 1. Settings and your account (16)

`settings`, `privacy`, `strong-language`, `finish-moment-choice`, `icon-size`, `theme-choices`, `edit-profile`, `feedback`, `whats-new`, `update-notice`, `usage-choice`, `help`, `credits`, `change-password`, `download-my-data`, `delete-account`

- Settings opens from a gear at the top of every tab, with the iPhone's sections in the same order. Everything saves as you change it. A new username waits for Save.
- Deleting your account works as in the iPhone app: it says what goes and what stays, asks for your username, and removes your own pictures and covers first. Someone who joined with Apple is told how to remove Book Worms from their Apple Account, as the website tells them.
- Usage stats and crash reports start here, off or on by the same one switch. The privacy page and Google Play's data answers say so before the first report is sent.
- Who sees one of your own shelves can be changed from here on, because Android can already make shelves and a new one is open to whoever may see your library. The rest of sharing a shelf is part 6.
- With this part the first testers can start, once the points under "Testers" are done.

### 2. Friends (10, and `finish-times`)

`find-friends`, `invite-friend`, `search-people`, `friend-feed`, `home-friends-now`, `view-profile`, `review-replies`, `reading-match`, `unfriend`, `block-report`

- Social gets its switch: Friends, Clubs, Messages. Clubs and Messages say they are coming until their part.
- Friends has the row of faces with who is reading now, one card with what waits for you, and Activity with cheers.
- Somebody's page shows what they let you see, with their bookcase drawn by the same code as your Library.
- A book's page gets With your people and Finish times.
- A friend's Books in numbers opens from their page, and Getting started gets its "Add a friend" step.
- Opening the app counts as being active, as on the iPhone. The database notes that when an app asks for the counts of new notifications, so Android asks for them from this part on, though the bell itself comes in part 7.
- The first links to bookworms.live open in the app: a book, a person, and how to log from Audible. Every other kind is claimed in the part that has its page, so a link never leads to nothing: club invites in part 4, goals in part 5, shelves in part 6.

### 3. Your page (14)

`your-page`, `customize-page`, `top-8`, `featured`, `bookplate`, `profile-picture`, `page-bookcase`, `library-card`, `public-page`, `reader-portrait`, `make-it-yours`, `guestbook`, `achievements`, `friend-trophies`

- The You tab becomes your page as friends see it, with Customize and Library card on it.
- Make it yours sets the whole look in one place, and comes up once for a new reader, as on the iPhone.
- Achievements are awarded by the database. Android shows the same card when one is earned.

### 4. Clubs: reading together (15)

`clubs-list`, `join-club`, `club-page`, `club-invite`, `club-discussion`, `club-comment-place`, `club-meetings`, `club-books`, `club-finish-by`, `club-members`, `club-settings`, `club-leave`, `club-report`, `home-clubs`, `home-book-club`

- The club's page as Connor picked it on December 29: its name over the book, everyone's place, six tiles, then the cards below. Tiles for part 5 and the chat appear with their part.
- Getting started gets its "Join or start a club" step, and club invites open in the app.
- Club settings has the chat's switch and an admin's list of reported chat messages from this part on, though the chat itself comes in part 7. Members on an iPhone may be using it already, and an admin has to be able to deal with a report.
- The discussion shows only what you have reached. A comment says which page, pages or chapter it is about.
- A meeting goes into the phone's calendar through Android's own "new event" page, so the app needs no permission for the calendar.

### 5. Clubs: deciding and belonging (10)

`club-vote`, `club-polls`, `club-wishlists`, `club-showing`, `club-superlatives`, `club-library`, `club-goal`, `club-quests`, `club-room`, `club-card`

- Ranking books in a vote works by dragging and by buttons on every row.
- The year's goal and a club's goal open from their links.
- Decorating the room uses the shelf, keepsake and color code of the Library and of your page.

### 6. Books between friends (10, and `get-a-copy`)

`recommend`, `spot-notes`, `buddy-reads`, `share-shelves`, `lending-shelf`, `lend-a-copy`, `give-a-book`, `league`, `duels`, `links-open-app`

- Your own shelves get the rest of their sharing: a page of their own with its link, numbered books, notes, suggestions. With it every kind of link opens in the app.
- Get a copy and Give to a friend open with the shops Google Play allows. See "Shops" below.

### 7. Messages and notifications (8)

`message-friend`, `club-chat`, `message-about-book`, `chat-book-card`, `message-actions`, `notifications-list`, `notification-email`, `push`

- A message shows at once and says when it couldn't be sent. It keeps one id for every try, so it can't arrive twice.
- The bell with its count comes to every tab, and the counts to Social.
- Push is its own last pull request, because it needs something from Connor. Everything else works without it.

## What is different on Android

| On the iPhone | On Android | Why |
| --- | --- | --- |
| Alerts come through Apple | They come through Google (Firebase Cloud Messaging), the only way that wakes a sleeping Android phone reliably on Google Play phones | See "Alerts" |
| One switch for each kind of alert, in Settings | The same switches, and Android's own list of kinds in the phone's settings has the same names | People look in both places |
| The app asks for alerts with its own card first, twice at most | The same card, then Android's question (Android 13 and later) | Android stops showing its question after two refusals, so asking well matters as much |
| Apple's share sheet, calendar page, photo picker and color picker | Android's own, and a small color picker of ours, since Android has none | They are what people know, and none of the first three needs a permission |
| Swipe a notification or a message for its actions | The same, and the same choices in the row's menu | Nothing may depend on a swipe |
| Removing Book Worms from your Apple Account when you delete | A link to do it yourself, as on the website | Apple's one-tap way needs its iPhone sign-in |
| "There's a newer version" asks the App Store's number | It asks for Android's own number from the same address on bookworms.live. Until there is a release it says nothing | There is nothing to update to yet |

## Alerts

- The website sends alerts today, to Apple only. It gets a second sender for Google beside it, with the same words, the same choices and the same second tries.
- The database's list of phones only takes iPhones and turns their addresses to lowercase, which would break Android's. It also hands them to the sender without saying which kind they are, and gives message alerts only to iPhone app versions from 1.3 on, so an Android phone at 0.1 would silently get none. One migration settles all of it: the list holds both kinds, the sender is told which is which, and the version rule is asked only of iPhones. It changes no existing row.
- What passes through Google is what passes through Apple now: the title and the text of the alert, which never holds a spoiler. The privacy page says so before it is switched on. Google Analytics is not part of it, and the app doesn't include it.
- Signing out, or signing in as somebody else, takes the phone off the list first. A phone Google says is gone is removed.
- A phone without Google's services gets no alerts. The app says so in Settings and still shows everything in its bell.

## Shops

Google Play's payments policy, read December 30, 2026 (https://support.google.com/googleplay/android-developer/answer/9858738), keeps apps from leading people to other ways to pay for digital things, and leaves physical goods out of that rule. It doesn't settle links to other companies' ebook and audiobook shops. So on Android:

- Get a copy shows free copies, your library through Libby or hoopla, and one new row, "Print book", which opens that book's own page at Bookshop.org.
- Give to a friend offers the same print book.
- Bookshop.org sells ebooks too, and the website's own Bookshop.org link is a search under "Ebook". So Android never uses that link, only the page of one print edition, found by its ISBN. A book without the ISBN of a print edition gets no shop row, and "Give to" isn't offered for it.
- The row shows on phones set to the United States, where Bookshop.org ships and where the iPhone shows its shops. It carries the same referral code with the same note under it.
- The website's two answers, `copies` and `gift`, get a print choice that they send only when Android asks for it. What the iPhone and the website receive doesn't change.
- Every ebook and audiobook shop, and Amazon, stay out. The switch for them stays in the code, for the day Google's rules are clearer.

If Google objects even to that, the row is switched off from the website, and free copies and the library remain.

This is written down in `app-features.ts` as Android's closest match for both lines.

## When something goes wrong

- **No connection:** Friends, Clubs, a club, your own page, chats and notifications show their last copy with the line saying it may be out of date. All of it is deleted on signing out, like the rest.
- **A save fails:** what changed goes back and the app says why. A form keeps what was typed. A message stays in the chat with Try again.
- **The answer was lost:** the app reads again before it lets you repeat anything that would show twice to others: a comment, a reply, an invite, a poll, a duel.
- **You are no longer in the club, or it was deleted:** its pages close with a line saying so, and its last copy is removed.
- **You were blocked, or unfriended:** the page shows what a stranger would see, or that it isn't available. Nobody is told they were blocked.
- **Two people change one thing:** the database decides, as today. The page shows what it decided, such as a vote that was closed while you ranked.
- **A chat's live connection drops:** the chat catches up when it is back, and asks again each time it opens, so nothing depends on it.

## Database and website

- One migration for alerts and one for feedback, which only knows the website and iPhone as places it comes from. Both only add. Neither rewrites or deletes readers' data.
- `/.well-known/assetlinks.json`, which tells Android that bookworms.live's links belong to the app. It needs the signing key's fingerprint, so until there is a key it lists only test builds' and links keep opening in the browser for everyone else. Which addresses the app claims grows part by part.
- The `app-version` answer gets Android's newest and oldest version. The iPhone's part doesn't change.
- What's new entries show on Android only when their feature is there.

## How it is checked

- Every shared rule gets a case file from the website's own code before its Kotlin is written, as before: friends' status and order, the feed, who may see what in words, matches, invites and codes, club cards and tiles, discussion threads and places, meeting times across time zones, vote and ballot rules, goals, quests, superlatives, buddy schedules, lending words, league and duels, notification words, chat rows and previews, themes and bookplates.
- Every permission is tried against the real database rules with two made-up readers and a stranger: friend, not friend, clubmate, blocked, left the club, private book.
- The run on the simulated phone grows with each part and gets its first two-person tests: one asks to be friends and the other accepts, one comments ahead of the other and it stays hidden until they get there, a vote from start to winner, a message sent and answered.
- Each part ends with its screens beside the iPhone's in one picture, in the pull request's message, and a fresh reviewer who hasn't seen the work.
- After part 7, both apps are compared screen by screen for the whole stage.

## Done means

- Every line of the stage, `finish-times` and `get-a-copy` say `android: true`.
- The check that lists what the iPhone reads and Android doesn't has nothing left for these areas.
- A club was run from start to finish with one member on the simulated Android phone and one on the website.
- Each part's review has no open finding that a reader would notice.

## Testers

Before the first tester gets the app:

- **A Google Play developer account** (Connor).
- **The key that signs the app**, as a GitHub secret with a copy for Connor.
- **Google Play's data answers** (Connor, with the exact answers written out): what the app collects, before crash reports are sent and again before alerts go through Google.
- **One real sign-in** with Google and one with Apple on a real Android phone. The first tester can do both.

For alerts, in part 7:

- **A Firebase project** with the app in it, made by Connor with their Google account. It's free. Its server key goes into Vercel, never into the repository, which is public. Exact steps come with that pull request.

Crash reports need a second project in the Sentry account the iPhone app uses. The builder makes it.

Google Play also asks for a web address where somebody without the app can ask to delete their account (https://support.google.com/googleplay/android-developer/answer/13327111, read December 30, 2026). The website's Settings has it already. The support page gets an Android line and is the address to give.

## Left to the builder

File and class names; how each part is split into pull requests; how `Backend` grows by area; which client is used for the chat's live connection; whether the alert's text is put together by Android or by the app.

Things to know:

- Clubs, people and chats are pages that lead to each other without end. `Places` has to keep a long way back without keeping every page's contents.
- The bookcase on somebody's page is the Library's drawing with somebody else's arrangement, stacks and hidden dates. It must never use your own.
- A theme colors one person's page or one club's pages, not the whole app. `AppThemeStore` has to give a page its own.
- What someone may see is always asked from the database (`profile_access`, `who-may-see` in the project's notes), never worked out on the phone.
- Bookshop.org's address for one print edition without a referral code isn't in the code yet (`referrals.ts` has only the one with a code). Try it in a browser before relying on it.
- Emptying `avatars` and `covers` comes before `delete_my_account`, because the database can't remove files.

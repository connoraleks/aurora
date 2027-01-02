import type { ScreenName } from "./usage-stats";
import type { WhatsNewRelease } from "./whats-new";

/**
 * Everything a reader can do in the iPhone app, one line each, and whether the Android app
 * can do it yet.
 *
 * The rule (Connor, 2026-12-28): nothing can be done in one app that can't be done in the
 * other. The website is not held to it. So Android goes public when every line here says
 * `android: true`, and from then on a new feature needs both.
 *
 * Adding a feature: one line, in the words a reader would use for what they can do, in its
 * area. A new button inside something already here needs no line of its own. Then name it in
 * its What's new entry (`feature`). app-features.test.ts says when one is missing.
 *
 * It can't see everything: one missing button passes. So each stage of the Android app also
 * ends with the two apps compared screen by screen.
 */

/** True from the day anyone can get the Android app. From then on Android can't fall behind. */
export const ANDROID_PUBLIC = false;

/** The order Android is built in. */
export const FEATURE_STAGES = ["base", "books", "people", "reader", "comics", "sound", "surfaces", "release"] as const;
export type FeatureStage = (typeof FEATURE_STAGES)[number];

export type FeatureArea =
  | "Account"
  | "Home"
  | "Library"
  | "Books"
  | "Find books"
  | "Reader"
  | "Comics"
  | "Audiobooks"
  | "Friends"
  | "Clubs"
  | "Messages"
  | "Your page"
  | "Stats and goals"
  | "Settings"
  | "Outside the app";

export interface AppFeature {
  /** Lowercase with dashes, and never changed later: What's new entries point at it. */
  id: string;
  /** What a reader can do. */
  name: string;
  area: FeatureArea;
  /** The stage that brings it to Android. */
  stage: FeatureStage;
  /** Android has it. */
  android: boolean;
  /** Android's closest match, where it can't do the same. */
  instead?: string;
  /** The screens (usage-stats.ts) that are part of it. */
  screens?: readonly ScreenName[];
}

type Line = Omit<AppFeature, "area" | "stage" | "android"> & { stage?: FeatureStage; android?: true };

/** The features of one area. They come to Android in `stage`, unless a line says another. */
function area(name: FeatureArea, stage: FeatureStage, lines: Line[]): AppFeature[] {
  return lines.map((line) => ({ stage, ...line, area: name, android: line.android ?? false }));
}

const OPEN = "Open: decided in its stage.";

export const APP_FEATURES: readonly AppFeature[] = [
  ...area("Account", "base", [
    { id: "sign-in-email", name: "Sign in or join with your email, by password or a 6-digit code", screens: ["Sign in"], android: true },
    { id: "sign-in-google", name: "Sign in with Google", android: true },
    { id: "sign-in-apple", name: "Sign in with Apple", instead: "Apple's sign-in on a secure web page, for the same account.", android: true },
    { id: "set-password", name: "Set a password after signing in with a code", android: true },
    { id: "welcome", name: "Set up a new account: your name, username and how you heard about us", screens: ["Welcome"], android: true },
    { id: "sign-out", name: "Sign out, which takes everything of yours off the phone", android: true },
    { id: "change-password", name: "Change your password later on", android: true },
    { id: "download-my-data", name: "Download everything Book Worms has about you", android: true },
    { id: "delete-account", name: "Delete your account", android: true },
  ]),

  ...area("Home", "books", [
    { id: "tabs", name: "Move between Home, Library, Social and You, and come back to where you were", stage: "base", android: true },
    { id: "home-continue", name: "See the book you're in on Home and pick it up again", screens: ["Home"], android: true },
    { id: "home-also-up-next", name: "See the other books you have going and what's next on your list", android: true },
    { id: "home-week", name: "See your week, your streak and your goal on Home", screens: ["Home"], android: true },
    { id: "home-clubs", name: "See your clubs and their next meetings on Home", android: true },
    { id: "home-book-club", name: "See where your club is in the book you're reading, on Home", android: true },
    { id: "home-friends-now", name: "See friends who are reading right now, and cheer them on", android: true },
    { id: "arrange-home", name: "Put Home's cards in your own order or hide some", android: true },
    { id: "goal-prompt", name: "Set a goal for the new year from a card on Home, in December and January", stage: "people", android: true },
    { id: "goal-shelf", name: "Watch a shelf fill as you pick how many books to read in the new year, and see the spots left once it's set", stage: "people" },
    { id: "getting-started", name: "Follow the first steps on Home when you're new", android: true },
    { id: "listening-nudge", name: "Update your audiobook's place from Home when you've been listening", stage: "sound" },
  ]),

  ...area("Library", "books", [
    { id: "library-covers", name: "See your books by status, with their covers and how far you are", stage: "base", screens: ["Library"], android: true },
    { id: "library-search", name: "Search your own books by title, author or series", android: true },
    { id: "library-group", name: "Group your Library by status, year, series, author, genre or your shelves", android: true },
    { id: "library-sort", name: "Sort a shelf by your own order, title, rating or what's recent", android: true },
    { id: "library-filter", name: "Show only one status, only books, only comics or only one of your tags", android: true },
    { id: "library-views", name: "See your Library as covers, spines or a list", android: true },
    { id: "library-fold", name: "Fold a section of your Library closed", android: true },
    { id: "own-shelves", name: "Make your own shelves, rename, reorder and delete them", android: true },
    { id: "shelf-add-books", name: "Fill a shelf with Add books, from your library and new ones together", android: true },
    { id: "own-order", name: "Drag books into your own order, or to another shelf", android: true },
    { id: "stacks", name: "Stack books, name the stack and take it apart", android: true },
    { id: "stack-series", name: "Stack every series by itself", android: true },
    { id: "series-shelf", name: "See a series in reading order, with the books you don't have yet", android: true },
    { id: "bookcase-look", name: "Pick your shelves' style, back and edge", android: true },
    { id: "keepsakes", name: "Set out keepsakes you've earned on your shelves, and move them", android: true },
    { id: "library-select", name: "Select several books and change them together: shelf, status or format", android: true },
    { id: "library-undo", name: "Undo a move or a change you just made", android: true },
    { id: "book-menu", name: "Hold a book for its menu: log, move, stack, share or remove it", android: true },
    { id: "import-library", name: "Bring your books from Goodreads, StoryGraph, Hardcover or Audible, and undo it", screens: ["Import"], android: true },
    { id: "export-library", name: "Take your library with you as a file Goodreads can read", android: true },
  ]),

  ...area("Books", "books", [
    { id: "book-page", name: "Open a book's page: where you are, what it's about, your people and more", screens: ["Book"], android: true },
    { id: "log-progress", name: "Log where you are by page, percent, chapter, time or time left, in any format", android: true },
    { id: "log-note", name: "Add a note to an update", android: true },
    { id: "audible-screenshot", name: "Fill in your place from a screenshot of Audible", android: true },
    { id: "book-status", name: "Set a book to want to read, reading, read or didn't finish", android: true },
    { id: "finish-times", name: "See how many days a book took you, your friends and your clubs", stage: "people", android: true },
    { id: "finish-date", name: "Set or change the day you finished, or leave it unknown", android: true },
    { id: "already-read", name: "Add a book you read before Book Worms, with no progress needed", android: true },
    { id: "finish-moment", name: "See a moment on the screen when you finish a book", android: true },
    { id: "rate-review", name: "Rate and review a book, with moods, pace and a spoiler warning", android: true },
    { id: "reader-reviews", name: "Read what other readers say about a book, and report a review", android: true },
    { id: "chapters", name: "See a book's chapters with their Audible times, or type them in", android: true },
    { id: "reading-log", name: "See a book's reading log and delete an entry", android: true },
    { id: "edit-details", name: "Fix a book's details: how you read it, its series, genre and kind of comic", android: true },
    { id: "tags", name: "Tag your books", android: true },
    { id: "cover-art", name: "Choose a book's cover art, from any edition or your own picture", android: true },
    { id: "private-book", name: "Keep a book private", android: true },
    { id: "spoiler-shield", name: "Turn the spoiler shield on or off for a book", android: true },
    { id: "save-quotes", name: "Save quotes from a book, choose who sees them and post one to a club", android: true },
    { id: "share-quote", name: "Share a quote as a picture, with a link to the book", android: true },
    { id: "share-book", name: "Share a link to a book, or a picture of one you finished", android: true },
    // On Android that's the free and library copies, and the one shop for the printed book. Shops for ebooks and audiobooks wait for Google Play's rules (Shops.SHOWN).
    { id: "get-a-copy", name: "See where to buy a book or get it free", android: true },
    { id: "library-card-borrow", name: "Borrow a book with your library card, through Libby or hoopla", android: true },
    { id: "give-a-book", name: "Give a friend a book they want", android: true, screens: ["Give a book"] },
    { id: "book-awards", name: "See what a book won and what else was up for it", android: true },
    { id: "highlights-on-book-page", name: "See your highlights on a book's page, and add a note to one", stage: "reader" },
    { id: "comic-details", name: "See a comic's issues and what a volume collects, and mark earlier issues read", android: true },
    { id: "reading-timer", name: "Time your reading, and log it when you stop", android: true },
    { id: "remove-book", name: "Remove a book from your library", android: true },
  ]),

  ...area("Find books", "books", [
    { id: "search", name: "Search from one box: the best books, series, comics, authors and pages of the app in one list, or one kind at a time", screens: ["Search", "Find a book"], android: true },
    { id: "search-people", name: "Find people and clubs in that same list", android: true },
    { id: "add-from-search", name: "Add a book from search in one tap, or hold it to say you're reading it, read it, or want it on a shelf", android: true },
    { id: "add-by-hand", name: "Add a book by hand when search can't find it", android: true },
    { id: "author-page", name: "Open an author's page: their series in order and what's next for you", screens: ["Author"], android: true },
    { id: "series-page", name: "Open a series: every book in order with yours marked, and add the rest at once", screens: ["Series"], android: true },
    { id: "favorite-author", name: "Make an author one of your favorites", android: true },
    { id: "discover", name: "Browse picks made for you in Discover, and tune them", screens: ["Discover"], android: true },
    { id: "more-like-this", name: "Ask for more like a book, or say it's not for you", android: true },
    { id: "awards", name: "Browse award winners and nominees by year", screens: ["Awards"], android: true },
    { id: "ask-friends-to-pick", name: "Let friends vote on your next read from a link", screens: ["Help me pick"], android: true },
  ]),

  ...area("Stats and goals", "books", [
    { id: "stats", name: "See your streak, your week, your year and your reading time", screens: ["Stats"], android: true },
    { id: "reading-speed", name: "See your own pages an hour, reading and listening, and your quickest reads", android: true },
    { id: "history", name: "See what you read on any day, and delete an entry", screens: ["Reading history"], android: true },
    {
      id: "books-in-numbers",
      name: "See your finished books by rating, genre, author, decade and length, for a year or all time, and a friend's",
      screens: ["Books in numbers"],
      // A friend's come with the people stage.
      android: true,
    },
    { id: "streak-fix", name: "Fix a day you read but forgot to log", android: true },
    { id: "goal-year", name: "Set a goal for the year in books, pages or hours", screens: ["Goals"], android: true },
    { id: "goal-daily", name: "Set a goal for the day and how many days make a week", android: true },
    { id: "goal-books", name: "Pick books or a shelf to finish, by a day if you like", android: true },
    { id: "goal-more", name: "Aim to read a little more than you do now", android: true },
    { id: "finish-by", name: "Finish a book by a date, and see the pages a day it takes", android: true },
    { id: "share-stats", name: "Share your reading as a picture: streak, month, year, stack, top shelf or bookmark", android: true },
    { id: "saved-words", name: "Look back at the words you saved while reading", stage: "reader" },
    { id: "achievements", name: "Earn achievements, and see how close the next one is", stage: "people", android: true },
  ]),

  ...area("Friends", "people", [
    { id: "find-friends", name: "Find people, and send, accept or decline friend requests", screens: ["Friends", "People"], android: true },
    { id: "invite-friend", name: "Invite a friend with a link", android: true },
    { id: "friend-feed", name: "See what friends are reading, and cheer it", android: true },
    { id: "review-replies", name: "Read a friend's review when they finish a book, cheer it and reply", screens: ["Review"], android: true },
    { id: "share-shelves", name: "Share a shelf of yours, and cheer, answer, copy or suggest a book for a friend's", screens: ["Shelf"], android: true },
    { id: "view-profile", name: "Open someone's page and their bookcase", screens: ["Profile"], android: true },
    { id: "friend-trophies", name: "See a friend's trophies, and what each one took", screens: ["Trophies"], android: true },
    { id: "reading-match", name: "See how well your reading matches a friend's", android: true },
    { id: "guestbook", name: "Sign a friend's guestbook", android: true },
    { id: "recommend", name: "Recommend a book to a friend, with a note", android: true },
    { id: "spot-notes", name: "Leave a friend a note that waits at a place in a book", android: true },
    { id: "buddy-reads", name: "Read a book with friends on a schedule", screens: ["Buddy read"], android: true },
    { id: "league", name: "Join the weekly league with your friends", screens: ["League"], android: true },
    { id: "duels", name: "Challenge a friend to a reading duel", android: true },
    { id: "lending-shelf", name: "Borrow a paper book from a friend, or join its waitlist", screens: ["Lending shelf"], android: true },
    { id: "lend-a-copy", name: "Lend your own copy, and ask for it back", android: true },
    { id: "block-report", name: "Block, unblock or report someone", android: true },
    { id: "unfriend", name: "Unfriend someone", android: true },
  ]),

  ...area("Clubs", "people", [
    { id: "clubs-list", name: "See your clubs, and start one", screens: ["Clubs"], android: true },
    { id: "join-club", name: "Join a club from a link or a code", screens: ["Join a club"], android: true },
    { id: "club-page", name: "Open a club's page: its book, its room, its next meeting and its people", screens: ["Club"], android: true },
    { id: "club-invite", name: "Invite people to a club, by link or in the app", android: true },
    { id: "club-discussion", name: "Discuss the book without spoilers, with replies and reactions", screens: ["Club discussion"], android: true },
    { id: "club-comment-place", name: "Say which page, pages or chapter a comment is about", android: true },
    { id: "club-meetings", name: "Plan meetings, say if you're coming and add them to your calendar", screens: ["Club meetings"], android: true },
    { id: "club-vote", name: "Nominate books and vote on the next one", screens: ["Club vote"], android: true },
    { id: "club-polls", name: "Ask the club a question with a poll", screens: ["Club polls"], android: true },
    { id: "club-books", name: "See a club's books, start the next one and mark one finished", screens: ["Club books"], android: true },
    { id: "club-finish-by", name: "Set the day your club finishes its book", android: true },
    { id: "club-showing", name: "Share what your club votes on or reads next, with a link, and how it rated a book", android: true },
    { id: "club-superlatives", name: "Hand out superlatives when a book is done", android: true },
    { id: "club-wishlists", name: "Share your wishlist with a club and see what you all want", screens: ["Club wishlists"], android: true },
    { id: "club-library", name: "Add free classics to a club's library, and see who's reading them", screens: ["Club library"], android: true },
    { id: "club-lending", name: "Read a clubmate's book straight from where they keep it, or take it offline", stage: "reader", instead: OPEN },
    { id: "club-share-file", name: "Share one of your own book files with a club", stage: "reader", instead: OPEN },
    { id: "club-goal", name: "Set a goal for the year for the whole club", screens: ["Club goal"], android: true },
    { id: "club-quests", name: "Read toward the club's monthly quest", android: true },
    { id: "club-members", name: "See who's in a club, how far they are and its leaderboard", screens: ["Club members"], android: true },
    { id: "club-room", name: "Decorate your club's room: its shelf, keepsakes, color, emblem and motto", android: true },
    { id: "club-tabs", name: "Move between a club's book, its shelf and its members with tabs, under a banner of its covers", android: true },
    { id: "club-past-books", name: "Add books your club read before Book Worms, and pick its favorite", android: true },
    { id: "club-card", name: "Share your club card as a picture", android: true },
    { id: "club-settings", name: "Run a club: its details, cover art, admins, owner and reports", screens: ["Club settings"], android: true },
    { id: "club-leave", name: "Leave a club, or delete one you own", android: true },
    { id: "club-report", name: "Report a club, a comment or a meeting", android: true },
  ]),

  ...area("Messages", "people", [
    { id: "message-friend", name: "Message a friend", screens: ["Messages", "Chat"], android: true },
    { id: "club-chat", name: "Chat with your whole club, and mute it", android: true },
    { id: "message-about-book", name: "Say which book a message is about, so nobody is spoiled", android: true },
    { id: "chat-book-card", name: "Share a book's link in a chat and see it with its cover", android: true },
    { id: "message-actions", name: "Reply to, react to, edit, delete or report a message", android: true },
  ]),

  ...area("Your page", "people", [
    { id: "own-theme-shown", name: "Have your colors, heading font and theme book across the whole app", stage: "base", android: true },
    { id: "your-page", name: "See your own page as your friends do", android: true },
    { id: "customize-page", name: "Customize your page: panels, status, theme book and questions you answer", screens: ["Customize page"], android: true },
    { id: "theme-choices", name: "Pick your theme: Night or Paper, background, accent, cards and font", android: true },
    { id: "top-8", name: "Pick your Top 8, favorite authors and favorite series", android: true },
    { id: "featured", name: "Feature a review and a shelf on your page", android: true },
    { id: "bookplate", name: "Make a bookplate", android: true },
    { id: "profile-picture", name: "Pick a drawn profile picture, a photo or your bookplate", android: true },
    { id: "edit-profile", name: "Change your name, username, bio and favorite genres", android: true },
    { id: "page-bookcase", name: "Choose how others see your bookcase, and what stays hidden", android: true },
    { id: "library-card", name: "Open your library card, turn it over and share it", android: true },
    { id: "public-page", name: "Let anyone open your page from a link", android: true },
    { id: "reader-portrait", name: "Read your reader portrait and share it", android: true },
    { id: "make-it-yours", name: "Set the whole look in one place with Make it yours", screens: ["Make it yours"], android: true },
  ]),

  ...area("Settings", "people", [
    { id: "settings", name: "Change how you log, what you usually read and other reading settings", screens: ["Settings"], android: true },
    { id: "privacy", name: "Choose who sees your reading, who can ask to be friends and who can message you", android: true },
    { id: "strong-language", name: "Filter strong language", android: true },
    { id: "notifications-list", name: "See what's new for you, and mark it read or clear it", screens: ["Notifications"], android: true },
    { id: "push", name: "Get notifications on the phone, and choose which", android: true },
    { id: "notification-email", name: "Choose which notifications come by email", android: true },
    { id: "finish-moment-choice", name: "Choose how the app celebrates a finished book", android: true },
    { id: "icon-size", name: "Make the icons bigger or smaller", android: true },
    { id: "feedback", name: "Send feedback from inside the app", screens: ["Send feedback"], android: true },
    { id: "whats-new", name: "See what's new after an update", screens: ["What's new"], android: true },
    { id: "update-notice", name: "Hear when a newer version is ready, or when yours is too old to work", android: true },
    { id: "usage-choice", name: "Choose whether to share anonymous usage stats and crash reports", android: true },
    { id: "help", name: "Get help, write to us, and read the terms and privacy policy", android: true },
    { id: "credits", name: "See whose data and work the app uses", screens: ["Acknowledgements"], android: true },
  ]),

  ...area("Reader", "reader", [
    { id: "read-ebook", name: "Read your own EPUB books in the app, and log as you go", screens: ["Reader"] },
    { id: "import-file", name: "Add an ebook, comic or audiobook file from the phone" },
    { id: "add-free-ebook", name: "Add a classic's free ebook straight from the book's page" },
    { id: "add-own-file", name: "Add your file to a book you already track" },
    { id: "page-turn", name: "Turn pages with a curl or a slide, by swipe or tap" },
    { id: "reader-look", name: "Keep the book's own look, or set color, typeface, size, spacing and margins and save them" },
    { id: "reader-theme", name: "Have the reader's buttons and bar in your own colors" },
    { id: "reader-awake", name: "Keep the screen awake while you read" },
    { id: "two-pages", name: "See two pages side by side when there's room" },
    { id: "contents", name: "Jump by the contents, a page number or the bar, and come back" },
    { id: "reader-search", name: "Search inside a book" },
    { id: "bookmarks", name: "Bookmark a page" },
    { id: "highlights", name: "Highlight in colors, and add notes" },
    { id: "highlights-sync", name: "Keep highlights, notes, bookmarks and words with your account" },
    { id: "quote-from-reader", name: "Save or share a quote from the page" },
    { id: "look-up", name: "Look up a word and save it", instead: "The dictionary app on the phone, since Android has none built in." },
    { id: "club-marks", name: "React and comment on a line, and see your club's marks once you're there" },
    { id: "exact-page-sync", name: "Pick up on the exact page on another device" },
    { id: "reading-now", name: "Let friends see that you're reading" },
    { id: "story-so-far", name: "Get a recap of what you've read, and ask about it", screens: ["Story so far"], instead: "Google's on-phone AI on the phones that have it. For older phones, open: decided in its stage." },
    { id: "set-pace", name: "Read along at a pace you set", stage: "sound" },
    { id: "book-places", name: "Keep your book files in your own cloud, on every device", screens: ["Book places"], instead: "Google Drive, since Android has no iCloud. The two don't share files." },
    { id: "dropbox", name: "Open books from your Dropbox" },
    { id: "home-server", name: "Open books from your Audiobookshelf server" },
    { id: "linked-folders", name: "Open books from a folder of another app, such as Google Drive or OneDrive" },
    { id: "download-remove", name: "Download a place's books at once, or remove a download" },
  ]),

  ...area("Comics", "comics", [
    { id: "read-comic", name: "Read your own comic files, and log as you go" },
    { id: "panel-view", name: "Read a comic one panel at a time" },
    { id: "comic-layout", name: "Read right to left, scroll down, crop borders or keep the cover on its own" },
    { id: "comic-zoom", name: "Zoom into a comic's page" },
    { id: "comic-bookmarks", name: "See a comic's pages and bookmark them" },
    { id: "comic-next", name: "Go straight on to the next issue" },
  ]),

  ...area("Audiobooks", "sound", [
    { id: "play-audiobook", name: "Play your own audiobook files, and log as you go" },
    { id: "audio-controls", name: "Change speed, skip, jump by chapter and set a sleep timer" },
    { id: "mini-player", name: "Keep listening while you use the rest of the app" },
    { id: "lock-screen-player", name: "Control an audiobook from the lock screen and headphones" },
    { id: "audio-comment", name: "Comment for your club at the moment you're hearing" },
    { id: "follow-along", name: "Read along with an audiobook by tapping the line you hear" },
    { id: "listening", name: "Let the page follow your audiobook by listening to it", instead: OPEN },
  ]),

  ...area("Outside the app", "surfaces", [
    { id: "widget-continue", name: "See your book on the Home Screen with a widget", screens: ["Widgets"] },
    { id: "widget-cover", name: "See your book's cover as a widget, and log from it" },
    { id: "widget-stats", name: "See your rings, streak, goal or stats as a widget" },
    { id: "widget-shelf", name: "Put a bookshelf on the Home Screen, with the books you choose" },
    { id: "widget-sky", name: "Have a sky on the Home Screen that brightens as you read" },
    { id: "widget-style", name: "Give a widget your theme or a color of its own" },
    { id: "widget-lock-screen", name: "See your reading on the Lock Screen with a widget", instead: "Lock screen widgets where the phone has them. Otherwise only on the Home Screen." },
    { id: "timer-lock-screen", name: "See and pause the reading timer on the Lock Screen", instead: "A Live Update on Android 16 and later, and an ordinary notification before that." },
    { id: "share-screenshot", name: "Share an Audible screenshot to Book Worms to save your place" },
    { id: "shortcuts", name: "Log an Audible screenshot from the Shortcuts app", instead: "Android's share menu, since it has no Shortcuts app." },
    { id: "icon-actions", name: "Hold the app's icon to log, keep reading, search or start the timer" },
    { id: "app-icon", name: "Pick the app's icon" },
    { id: "links-open-app", name: "Open Book Worms links in the app", stage: "people", android: true },
    { id: "open-with", name: "Open a downloaded book in Book Worms from the phone's files", stage: "reader" },
    // A club's, a friend's, a vote's, your portrait and your library card come with the people stage.
    { id: "save-share-picture", name: "Save or share any share picture", stage: "books", android: true },
    { id: "wallet", name: "Keep your library card in Apple Wallet", instead: "Google Wallet." },
    { id: "fold-book-mode", name: "Read across a folding phone like a book, or see the cover when it's folded", instead: "The same on Android's folding phones. Their sizes differ." },
    { id: "big-screens", name: "Use the app on a tablet, laid out for the bigger screen" },
  ]),
];

/** Screens the website has and the apps don't. */
export const WEBSITE_ONLY_SCREENS: readonly ScreenName[] = ["Landing", "Reports inbox", "Other"];

/** What's new entries up to this id were written before the list existed. */
const FIRST_NAMED_AFTER = "2026-12-28z";

/** What's new entries, on the iPhone, that don't say which feature they are about, or name one that isn't listed. */
export function unnamedNews(news: readonly WhatsNewRelease[], features: readonly AppFeature[]): string[] {
  const known = new Set(features.map((f) => f.id));
  return news
    .filter((release) => release.id > FIRST_NAMED_AFTER)
    .flatMap((release) =>
      release.items
        .filter((item) => !item.platforms || item.platforms.includes("ios"))
        .flatMap((item) => {
          const named = [item.feature ?? []].flat();
          if (!named.length) return [`${release.id} ${item.title}`];
          return named.filter((id) => !known.has(id)).map((id) => `${release.id} ${item.title}: ${id}`);
        }),
    );
}

/** Features Android claims before every stage ahead of theirs is done. */
export function outOfOrder(features: readonly AppFeature[]): string[] {
  const at = (f: AppFeature) => FEATURE_STAGES.indexOf(f.stage);
  return features.filter((f) => f.android && features.some((other) => !other.android && at(other) < at(f))).map((f) => f.id);
}

/** What Android is missing, once anyone can get it. Before that, nothing counts as missing. */
export function missingOnAndroid(features: readonly AppFeature[], isPublic: boolean): string[] {
  return isPublic ? features.filter((f) => !f.android).map((f) => f.id) : [];
}

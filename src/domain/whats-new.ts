/**
 * "What's new": the big features of each update, with a one-line how-to and a button that
 * goes straight to the feature. One list for the website and the iPhone app: the app reads it
 * from GET /api/v1/whats-new, so changing the words here never needs an App Store update.
 *
 * Adding an update: put a new release at the TOP of `WHATS_NEW`. Keep it to 3-6 highlights
 * that people will notice (fixes belong in the TestFlight notes). `liveAt` is when the last of
 * its features merged to main: the website shows it from the next deploy, and the iPhone app
 * only once the person runs a build made after that time (so nobody is told about something
 * their app doesn't have yet). `ios/scripts/release-testflight.sh --whats-new` drafts one from
 * the merged pull requests.
 *
 * Mark the one or two biggest things of a busy stretch `headline: true`: somebody who skipped many
 * updates (one App Store version to the next) gets those first, not whatever merged last.
 */

/** Where an entry's button goes. Each platform maps these to its own screens. */
export const WHATS_NEW_TARGETS = ["home", "library", "discover", "import", "find-book", "search", "clubs", "friends", "messages", "league", "stats", "goals", "settings", "make-it-yours"] as const;
export type WhatsNewTarget = (typeof WHATS_NEW_TARGETS)[number];

/** Icons both platforms can draw (SF Symbols on iPhone, line icons on the web). */
export const WHATS_NEW_ICONS = ["sparkles", "download", "check", "people", "list", "bolt", "book", "star", "chart", "search"] as const;
export type WhatsNewIcon = (typeof WHATS_NEW_ICONS)[number];

export type WhatsNewPlatform = "web" | "ios";

export type WhatsNewItem = {
  title: string;
  /** One short sentence on how to use it. */
  how: string;
  icon: WhatsNewIcon;
  action?: { label: string; to: WhatsNewTarget };
  /** Leave out when it's on both (the usual case: web and iPhone stay at parity). */
  platforms?: WhatsNewPlatform[];
  /** Listed first when the pop-up has more highlights than it shows at once (`popupOrder`). */
  headline?: boolean;
  /** Which feature it is about: its id in app-features.ts, or several. Every entry on iPhone needs it. */
  feature?: string | readonly string[];
};

export type WhatsNewRelease = {
  /** Unique and increasing: the date, plus a letter for a second release that day. */
  id: string;
  /** ISO time the last of its features merged to main. */
  liveAt: string;
  items: WhatsNewItem[];
};

export const WHATS_NEW: WhatsNewRelease[] = [
  {
    id: "2026-12-29h",
    // One search for everything: about when its pull request merges.
    liveAt: "2026-12-29T23:00:00Z",
    items: [
      {
        title: "One search for everything",
        how: "Type a few letters and Top Results shows the best books, series, comics, authors and people together. Tap a pill to see more of one kind.",
        icon: "search",
        action: { label: "Try search", to: "search" },
        headline: true,
        feature: "search",
      },
      {
        title: "Do more from a search result",
        how: "Tap + to put a book on Want to read. Hold it for more: you're reading it, you've read it, or it goes on one of your shelves.",
        icon: "check",
        action: { label: "Find a book", to: "find-book" },
        feature: "add-from-search",
      },
      {
        title: "Every series has a page",
        how: "Open a series from search to see its books in order, with yours marked, and add the ones you're missing in one tap.",
        icon: "list",
        feature: "series-page",
      },
    ],
  },
  {
    id: "2026-12-29g",
    // Finish times and reading speed: about when its pull request merges.
    liveAt: "2026-12-29T16:30:00Z",
    items: [
      {
        title: "See who finished it fastest",
        headline: true,
        how: "Open a book and look under With your people: how many days it took you and your friends, whatever the format. A club gets its list once it has met.",
        icon: "people",
        feature: "finish-times",
      },
      {
        title: "Your pages an hour",
        how: "Read or listen in the iPhone app, or log from an Audible screenshot that shows its speed. Your speed is on Stats, for reading and for listening. Only you see it.",
        icon: "chart",
        feature: "reading-speed",
        action: { label: "Open Stats", to: "stats" },
      },
      {
        title: "The clock starts when you do",
        how: "Moving a book to Reading now marks its first day, and reading it again starts a fresh count.",
        icon: "book",
        feature: "finish-times",
        action: { label: "Open Library", to: "library" },
      },
    ],
  },
  {
    id: "2026-12-29f",
    // A smoother book vote: about when its pull request merges.
    liveAt: "2026-12-29T16:00:00Z",
    items: [
      {
        title: "A smoother club vote",
        how: "Tap the covers in the order you want them, then drag to change your mind. Once your vote is in, you see your top three and how many have voted.",
        icon: "check",
        action: { label: "Open your clubs", to: "clubs" },
        feature: "club-vote",
      },
      {
        title: "Look back during a vote",
        how: "Tap 1 Nominate at the top of a vote to read about the books and see who suggested them. Your order waits under 2 Vote.",
        icon: "list",
        feature: "club-vote",
      },
    ],
  },
  {
    id: "2026-12-29d",
    // Your books in numbers.
    liveAt: "2026-12-29T14:38:00Z",
    items: [
      {
        title: "Your books in numbers",
        headline: true,
        how: "In You, open your stats and choose Your books in numbers. See what you finished by rating, genre, author, decade and length, for a year or all time.",
        icon: "chart",
        action: { label: "Open your stats", to: "stats" },
        feature: "books-in-numbers",
      },
      {
        title: "Open the books behind a number",
        how: "Tap a bar, a genre or an author to see the books that made it, and sort them by rating or by when you finished.",
        icon: "list",
        feature: "books-in-numbers",
      },
      {
        title: "See what a friend reads most",
        how: "A friend's page shows the genres they read most and their average rating. Open their numbers from there. Private books are never counted.",
        icon: "people",
        action: { label: "Open Friends", to: "friends" },
        feature: "books-in-numbers",
      },
    ],
  },
  {
    id: "2026-12-29c",
    // Shelves worth sharing.
    liveAt: "2026-12-29T04:01:00Z",
    items: [
      {
        title: "Share a shelf",
        headline: true,
        how: "In your Library, open a shelf's menu and choose Share this shelf. Number the books, say why each one is there, then share it with friends or copy its link.",
        icon: "list",
        action: { label: "Open your Library", to: "library" },
        feature: "share-shelves",
      },
      {
        title: "Make a friend's shelf yours",
        how: "A shelf a friend shares shows in Friends, under Activity, with how many of its books you've read. Add the ones you're missing to Want to read, or save a copy to change.",
        icon: "people",
        action: { label: "Open Friends", to: "friends" },
        feature: "share-shelves",
      },
      {
        title: "Suggest a book for a shelf",
        how: "On a friend's shelf, tap Suggest a book and say why it belongs. They decide whether it goes on, and you're told when it does.",
        icon: "book",
        feature: "share-shelves",
      },
    ],
  },
  {
    id: "2026-12-29",
    // Reviews friends can answer: about when its pull request merges.
    liveAt: "2026-12-29T04:00:00Z",
    items: [
      {
        title: "Answer what a friend thought of a book",
        headline: true,
        how: "When a friend finishes a book, their rating and review show in Friends, under Activity. Cheer it, or tap Reply to tell them what you think.",
        icon: "people",
        action: { label: "Open Friends", to: "friends" },
        feature: "review-replies",
      },
      {
        title: "Hear back about your own reviews",
        how: "Friends can cheer and answer a review you write. You're told when they reply, and the whole conversation is on the review's page.",
        icon: "star",
        feature: "review-replies",
      },
      {
        title: "Know when a friend reviews a book",
        how: "In Settings, under Notifications, turn on Friends' reviews. Off, their reviews still show in Friends, under Activity.",
        icon: "bolt",
        action: { label: "Open Settings", to: "settings" },
        feature: "review-replies",
      },
    ],
  },
  {
    id: "2026-12-28e",
    // How you read your books: about when its pull request merges.
    liveAt: "2026-12-28T21:00:00Z",
    items: [
      {
        title: "Say how you read your books",
        how: "In your Library, choose Select books, pick as many as you like and set their Format: Paper, Ebook or Audiobook. Your reader portrait counts it.",
        icon: "book",
        action: { label: "Open Library", to: "library" },
      },
      {
        title: "No more guessing Paper",
        how: "A book you import or finish keeps its format open until you say. For one book, it's under Edit details.",
        icon: "check",
      },
      {
        title: "Listening counts as audiobook",
        how: "When the page follows your audiobook, your reader portrait counts that part of the book as audiobook.",
        icon: "chart",
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-28d",
    // Book awards: about when its pull request merges.
    liveAt: "2026-12-28T20:30:00Z",
    items: [
      {
        title: "Find your next read among the prize winners",
        headline: true,
        how: "Tap Awards in Discover: the Pulitzer, the Booker, the Hugo and more, with the winners and nominees of each year.",
        icon: "star",
        action: { label: "Open Discover", to: "discover" },
      },
      {
        title: "See what a book won",
        how: "A book's page now lists its awards. Tap one to see what else was up for it that year.",
        icon: "book",
      },
    ],
  },
  {
    id: "2026-12-28c",
    // Add books on an open shelf: about when its pull request merges.
    liveAt: "2026-12-28T20:00:00Z",
    items: [
      {
        title: "Fill a shelf from the shelf",
        how: "Open one of your shelves and tap Add books. Search your library and new books together, and one tap puts a book on that shelf.",
        icon: "book",
        action: { label: "Open Library", to: "library" },
      },
    ],
  },
  {
    id: "2026-12-28b",
    // The club's room: about when its pull request merges.
    liveAt: "2026-12-28T07:00:00Z",
    items: [
      {
        title: "Your club has a room of its own",
        headline: true,
        how: "Open your club: this week's book stands on the shelf, over your portraits and trophies, in your emblem's color. Below are the books you have in common.",
        icon: "people",
        action: { label: "Open Clubs", to: "clubs" },
      },
      {
        title: "Decorate it",
        how: "Owners and admins pick the shelf and two keepsakes. Tap Decorate on the club's page.",
        icon: "sparkles",
        action: { label: "Open Clubs", to: "clubs" },
      },
      {
        title: "Share your club card",
        how: "Club card makes a picture of your club: what it has read and the books you share. It names nobody.",
        icon: "star",
      },
    ],
  },
  {
    id: "2026-12-28a",
    // Borrowing book files in a club: about when its pull request merges.
    liveAt: "2026-12-28T06:00:00Z",
    items: [
      {
        title: "Read your clubmates' books",
        headline: true,
        how: "Your club's library has a To borrow shelf. Tap a book to read or listen to it straight from its owner's iCloud, whenever a copy is free.",
        icon: "people",
        action: { label: "Open Clubs", to: "clubs" },
        platforms: ["ios"],
      },
      {
        title: "Take one offline",
        how: "Going somewhere with no signal? Ask its owner for 1, 3 or 7 days from the same page.",
        icon: "book",
        action: { label: "Open Clubs", to: "clubs" },
        platforms: ["ios"],
      },
      {
        title: "Share yours",
        how: "Tap Add in your club's library and choose Share one of your books. It's read from your own iCloud, and you always come first.",
        icon: "people",
        action: { label: "Open Clubs", to: "clubs" },
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-27i",
    // Borrowing from a library: about when its pull request merges.
    liveAt: "2026-12-28T00:30:00Z",
    items: [
      {
        title: "Borrow with your library card",
        how: "A book's page now has Borrow from your library, under Get a copy. It looks the book up for Libby or on hoopla. Read or listen there, and log your progress here.",
        icon: "book",
      },
    ],
  },
  {
    id: "2026-12-27h",
    // Links with shared quotes: about when its pull request merges.
    liveAt: "2026-12-27T19:30:00Z",
    items: [
      {
        title: "Quotes that invite your friends",
        how: "Share a quote and a Book Worms card goes with it. Friends who tap it see the book and can join. If they already have the app, the book opens in it.",
        icon: "sparkles",
      },
    ],
  },
  {
    id: "2026-12-27g",
    // The lending shelf: about when its pull request merges.
    liveAt: "2026-12-27T18:45:00Z",
    items: [
      {
        title: "Borrow paper books and comics from friends",
        headline: true,
        how: "Social, then Friends' lending shelf. Ask for a book, or join its waitlist while someone has it.",
        icon: "people",
        action: { label: "Open Friends", to: "friends" },
      },
      {
        title: "Lend your own",
        how: "Open a book, then Lend this copy under More. You say yes to each person, and you can ask for it back at any time.",
        icon: "book",
        action: { label: "Open Library", to: "library" },
      },
      {
        title: "Free classics to share",
        how: "Books out of copyright are on the lending shelf too. Send one to a friend and they get a link to the free edition.",
        icon: "sparkles",
        action: { label: "Open Friends", to: "friends" },
      },
    ],
  },
  {
    id: "2026-12-27f",
    // Club library: about when its pull request merges.
    liveAt: "2026-12-27T18:30:00Z",
    items: [
      {
        title: "A library for your club",
        headline: true,
        how: "Your club's page has a Club library now: what you're reading together, and free classics everyone can open. Tap one to see who's reading it.",
        icon: "book",
        action: { label: "Open Clubs", to: "clubs" },
      },
      {
        title: "Add a free book",
        how: "Any member can put a book in the club library. Search for one with a free ebook or audiobook, or start with a classic we picked.",
        icon: "sparkles",
      },
    ],
  },
  {
    id: "2026-12-27d",
    // Home servers and "Where your books live": when their pull request merged.
    liveAt: "2026-12-27T16:50:00Z",
    items: [
      {
        title: "Your home server's books, in the app",
        headline: true,
        how: "Connect your Audiobookshelf server and its audiobooks, ebooks and comics download when you open them. The ones you track find their file by themselves.",
        icon: "download",
        action: { label: "Open Settings", to: "settings" },
        platforms: ["ios"],
      },
      {
        title: "Books from your Dropbox",
        how: "Connect it once and put ebooks, comics and audiobooks in its Book Worms folder. The app sees that folder and nothing else.",
        icon: "download",
        action: { label: "Open Settings", to: "settings" },
        platforms: ["ios"],
      },
      {
        title: "One page for where your books live",
        how: "iCloud, your home server, Dropbox and folders from Google Drive, OneDrive or a computer, all in Settings. See what's in each, and download it all at once.",
        icon: "list",
        action: { label: "Open Settings", to: "settings" },
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-27b",
    // Shelf style in the Library's options: when its pull request merged.
    liveAt: "2026-12-27T03:45:00Z",
    items: [
      {
        title: "Change your shelves from the Library",
        how: "Open the options button beside search and tap a shelf style to change your shelves at once. Bookcase look is in Settings, under Theme and colors, too.",
        icon: "book",
        action: { label: "Open your Library", to: "library" },
      },
    ],
  },
  {
    id: "2026-12-27a",
    // Shelf edge: when the last of its pull requests merged.
    liveAt: "2026-12-27T03:07:00Z",
    items: [
      {
        title: "Labels or thin shelves, your pick",
        how: "Under Shelf edge in Make it yours, keep the labels with titles and stars, or go back to slim shelves with the rating or the name below every book. Your profile shows the one you pick.",
        icon: "book",
        action: { label: "Make it yours", to: "make-it-yours" },
      },
    ],
  },
  {
    id: "2026-12-26c",
    // The author page: when its pull request merged.
    liveAt: "2026-12-27T00:56:00Z",
    items: [
      {
        title: "See your place in an author's books",
        how: "Tap an author's name on any book. Each series is in order with the ones you've read ticked off, and Up next is the book after the one you're on.",
        icon: "book",
        action: { label: "Find an author", to: "search" },
      },
      {
        title: "Favorite an author from their page",
        how: "Tap Favorite and they join the favorite authors on your profile. You can also see your average rating and which friends read them.",
        icon: "star",
      },
    ],
  },
  {
    id: "2026-12-26b",
    // iCloud library and exact place: when their pull request merged.
    liveAt: "2026-12-26T22:59:00Z",
    items: [
      {
        title: "Your ebooks and comics on every device",
        headline: true,
        how: "Keep them in your own iCloud and they show up on your other iPhones and iPads, ready to download. Turn it on in Settings, under Where your books live.",
        icon: "download",
        action: { label: "Open Settings", to: "settings" },
        platforms: ["ios"],
      },
      {
        title: "Pick up on the exact page",
        how: "Close a book on one device and it opens at the same page on the other, with a way back to where you were.",
        icon: "book",
        platforms: ["ios"],
      },
      {
        title: "Highlights in your theme's color",
        how: "New highlights in a book match your theme. Tap one, or select its words again, to change its color or choose Unhighlight.",
        icon: "sparkles",
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-26a",
    // Profile banner and lit shelves: when their pull request merged.
    liveAt: "2026-12-26T20:45:00Z",
    items: [
      {
        title: "Your books are the banner on your profile",
        headline: true,
        how: "Your Top 8 and favorites run behind your name, and favorite authors and series show as stacks of your own copies. Pick favorites with Customize on your profile.",
        icon: "star",
      },
      {
        title: "What you're reading lights up",
        how: "In your Library, the books you're reading glow in their cover's colors. With a glass shelf, every book is mirrored in it too.",
        icon: "book",
        action: { label: "Open Library", to: "library" },
      },
    ],
  },
  {
    id: "2026-12-25f",
    // Shelf labels: about when its pull request merges.
    liveAt: "2026-12-25T18:00:00Z",
    items: [
      {
        title: "One bookcase, with a label under every book",
        headline: true,
        how: "With a shelf style on, your rows join into one bookcase, and the edge under each book shows its title with your stars, how far you are, or the author. Pick a style in Make it yours.",
        icon: "book",
        action: { label: "Make it yours", to: "make-it-yours" },
      },
    ],
  },
  {
    id: "2026-12-25e",
    // Comment while reading: about when its pull request merges.
    liveAt: "2026-12-25T08:00:00Z",
    items: [
      {
        title: "React and comment right on the page",
        headline: true,
        how: "In a book your club is reading, hold a word, drag to take in the line, then tap an emoji or Comment. Your club sees it at that line once they've read that far. While listening, tap Comment in the player.",
        icon: "people",
        action: { label: "Open your clubs", to: "clubs" },
        platforms: ["ios"],
      },
      {
        title: "Your club's marks from inside the book",
        how: "In a club's discussion, see the lines people picked in the iPhone app and add your own emoji or comment. A new comment can now be about the page you're on, a few pages or a chapter.",
        icon: "people",
        action: { label: "Open your clubs", to: "clubs" },
        platforms: ["web"],
      },
    ],
  },
  {
    id: "2026-12-25c",
    // The personalization update: Make it yours, and ready-made profile pictures.
    liveAt: "2026-12-25T04:00:00Z",
    items: [
      {
        title: "The personalization update",
        headline: true,
        how: "Every color choice is in one place now, with ready-made profile pictures and more shelves, keepsakes, app icons and widgets to choose from.",
        icon: "sparkles",
        action: { label: "Make it yours", to: "make-it-yours" },
        platforms: ["ios"],
      },
      {
        title: "The personalization update",
        headline: true,
        how: "Every color choice is in one place now, with ready-made profile pictures and more shelves and keepsakes to choose from.",
        icon: "sparkles",
        action: { label: "Make it yours", to: "make-it-yours" },
        platforms: ["web"],
      },
      {
        title: "Pick a ready-made profile picture",
        headline: true,
        how: "In Settings, choose Add a picture or Change picture. Pick one of twelve drawings and a color, upload a photo, or use your bookplate.",
        icon: "sparkles",
        action: { label: "Open Settings", to: "settings" },
      },
    ],
  },
  {
    id: "2026-12-25a",
    // Softer Paper: about when its pull request merges.
    liveAt: "2026-12-25T02:30:00Z",
    items: [
      {
        title: "Paper is easier on the eyes",
        how: "Cards are now a warm paper color instead of near white, and colored words and buttons stand out more. Choose Paper in Settings, under Theme and colors.",
        icon: "sparkles",
        action: { label: "Open settings", to: "settings" },
      },
    ],
  },
  {
    id: "2026-12-24u",
    // Give to a friend: about when its pull request merges.
    liveAt: "2026-12-25T02:00:00Z",
    items: [
      {
        title: "Give a friend a book they want",
        how: "Open a friend's page, hold a book under Want to read (or right-click it) and pick “Give to” and their name. Choose print, audiobook or ebook, and buy it from the store.",
        icon: "book",
        action: { label: "See your friends", to: "friends" },
      },
    ],
  },
  {
    id: "2026-12-24t",
    // My pace: about when its pull request merges.
    liveAt: "2026-12-25T00:20:00Z",
    items: [
      {
        title: "Read at a pace you set",
        how: "In a book, tap the page, then the headphones, and choose My pace. The highlight moves at the words a minute you pick and turns the pages for you. It can speed up slowly as you read.",
        icon: "bolt",
        action: { label: "Open your library", to: "library" },
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-24s",
    // Messages and club chats: about when its pull request merges.
    liveAt: "2026-12-24T23:45:00Z",
    items: [
      {
        title: "Message your friends",
        headline: true,
        how: "Social has a third tab, Messages. Pick a friend and write. Settings, under Privacy, lets you turn messages off.",
        icon: "people",
        action: { label: "Open Messages", to: "messages" },
      },
      {
        title: "A chat for every club",
        how: "Each club has one chat for everyone, right under the current book on the club's page. Mute it from the menu at the top of the chat.",
        icon: "list",
        action: { label: "Open your clubs", to: "clubs" },
      },
      {
        title: "Talk about the book without spoiling it",
        how: "Tap the book beside the message box to say what you're writing about. Friends and members see the message once they've read as far as you had.",
        icon: "book",
        action: { label: "Open Messages", to: "messages" },
      },
    ],
  },
  {
    id: "2026-12-24p",
    // Bookends: about when its pull request merges.
    liveAt: "2026-12-24T21:30:00Z",
    items: [
      {
        title: "A bookend for starting, a bookend for finishing",
        how: "Your bookends are now two keepsakes. The left one comes with starting your first book and the right one with finishing it, and you can put each where you like, with your books in between. You can now set out seven keepsakes.",
        icon: "sparkles",
        action: { label: "Open your Library", to: "library" },
      },
    ],
  },
  {
    id: "2026-12-24o",
    // Read along (#411): about when its pull request merges.
    liveAt: "2026-12-24T21:05:00Z",
    items: [
      {
        title: "Read along with your audiobook",
        headline: true,
        how: "Play an audiobook in its own app, open the same book here, tap the page and then the headphones. Tap the line you hear and the pages turn by themselves. On iOS 27 it can listen instead, and light up each word as it's read.",
        icon: "book",
        action: { label: "Open your library", to: "library" },
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-24n",
    // Seasonal Shelf icons: about when their pull request merges.
    liveAt: "2026-12-24T21:00:00Z",
    items: [
      {
        title: "App icons for every season",
        headline: true,
        how: "The Shelf icon now comes in spring, summer, autumn and winter, snow and all. Pick yours in Settings, under Appearance.",
        icon: "sparkles",
        action: { label: "Open Settings", to: "settings" },
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-24m",
    // Shelf back: about when its pull request merges.
    liveAt: "2026-12-24T20:20:00Z",
    items: [
      {
        title: "A back for your shelves",
        headline: true,
        how: "Shelves now have a soft back, so pale keepsakes and covers stand out from the page. Pick Blur, Wood, Color or None under Bookcase look, next to your shelf style.",
        icon: "sparkles",
        action: { label: "Open your Library", to: "library" },
      },
    ],
  },
  {
    id: "2026-12-24l",
    // Background color as picked: about when its pull request merges.
    liveAt: "2026-12-24T19:50:00Z",
    items: [
      {
        title: "Your background, exactly the color you picked",
        how: "A color of your own now fills the page just as you chose it, in Night and in Paper. Night gives you dark cards on it and Paper light ones, and the Book Worms logo takes your accent color. Pick yours in Settings under Theme and colors.",
        icon: "sparkles",
        action: { label: "Open Settings", to: "settings" },
      },
    ],
  },
  {
    id: "2026-12-24k",
    // Reading history: about when its pull request merges.
    liveAt: "2026-12-24T19:00:00Z",
    items: [
      {
        title: "Your reading, day by day",
        headline: true,
        how: "A calendar of each month, shaded by how much you read. Tap a day to see its books and everything you logged, and delete an entry that was a mistake. It's behind History on your stats.",
        icon: "chart",
        action: { label: "Open your stats", to: "stats" },
      },
    ],
  },
  {
    id: "2026-12-24j",
    // Read a little more: about when its pull request merges.
    liveAt: "2026-12-24T17:00:00Z",
    items: [
      {
        title: "Read a little more",
        how: "Start from what you read on an average day now, and aim a little higher by a day you pick. The Goals page shows each week next to the last.",
        icon: "chart",
        action: { label: "Set a goal", to: "goals" },
      },
    ],
  },
  {
    id: "2026-12-24i",
    liveAt: "2026-12-24T15:55:05Z",
    items: [
      {
        title: "Goals for the books you want to read",
        how: "Pick the books, or use one of your shelves, and see how many you've finished. Add a day if you like, and we'll tell you how often to finish one. It's under Books to read on the Goals page.",
        icon: "list",
        action: { label: "Pick your books", to: "goals" },
      },
    ],
  },
  {
    id: "2026-12-24h",
    liveAt: "2026-12-24T15:20:14Z",
    items: [
      {
        title: "Let friends pick your next read",
        how: "In Discover, tap Ask friends, choose two to four books and send the link. Anyone can vote, no account needed, and you watch the count.",
        icon: "people",
        action: { label: "Open Discover", to: "discover" },
      },
      {
        title: "Your year in color",
        how: "In Stats, under Share as a picture: a square for every day of the year, in the color of the book you were reading. Books you imported count too.",
        icon: "sparkles",
        action: { label: "Open Stats", to: "stats" },
      },
      {
        title: "Turn your library card over",
        how: "On your profile, open Library card and pick Back: your latest finishes, stamped in with their dates and your stars.",
        icon: "book",
      },
      {
        title: "Your library card in Apple Wallet",
        how: "On your profile, open Library card and tap Add to Apple Wallet. It has a code that opens your page. Add it again whenever you want newer numbers on it.",
        icon: "star",
        platforms: ["ios"],
      },
      {
        title: "See how well you match a friend",
        how: "On a friend's profile, tap Reading match: how close your ratings are, what you both loved and your biggest argument.",
        icon: "people",
        action: { label: "Open Friends", to: "friends" },
      },
      {
        title: "Share how your club rated a book",
        how: "On your club's Books page, tap Share how we rated it under Finished. Every rating is a dot on one line, and nobody is named.",
        icon: "star",
        action: { label: "Open Clubs", to: "clubs" },
      },
    ],
  },
  {
    id: "2026-12-24g",
    liveAt: "2026-12-24T14:48:27Z",
    items: [
      {
        title: "Finish a book by a date",
        how: "Pick a day for a book and see how many pages a day gets you there, and whether that fits how much you read now. Your clubs' dates show up on their own. Find it on the Goals page, or under More on a book's page.",
        icon: "check",
        action: { label: "Pick a book", to: "goals" },
      },
    ],
  },
  {
    id: "2026-12-24f",
    liveAt: "2026-12-24T14:33:33Z",
    items: [
      {
        title: "A page your friends can open",
        how: "On your profile, open Library card and switch on Let anyone open my page. Friends without an account can then see your Top 8, what you're reading and your latest books from its link.",
        icon: "people",
        action: { label: "Open Settings", to: "settings" },
      },
      {
        title: "Today's bookmark for your story",
        how: "In Stats, under Share as a picture, pick Today's bookmark. It has no background, so copy it and paste it over your own photo.",
        icon: "sparkles",
        action: { label: "Open Stats", to: "stats" },
      },
      {
        title: "Share your stack and your top shelf",
        how: "Also in Stats: your latest finishes as a stack of spines beside a ruler, and your best-rated books on a bookcase.",
        icon: "book",
        action: { label: "Open Stats", to: "stats" },
      },
    ],
  },
  {
    id: "2026-12-24e",
    liveAt: "2026-12-24T14:01:33Z",
    items: [
      {
        title: "Add your own file on a book's page",
        how: "Downloaded the ebook, comic or audiobook? Open the book and tap Add your file. It joins the copy you're already tracking and opens where you are.",
        icon: "download",
        action: { label: "Open Library", to: "library" },
        platforms: ["ios"],
      },
      {
        title: "Open downloads in Book Worms",
        how: "In Files, tap a downloaded ebook, comic or audiobook, or hold it and choose Open With. Book Worms is now in the list, and a book you track gets its file without asking.",
        icon: "book",
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-24d",
    liveAt: "2026-12-24T13:48:26Z",
    items: [
      {
        title: "All your goals in one place",
        how: "Your yearly, daily and club goals now have their own page. Open Goals from Home or the You tab to see how you're doing and change them.",
        icon: "star",
        action: { label: "See your goals", to: "goals" },
      },
    ],
  },
  {
    id: "2026-12-24c",
    // Your theme inside the book and comic readers: when their pull request merges.
    liveAt: "2026-12-24T08:30:00Z",
    items: [
      {
        title: "Your theme in the reader",
        how: "The reader's buttons, progress bar, settings, contents and search now wear your colors and heading font, in books and comics. The page you read keeps its own Paper, Sepia or Night.",
        icon: "book",
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-24b",
    // The Bookshelf widget's settings: when their pull request (402) merged.
    liveAt: "2026-12-24T06:50:00Z",
    items: [
      {
        title: "Make the Bookshelf widget yours",
        how: "Hold the widget on your Home Screen and tap Edit Widget. Choose which books stand on it, their order, spines or covers, the shelf, the background and a title of your own.",
        icon: "book",
        platforms: ["ios"],
      },
      {
        title: "Widgets in your theme's colors",
        how: "Hold a widget, tap Edit Widget and set Background to My app theme (Colors, on the Cover). It then looks like your app, on Today's rings and Reading goal too.",
        icon: "sparkles",
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-24",
    // Theme choices moved from Settings to your profile; stronger backdrop colors and a Cards choice.
    liveAt: "2026-12-24T06:35:00Z",
    items: [
      {
        title: "One place for your theme",
        headline: true,
        how: "Night or Paper and the background moved out of Settings and into your profile. Open Customize your page, then Theme, to pick them with your backdrop, accent and font. Settings has a shortcut.",
        icon: "sparkles",
        action: { label: "Open Settings", to: "settings" },
      },
      {
        title: "Your colors, everywhere",
        how: "Your backdrop color now fills every screen instead of fading to black. Cards can be see-through, solid, your accent or any color you like: pick under Cards in the same place.",
        icon: "star",
      },
    ],
  },
  {
    id: "2026-12-22c",
    // Library: the shelf's name, search and one options button.
    liveAt: "2026-12-23T03:00:00Z",
    items: [
      {
        title: "A simpler Library",
        how: "Tap All books at the top to switch shelves, make a new one or put them in order. The button with the sliders holds everything else: which books show, how they're grouped and sorted, covers, spines or a list, and your bookcase's look.",
        icon: "list",
        action: { label: "Open Library", to: "library" },
      },
    ],
  },
  {
    id: "2026-12-22b",
    // Spines view.
    liveAt: "2026-12-22T22:00:00Z",
    items: [
      {
        title: "Your books, spine out",
        how: "In Library, switch the view to Spines. What you're reading stands face out, and every other book shows its spine: as thick as its page count, in its cover's colors, with type that fits its genre.",
        icon: "book",
        action: { label: "Open Library", to: "library" },
      },
    ],
  },
  {
    id: "2026-12-20c",
    // Highlights kept with your account.
    liveAt: "2026-12-20T01:45:00Z",
    items: [
      {
        title: "Highlights that follow you",
        how: "Highlights, notes, bookmarks and saved words from the reader are now kept with your account, so they're on every iPhone and iPad you sign in to. Only you see them. You can turn this off in Settings, under Reading.",
        icon: "sparkles",
        action: { label: "Open Library", to: "library" },
        platforms: ["ios"],
      },
      {
        title: "Your highlights on the book's page",
        how: "Open a book you've highlighted and look under More for Your highlights. Add a note, copy a passage or remove one.",
        icon: "book",
        action: { label: "Open Library", to: "library" },
      },
    ],
  },
  {
    id: "2026-12-20b",
    // The reading timer: when its pull request (374) merged.
    liveAt: "2026-12-20T01:36:40Z",
    items: [
      {
        title: "Time your reading",
        how: "Open a book you're reading and tap Start timer, wherever you read: paper, Kindle or Audible. Stop and log fills in the minutes, and your daily ring can count minutes instead of pages.",
        icon: "bolt",
        action: { label: "Open Library", to: "library" },
      },
      {
        title: "Your timer on the Lock Screen",
        how: "While the timer runs, it shows on your Lock Screen and in the Dynamic Island, where you can pause it without opening the app.",
        icon: "bolt",
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-20a",
    // Buddy reads with dates and weeks: when its pull request (373) merged.
    liveAt: "2026-12-20T00:58:33Z",
    items: [
      {
        title: "Buddy reads with a schedule",
        how: "Read a book with up to 20 friends. Pick dates, split it into weeks by chapter, and everyone gets a reminder when each week starts. Name co-hosts to help, and ratings stay hidden until you finish.",
        icon: "people",
        action: { label: "Open Friends", to: "friends" },
      },
    ],
  },
  {
    id: "2026-12-20",
    // Private books and streak fixes: set to the merge time of their pull request.
    liveAt: "2026-12-20T00:00:00Z",
    items: [
      {
        title: "Keep a book private",
        how: "Open a book, tap More, and turn on Private. Friends, clubs, feeds and share pictures won't show it, and it still counts in your own stats.",
        icon: "book",
        action: { label: "Open Library", to: "library" },
      },
      {
        title: "Fix a missed streak day",
        how: "Read but forgot to log? On Stats, under Missed a day, mark any day from the past week as read. Your streak keeps going, with up to 4 fixes in any 30 days.",
        icon: "bolt",
        action: { label: "Open Stats", to: "stats" },
      },
    ],
  },
  {
    id: "2026-12-19b",
    // Version 1.3: when its last feature (Save to Photos, PR 363) merged to main.
    liveAt: "2026-12-19T20:23:52Z",
    items: [
      {
        title: "Listen to your audiobooks",
        how: "Import your own M4B or MP3 audiobook with + in Library and play it here, with chapters, speed, a sleep timer and lock screen controls. A small player stays above the tabs, and your progress logs itself.",
        icon: "book",
        action: { label: "Open Library", to: "library" },
        platforms: ["ios"],
      },
      {
        title: "Your club on one page",
        how: "A club opens with the book you're reading and the next meeting up top, then one row each for the vote, meetings, books and people. The gear by its name opens Club settings.",
        icon: "people",
        action: { label: "Open Social", to: "clubs" },
      },
      {
        title: "Bring in your Audible library",
        how: "Ask Amazon for your Audible data, then import the file it sends you. Your audiobooks land in Library as read, reading or want to read.",
        icon: "download",
        action: { label: "Import books", to: "import" },
      },
      {
        title: "Chapters for every book",
        how: "Log progress by chapter on any book, in any format. Book Worms finds the Audible chapters for you, and the book page shows how many there are.",
        icon: "list",
        action: { label: "Open Library", to: "library" },
      },
      {
        title: "One page for every book",
        how: "A book looks the same from Search or your Library. Get a copy now shows on books you've read, too.",
        icon: "star",
        action: { label: "Open Search", to: "search" },
      },
      {
        title: "Save pictures to Photos",
        how: "Every share picture, like your Library card or a finished book, now has Save to Photos.",
        icon: "download",
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-19",
    // The Search tab and author pages (PR 351, merged at this time).
    liveAt: "2026-12-19T14:44:55Z",
    items: [
      {
        title: "Search everything in one place",
        headline: true,
        how: "The new Search tab finds books, authors and comics, books in your library, people, your clubs and pages of the app from one box. Tap a book to see its page before you add it.",
        icon: "search",
        action: { label: "Open Search", to: "search" },
      },
      {
        title: "Author pages",
        how: "Tap an author's name on a book, or find them in Search, to see their books: the ones in your library first, then the rest.",
        icon: "book",
        action: { label: "Open Search", to: "search" },
      },
    ],
  },
  {
    id: "2026-12-17",
    // Version 1.2. When its last feature (the personalization batch) merged to main.
    liveAt: "2026-12-17T15:50:42Z",
    items: [
      {
        title: "A 2027 goal for your whole club",
        how: "A club's owner or admins can set a goal for the year, in books finished or pages read. Everyone's reading counts toward it, and the club page shows how far along you are.",
        icon: "chart",
        action: { label: "Open Social", to: "clubs" },
      },
      {
        title: "Your reader portrait",
        how: "Your page now has a card written from what you've logged: the genres you lean to, when you read, your pace and more. It appears once you've finished three books, and you can share it as a picture.",
        icon: "sparkles",
      },
      {
        title: "Make your page yours",
        how: "In Customize your page, arrange the panels, add favorites and a featured review, make a bookplate, and stand your bookcase on real shelves with keepsakes you've earned.",
        icon: "star",
      },
      {
        title: "Your theme, your Home, your icon",
        how: "Use your theme across the whole app, and put Home's cards in your own order with Arrange Home at the bottom of Home. On iPhone you can also pick a new app icon in Settings, under Appearance.",
        icon: "bolt",
        action: { label: "Open Settings", to: "settings" },
      },
      {
        title: "Goals your way",
        how: "Set the year's goal in books, pages or hours, and choose how many reading days a week close your week ring.",
        icon: "check",
        action: { label: "Open Stats", to: "stats" },
      },
      {
        title: "More moments to share",
        how: "Share a finished book, your streak, your month in books or your library card as a picture. Look for Share as picture on a book, on Stats and on your page.",
        icon: "book",
      },
    ],
  },
  {
    id: "2026-12-15c",
    // Set when this merges to main (a later time only delays the pop-up).
    liveAt: "2026-12-15T22:00:00Z",
    items: [
      {
        title: "Recommend a book to a friend",
        how: "On any book, tap Share with friends and pick who should read it. They get it with your note and can add it to Want to read in one tap.",
        icon: "people",
        action: { label: "Open Social", to: "friends" },
      },
      {
        title: "Notes that wait at a spot",
        how: "Leave a friend a note at a place in a book. They're told it's waiting, and it opens when their own reading gets there. No spoilers.",
        icon: "sparkles",
      },
      {
        title: "Buddy reads",
        how: "Read a book with up to five friends. Everyone who joins sees each other's place in it, side by side.",
        icon: "book",
      },
    ],
  },
  {
    id: "2026-12-15b",
    // Set when this merges to main (a later time only delays the pop-up).
    liveAt: "2026-12-15T17:30:00Z",
    items: [
      {
        title: "A simpler book page",
        how: "A book's page is four cards now: where you are, what it's about, your people, and More. Tap a row in More to open your quotes, shelves or reading log.",
        icon: "book",
        action: { label: "Your library", to: "library" },
      },
    ],
  },
  {
    id: "2026-12-15",
    // Set when this merges to main (a later time only delays the pop-up).
    liveAt: "2026-12-15T12:00:00Z",
    items: [
      {
        title: "Clubs and friends are now Social",
        how: "The Social tab holds both: switch between Friends and Clubs at the top. It opens on your friends.",
        icon: "people",
        action: { label: "Open Social", to: "friends" },
      },
      {
        title: "You: your own tab",
        how: "Your profile is the fourth tab now, so it's one tap from anywhere. Settings, your password and sign out are behind its gear button.",
        icon: "star",
      },
    ],
  },
  {
    id: "2026-12-14d",
    liveAt: "2026-12-14T02:53:58Z",
    items: [
      {
        title: "Genre shelves",
        how: "Arrange your Library, or the bookcase on your profile, by Genre. Books get their genre from the catalog, and you can change a book's shelf with Genre in its ⋯ menu.",
        icon: "book",
        action: { label: "Your library", to: "library" },
      },
    ],
  },
  {
    id: "2026-12-14c",
    liveAt: "2026-12-14T02:48:38Z",
    items: [
      {
        title: "Choose how others see your bookcase",
        how: "On your profile, open How others see it to arrange your bookcase by series, author or your shelves, pin favorites to the top, and hide when you read each book.",
        icon: "people",
      },
      {
        title: "Friends see your stacks",
        how: "Stacks you make in your Library now show on your profile too. Friends can open them, and only you can change them.",
        icon: "book",
      },
    ],
  },
  {
    id: "2026-12-14b",
    liveAt: "2026-12-14T02:20:52Z",
    items: [
      {
        title: "Arrange your library your way",
        how: "In your Library's Arrange menu, pick Year read, Status, Series, Author or My shelves, and the order inside each shelf.",
        icon: "list",
        action: { label: "Your library", to: "library" },
      },
      {
        title: "Stack every series",
        how: "Turn on Stack series in the Arrange menu and each series becomes one stack. Books you add later join by themselves.",
        icon: "book",
      },
      {
        title: "A stack can span years",
        how: "Drop a Read book on the middle of another, even from a different year. Each book still counts in the year you read it.",
        icon: "check",
      },
    ],
  },
  {
    id: "2026-12-14",
    liveAt: "2026-12-14T01:38:00Z",
    items: [
      {
        title: "Save the lines you love",
        how: "On a book's page, tap Add a quote. Friends who haven't read that far aren't shown it.",
        icon: "star",
        action: { label: "Your library", to: "library" },
      },
      {
        title: "Share a quote as a picture",
        how: "On any quote, choose Share as picture: square or tall, Night or Paper.",
        icon: "sparkles",
      },
      {
        title: "Quotes for your club and friends",
        how: "Post a quote to your club's discussion at its place in the book. Friends see when you save one.",
        icon: "people",
        action: { label: "Friends", to: "friends" },
      },
      {
        title: "Select text while you read",
        how: "Press and hold a word in the reader, then drag: highlight it, copy it, or save it as a quote.",
        icon: "book",
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-13b",
    liveAt: "2026-12-13T20:08:00Z",
    items: [
      {
        title: "A new book page",
        how: "Open any book: your progress, your club and what readers say are now in one scroll.",
        icon: "book",
        action: { label: "Your library", to: "library" },
      },
      {
        title: "Discover, redesigned",
        how: "Browse rows of picks, tap More like this on a book you love, or Not for me to see less of it.",
        icon: "sparkles",
        action: { label: "Open Discover", to: "discover" },
      },
      {
        title: "Get a copy",
        how: "Book pages now show where to find the book, including free classics and DRM-free stores.",
        icon: "download",
        action: { label: "Find a book", to: "find-book" },
      },
      {
        title: "The Story So Far",
        how: "Coming back to a book? Open it in the reader for a recap of only what you've read.",
        icon: "list",
        platforms: ["ios"],
      },
      {
        title: "Comics, one panel at a time",
        how: "Turn on Panel View in the comic reader, and read straight from an iCloud Drive folder.",
        icon: "star",
        platforms: ["ios"],
      },
      {
        title: "Book Worms on iPad",
        how: "The same app and the same account, laid out for the bigger screen.",
        icon: "check",
        platforms: ["ios"],
      },
    ],
  },
  {
    id: "2026-12-13",
    liveAt: "2026-12-13T09:00:00Z",
    items: [
      {
        title: "A weekly league with friends",
        how: "Join once, then see how your week of reading compares. Every format counts the same.",
        icon: "chart",
        action: { label: "Open the league", to: "league" },
      },
      {
        title: "Duels",
        how: "Challenge a friend to a week of reading, or race them through a book.",
        icon: "bolt",
        action: { label: "Challenge a friend", to: "league" },
      },
      {
        title: "Club quests",
        how: "Your club now reads toward a shared goal each month. Nothing to set up.",
        icon: "people",
        action: { label: "Your clubs", to: "clubs" },
      },
    ],
  },
  {
    id: "2026-12-12",
    liveAt: "2026-12-12T23:40:00Z",
    items: [
      {
        title: "Discover, with smarter picks",
        how: "Tune your picks once, then tap More like this on any book you love.",
        icon: "sparkles",
        action: { label: "Open Discover", to: "discover" },
      },
      {
        title: "Bring your Goodreads shelf",
        how: "Export your library from Goodreads as a CSV, then pick the file here.",
        icon: "download",
        action: { label: "Import books", to: "import" },
      },
      {
        title: "Already read",
        how: "Find a book you finished before Book Worms and tap Already read. No progress needed.",
        icon: "check",
        action: { label: "Find a book", to: "find-book" },
      },
      {
        title: "Run your club",
        how: "Club settings now let you edit the club, add co-admins, hand it over or leave.",
        icon: "people",
        action: { label: "Your clubs", to: "clubs" },
      },
      {
        title: "Chapters and notes",
        how: "Log an audiobook by chapter, and add a note with any update.",
        icon: "list",
        action: { label: "Your library", to: "library" },
      },
      {
        title: "Picks up where you left off",
        how: "The app opens straight to the shelf you were last on.",
        icon: "bolt",
        platforms: ["ios"],
      },
    ],
  },
];

/** "December 12, 2026": the same on the server and in every browser. */
export function releaseLabel(release: Pick<WhatsNewRelease, "liveAt">): string {
  return new Date(release.liveAt).toLocaleDateString("en-US", { month: "long", day: "numeric", year: "numeric", timeZone: "UTC" });
}

/** How long after going live an update is still worth popping up (Settings always has it). */
export const WHATS_NEW_SHOW_DAYS = 45;

/** The releases this platform has, newest first, with only its items. */
export function releasesFor(platform: WhatsNewPlatform, releases: WhatsNewRelease[] = WHATS_NEW): WhatsNewRelease[] {
  return releases
    .map((r) => ({ ...r, items: r.items.filter((i) => !i.platforms || i.platforms.includes(platform)) }))
    .filter((r) => r.items.length > 0)
    .sort((a, b) => (a.id < b.id ? 1 : a.id > b.id ? -1 : 0));
}

/** How many highlights the pop-up lists before "Show N more". */
export const WHATS_NEW_POPUP_ITEMS = 6;

/**
 * How many of `total` highlights the pop-up lists at first. One or two more than the usual
 * number are simply shown, so nobody taps "Show 1 more".
 */
export function popupFirst(total: number): number {
  return total <= WHATS_NEW_POPUP_ITEMS + 2 ? total : WHATS_NEW_POPUP_ITEMS;
}

/**
 * The order the pop-up lists its highlights in. When they all show, newest first as they come.
 * When most wait behind "Show N more", the headlines lead, so an iPhone going from 1.2.1 to 1.3
 * (48 highlights) opens on the big ones rather than the last six to merge.
 */
export function popupOrder<T extends Pick<WhatsNewItem, "headline">>(items: T[]): T[] {
  if (popupFirst(items.length) === items.length) return items;
  return [...items.filter((i) => i.headline), ...items.filter((i) => !i.headline)];
}

/**
 * The releases to pop up, newest first: every one that is live (for this app build), newer
 * than the last one this device has seen, went live after the person joined (new members get
 * Getting started instead) and isn't stale. All of them, not only the newest: an iPhone that
 * goes from one App Store version to the next skips many releases at once, and so does a
 * browser after a busy week. The first is the one to remember as seen.
 */
export function releasesToShow(
  releases: WhatsNewRelease[],
  {
    seenId,
    joinedAt,
    builtAt,
    now = new Date(),
  }: { seenId: string | null; joinedAt: string | null; builtAt?: Date | null; now?: Date },
): WhatsNewRelease[] {
  const cutoff = now.getTime() - WHATS_NEW_SHOW_DAYS * 86_400_000;
  const joined = joinedAt ? Date.parse(joinedAt) : null;
  const limit = Math.min(now.getTime(), builtAt ? builtAt.getTime() : Infinity);
  return releases
    .filter((release) => {
      const live = Date.parse(release.liveAt);
      if (live > limit) return false; // not in this build (or not deployed yet)
      if (seenId && release.id <= seenId) return false;
      if (live < cutoff) return false;
      return joined === null || live > joined;
    })
    .sort((a, b) => (a.id < b.id ? 1 : a.id > b.id ? -1 : 0));
}

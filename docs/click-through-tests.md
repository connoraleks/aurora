# Click-through tests

`npm run test:e2e` opens the built website in a real browser, signs readers up and has them do
the main things readers do. It needs Docker, because it runs against a local Supabase with every
migration applied. Nothing reaches the live site or its database.

```bash
npm run test:e2e                              # everything, at both sizes
npm run test:e2e -- club --project=phone      # one file, at the phone size
SKIP_BUILD=1 npm run test:e2e                 # only the tests changed, not the website
npx supabase stop                             # when done: the script leaves Supabase running
```

| File | What it does |
| --- | --- |
| `sign-in.spec.ts` | Sign up with an emailed code, close Make it yours, then come back with a password |
| `make-it-yours.spec.ts` | The walkthrough opens by itself once, and never over a link; genres and favorites picked in it stay on your page and out of your Library |
| `reading.spec.ts` | Add a book, log progress, finish it; take back a finish made by mistake and be where you were; how you read a book is asked and never guessed; a move that can't be saved says so; the stars stay put under a pointer |
| `awards.spec.ts` | Mark a winner in Discover's Award winners as read: it stays in the row, marked, and nothing on that list can be turned down |
| `shelves.spec.ts` | With a custom shelf open, add a book of yours and a new one to it, and take one off; leave Search for the Library with one step back; a book's ⋯ goes under the top bar when the page scrolls |
| `arrange.spec.ts` | Drag a book in front of another in the Library: it moves, and is still there after a reload; under another sort it goes back, and Use My order puts it there; drop one on another to stack them, Undo; drag a book out of a stack, Undo; drag a book onto another section, Undo |
| `picking.spec.ts` | Pick a whole stack while selecting and put it on a shelf made there; "+ Add" on a series' missing book; set how several books were read, and Undo; move several books, and Undo; New shelf from a book's menu; a sixth mood says why not |
| `club.spec.ts` | Comments that wait for a reader's place (and Show everything with its way back), a vote and its winner (the club page's Vote tile asks only who hasn't answered), books tapped in order and dragged, an order that waits until it's sent, a vote changed after it was sent, starting the next book, which asks, a vote shared with a link that somebody new joins from, an invite declined by mistake and taken back, meetings and answers, a finish date in place of meetings and the club on Home's card for its book |
| `borrow.spec.ts` | One copy of a book file and two clubmates (the phones' part is asked of the database, since the files are in iCloud): open, in use for the other, the owner opens it and the borrower is closed, ask for it offline, yes, return |
| `achievements.spec.ts` | An achievement's card lands on top of an open menu; a friend's trophy in Activity opens on their trophies page, and the numbers at the top of their page open what they count |
| `friends.spec.ts` | Ask, accept, see each other; a suggestion you're not interested in, and Undo |
| `reviews.spec.ts` | A friend cheers a finished book in Activity and answers it; the reader opens the news, sees their cheers as counts and answers back; a reply taken back; the same cheers and replies on the book's page |
| `shared-shelves.spec.ts` | Make a shelf, number it, write a note and share it; a friend cheers it in Activity, adds its books, answers and suggests one; the owner says yes, reorders, takes it off and puts it back with Undo; the friend saves a copy; someone without an account opens its link once the owner allows that |
| `messages.spec.ts` | Write to a friend, see that a message waits, read it and answer |
| `lending.spec.ts` | Lend a paper book: ask, Not now and Undo, say yes, see it with the friend, ask for it back, get it back; lend one from its menu in the Library, and Undo |
| `club-library.spec.ts` | Add a free book to the club library, open it as another member, take it out |
| `your-page.spec.ts` | Write a status line, change only the bookcase's look: the line stays, and a friend sees both |
| `shared-link.spec.ts` | A shared quote takes its book's link along; someone without an account opens it, sees the book and how to join, and the chat's card is drawn |
| `picture.spec.ts` | Pick a ready-made profile picture, come back to it, remove it; pick one in Make it yours |
| `bookcase-look.spec.ts` | Change the shelf style in the Library's options, and the bookcase's look in Theme and colors; Save goes back to Settings even when its link was tapped before the page had loaded |
| `library-card.spec.ts` | Save a theme of your own colors, and the library card is drawn in them |
| `pages.spec.ts` | Every main page, and the pages one step further in, open with a heading, no error and no sideways scroll |

Every test also fails when a page throws, is drawn twice (a hydration error) or gets a 5xx
answer. A problem that is known and not fixed yet goes in `KNOWN` in `e2e/readers.ts` with its
date and reason, and comes out with the fix.

- Tests make their own readers and clubs, so they run side by side and in any order.
- `e2e/outside-world.mjs` answers for the services the website asks (book search gets three made-up
  books, everything else a 404), and the browser may only talk to this machine.
- Sizes: 466 x 678 with touch, and 1280 x 800. The browser is in New York and the server is not.
- On GitHub this is `website / website` in the "CI" run, and a pull request can't merge without it. A failed run
  keeps pictures of the pages.
- Adding a page: list it in `pages.spec.ts`. Adding something readers do: give it a test here, and
  one for the iPhone app.

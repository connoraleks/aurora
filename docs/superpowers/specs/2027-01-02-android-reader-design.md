# Book Worms for Android: the reader

Status: written January 2, 2027, waiting for Connor. The stages before it are `2026-12-28-android-base-design.md`, which decides how the whole Android app is put together, `2026-12-29-android-books-design.md` and `2026-12-30-android-people-design.md`. Their rules still hold.

## What this is

The fourth stage of the Android app: opening your own ebooks and reading them in Book Worms. It covers the 30 lines of `src/domain/app-features.ts` with the stage `reader` (January 2, 2027): the page itself, highlights and words, your club's marks, where your book files live, The Story So Far, and borrowing a clubmate's file.

**Why now:** it is next in the order Connor approved. Without it somebody on Android can talk about a book and log it, but not read it here. It also settles two of the three questions the base design left open: how a borrowed book reaches an Android phone, and what phones without on-phone AI do for recaps.

## Goals

- You can put the iPhone down, pick up the Android phone and be on the same page, with the same highlights, notes, bookmarks and words.
- A page looks like a page of that book: the publisher's own design by default, or your own typeface, size and spacing.
- Turning a page feels right. It answers the finger at once, and no tap is lost.
- Your book files stay yours: on your phone and in the places you chose, never with us.
- A club can lend books whichever phone the owner and the borrower have.

## Not in this stage

- Comics, PDFs and audiobooks, which have their own stages. Files of those kinds aren't offered anywhere until then: not in Android's "Open with", not in the lists of your places, not in a club's lending. The lines about files (`import-file`, `add-own-file`, `open-with`, `book-places`, `dropbox`, `home-server`, `linked-folders`, `download-remove`, `club-lending`, `club-share-file`) count as done here for ebooks. The comics and sound stages each add their own kinds of file to the same screens, and aren't done until they have.
- `set-pace` and reading along with an audiobook (sound), and the cover on a folded phone, `fold-book-mode` (surfaces). Two pages side by side on an unfolded phone is in this stage.
- A reader on the website.
- Anything the iPhone's reader doesn't have, such as turning pages with the volume keys.
- Changes to the iPhone app, except one in part 7: reading a book that an Android owner lends. Its tests get one addition in part 1, see "How it is checked".

## What would make it a failure

- A place, a highlight or a note is lost, or lands on other words than the ones picked.
- Your place moves by itself: backward, or to a page you were only looking at.
- Anything shows from beyond your place: a club's mark, a recap, an answer.
- A book file, or its text beyond words somebody picked, reaches our servers.
- Pages that are cut off, blank, or repeat a line.
- A page turn that stutters on an ordinary phone.

## Approaches

### The engine

| Way | For | Against |
| --- | --- | --- |
| Readium, the open reading engine for Android | Much is done: opening files, pages, settings | It shows books in a web view. Its places are its own, so "the exact page", highlights and club marks made on an iPhone would have to be translated, and would sometimes be off. Its pages can't be handed to our page curl easily. The iPhone app left it in December 2026 for these reasons |
| A web view with our own script | Any book's design is drawn faithfully | The same problems with places, a slower start, and every kind of selection and mark written again in a script |
| **Our own engine, as on the iPhone** (my pick) | Same rules, same places, same curl, and we can fix what we find. The trial showed it: on all 145 chapters of two books the text, the places and the spacing came out equal to the iPhone's, and none of 2,505 pages laid out by Android's own text drawing was wrong | Most work. Books with unusual designs will need fixes, as they did on the iPhone |

### The page curl

| Way | For | Against |
| --- | --- | --- |
| Android's newest drawing tool (`RuntimeShader`), as in the trial | Short, and proven right in Paper, Sepia and Night | Needs Android 13. Phones with 10 to 12 would get only the slide |
| **The same curl on every phone the app runs on** (my pick) | Nobody gets a lesser reader for having an older phone | If the older way of drawing (OpenGL) is needed, more code. The builder tries whether that one way is good enough for all phones, so there is one and not two |

Phones with "Remove animations" switched on turn pages without the curl, like an iPhone with Reduce Motion.

### Lending between the two phones

Today an owner's app puts a copy of the book in the owner's iCloud, and the borrower's iPhone reads it from there. An Android phone has no iCloud, neither to put a copy in nor to read one with Apple's own tools.

| Way | For | Against |
| --- | --- | --- |
| Android owners and borrowers lend only among themselves | No work with Apple's service, no change to the iPhone app | "3 copies free" would mean something else on each phone. It breaks the rule that both apps do the same |
| Every lent copy goes to Google Drive, whichever phone | One place, one way to read | Every iPhone owner who lends needs a Google account and a second sign-in, and the books shared already would have to move |
| Through our servers | Simple | Ruled out. Files never pass through us, and the law treats that very differently |
| **Each owner's copy stays in their own phone's cloud, and both apps can read both** (my pick) | Nothing changes for iPhone owners. Each owner needs only the account their phone has anyway | Two ways of reading in both apps. One part of it has to be tried first, see part 7 |

## The seven parts

Each part is one or more pull requests, which merge by themselves once their checks pass. Each can be used by itself.

### 1. Read a book (9)

`read-ebook`, `import-file`, `open-with`, `add-own-file`, `add-free-ebook`, `page-turn`, `two-pages`, `reader-awake`, `reading-now`

- You add an EPUB from Library, from the book's own page ("Add your file"), by opening it with Book Worms from the phone's files or browser, or in one tap for a classic that is free. The app takes a copy. It never moves, changes or deletes your original.
- A file joins a book you track by itself only when it is surely the same book (its ISBN, or full title and author with one candidate). Otherwise the app asks. The rule is the iPhone's.
- Taps, swipes and drags turn the page as on the iPhone: a tap turns in about a third of a second, a drag follows the finger, and a tap during a turn finishes that turn and starts the next. That last point is what the trial got wrong.
- Two pages show side by side when the screen is wider than it is tall, with the gap on the fold of a folding phone.
- Your place is logged as you read, by the same rules as on the iPhone: a jump doesn't move it until you have read on for a few pages, and "Set my place here" moves it on purpose, with Undo. Reading time, the sitting and the finish moment at the end work too. In this part a book opens where this phone left it, or at the percent your account knows.
- A book with copy protection says so, and can still be logged.
- Two things earlier stages left for this one come here too, though their lines are ticked already: a classic in a club's library opens in the reader instead of the browser, and the cover inside your own file is one of the covers you can choose.
- Your books belong to your account on that phone. If your sign-in ends by itself, nothing is deleted, and everything is there when you sign in again. When you sign out yourself, marks that weren't sent yet are sent first, or the app says they can't be and asks. Your book files and the places you connected stay on the phone for your account, as on the iPhone, where nobody else who signs in can see them, and the question has a box to remove them too. Everything about other people still goes at once. Deleting your account deletes all of it.
- The controls come and go with a tap, sit where the iPhone has them, and every one is a button with a name. Buttons for later parts stay out until their part.
- The words shared with the iPhone (place and book in the file, percents, pages left, time left) come from the same rules.

### 2. Make it yours, and find your way (5)

`reader-look`, `reader-theme`, `contents`, `reader-search`, `exact-page-sync`

- Settings for the page in the iPhone's order: text size and page color first, then layout, pages, text, and your saved setups last.
- Contents with how much of each chapter is read, the bar with its chapter ticks, a page number, search with results you can jump to, and "Back to page 212" after every jump.
- A book opens at the page read last on any device. When the account answers after the book is open, it offers that page and doesn't turn to it by itself.

### 3. Words and marks (7)

`bookmarks`, `highlights`, `highlights-sync`, `highlights-on-book-page`, `quote-from-reader`, `look-up`, `saved-words`

- Hold a word and drag to pick more. The menu by the words has the iPhone's choices. A highlight that touches another becomes one with it, and the button says Unhighlight when the words are highlighted already.
- Marks are written on the phone first and sent afterwards, so they work with no connection. Two phones changing the same mark are settled as they are today (`annotations`).
- Quotes are saved, shared as text or as a picture, posted to a club, and found beside your highlights.
- Looking up a word shows what it means from the dictionary inside the app, the same file as the iPhone's. "Dictionary" hands the word to a dictionary or translation app on the phone. Where there is none, the button isn't shown.
- Saved words open from Stats and from the contents, highlights and notes from the book's page.

### 4. Your club on the page (1)

`club-marks`

- Pick words and leave an emoji or a comment for your club, or comment on this page, the last two or the chapter.
- Your club's marks show on the page once you have read past them: a dotted line under the words and a small mark in the margin. The database decides what may be sent to the phone.
- Words are found in another edition by the iPhone's rule. Where they can't be found, the mark is in the margin with no line.
- The three choices about marks (show them, show reactions, wait for the end of the chapter) are in the reader.

### 5. Where your books live (5)

`book-places`, `dropbox`, `home-server`, `linked-folders`, `download-remove`

- **Your own cloud is Google Drive.** You say yes once, pick a Google account on Google's page, and books you add are kept in a folder called Book Worms in your Drive. They show up on your other Android phones and tablets, and download when you open them. Google lets the app see only files it made itself, so it can never look at the rest of your Drive.
- A file you put in that folder by hand isn't visible to the app, for the same reason. The screen says so and offers "Add files" instead, which opens Android's own file picker. There you can pick files out of your Drive.
- Audiobookshelf and Dropbox work as on the iPhone and are as private: the address and the sign-in stay on the phone.
- A linked folder uses Android's own folder picker. It reaches the phone's storage, a memory card, and apps that offer their folders there. As far as we know Google Drive's own app offers single files and not folders, so the app doesn't promise it. A real phone settles that. Books from a folder aren't copied into your Drive by themselves, since the folder is where they live. "Keep in Google Drive" does it for one book.
- Download all, stop, and remove a download work for every place. A removed download never removes the book, your place or your marks.

### 6. The Story So Far (1)

`story-so-far`

- Recaps of the chapters you finished and questions about the story, made on the phone by Google's Gemini Nano. The book's text never leaves the phone, and the AI is only given pages you have read.
- It is offered on phones that have Gemini Nano, and isn't shown on others. That is the iPhone's rule too: there it needs Apple Intelligence. Google's list (January 2027) has the Pixel 9 to 11, the Galaxy S25 and S26, and recent phones from a dozen other makers.
- What the iPhone learned carries over: chapter by chapter in order, who tells the story, no line about a person rather than a wrong one, no recap of a contents page, saved pieces, and waiting while the battery is low.
- Google's AI is another one than Apple's, so the iPhone's instructions to it have to be tried again on real books. That takes a real phone, because the simulated ones don't have it. **Until somebody has tried it on one, it stays switched off in the app, and its line in the list stays open.** The stage can close without it, if everything else is done: a line may then say what it waits for, and the test that keeps stages in order lets exactly those lines through.
- **Google's way to its AI is its ML Kit**, which tells Google the phone's model, a code for the installation and how often it was used. It never sends the text. The books stage avoided ML Kit for reading screenshots because of that. Here there is no other way, so approving this design approves it for recaps, only on phones that have the AI and only once you open The Story So Far. "Get recaps ready as I read" therefore starts after that first time.

### 7. Borrow and lend (2)

`club-lending`, `club-share-file`

- Connor's rules stay as they are: each member who shares is one copy, a copy is in use only while it's open, the owner always gets in, no download for a borrower, and offline for 1, 3 or 7 days with the owner's yes.
- **An Android owner** lends from Google Drive. The app puts a second copy in the Book Worms folder there, named only "Shared book", and makes it readable for whoever has its address. Our database keeps the address and gives it only with a free copy, as it does for iCloud.
- **Borrowers of that book**, on either phone, read it straight from Drive, piece by piece, without a Google account. This needs one change in the iPhone app, and reaches people with its next release. Until then an older iPhone app neither sees nor is handed a copy it can't read: each app tells the database which clouds it can read, for the club's list, for opening and for asking to keep a book offline, and one that says nothing is taken to read only iCloud.
- **An Android borrower of an iPhone owner's book** reads it from iCloud through Apple's service for websites. What Apple documents needs the borrower to sign in with an Apple Account, once, on Apple's own page. An account is free and doesn't need an iPhone. People report that books shared this way can be read without signing in, but Apple doesn't document that, so it isn't relied on.
- **This is tried before anything is built**, with one throwaway book, because three things aren't settled by what Apple and Google publish: that Google lets our kind of app share a file with whoever has the address, that it can then be read without a Google account, and that Apple's service gives an Android phone the pieces of a shared book. The trial comes as soon as Connor has made the two keys, and doesn't wait for parts 1 to 6. If either half fails, part 7 stops and Connor gets the choices that are left. Dropbox isn't a ready answer: our Dropbox app may only read, and sharing through it would need new permissions and everybody's consent again.
- **Somebody with both phones** shares a book from one of them. The other says "You already share this from your iPhone" and doesn't replace it, so nobody loses a book they can read today. Stopping works from either phone; each takes its own copy out of its own cloud when it is next opened.
- **An Android borrower who hasn't connected an Apple Account** is given a copy in Google Drive when one is free. When only a copy in iCloud is free, Read explains why it needs the account and opens Apple's page.
- **The off switch** on `/reports` gets a second one for Android alone. It stops sharing and borrowing in the Android app, and books shared from Android aren't given to anybody. iPhone owners and iPhone borrowers go on as before.

#### What Connor should know about lending on Google Play

- Google's rules name "full reproductions of books that are not in the public domain" as an example of what an app may not offer, and say an app may not encourage infringement (https://support.google.com/googleplay/android-developer/answer/9888072, read January 2, 2027). They don't say anything about sharing among a few people. So Google could refuse the app or ask for the feature to go, as Apple could. Connor accepted that risk for the iPhone on December 27, 2026.
- Somebody technical who digs out a lent book's address can go on reading it until the owner stops sharing, as with iCloud. With Drive they might also see the name and email address of the owner's Google account. The trial looks at exactly what shows, and the app tells an owner before the first time.

## What is different on Android

| On the iPhone | On Android | Why |
| --- | --- | --- |
| Your books in iCloud Drive | In Google Drive | Android has no iCloud. The two don't share files: somebody with both phones adds a book on each, or uses Dropbox or a home server, which both can open. The place, marks and words are the same on both |
| Typefaces: New York, Iowan, Helvetica, OpenDyslexic | Literata, Source Serif, Roboto, OpenDyslexic | The first three are Apple's or licensed to Apple. These are free to use and made for the same jobs |
| How many pages a book has depends on the phone and the text size | The same, so the number also differs between the two phones | The place is kept by the words, not by the page number, so "the exact page" still holds |
| Apple's dictionary | The app's own meanings, then a dictionary app | Android has none built in |
| Apple Intelligence | Gemini Nano | What the phone has |
| Keep files from being backed up twice | The app's files stay out of Android's own backup altogether | They are your books, and they are in the place you chose |
| Hold a picture or a list row for its menu | The same, and a menu button on rows | Nothing may depend on a hold |

## When something goes wrong

- **No connection:** a book on the phone opens and everything in it works. Places, marks and words are sent later. A book only in a cloud says it needs a connection.
- **A damaged or odd file:** it says it can't be opened, and why if that's known. A single bad chapter shows its text plainly, and the rest of the book reads on.
- **The app is stopped while you read:** the place is saved with each page turn, so it comes back there.
- **A cloud is full, signed out or answers nothing:** the book stays on the phone, the screen says what's wrong in one line with what to do, and nothing is deleted. The app removes a file from Drive only when you remove the book and say so.
- **Two devices read the same book:** the later reading wins, and the other page is offered.
- **A borrowed book:** closes with a line saying why, within ten seconds of the owner opening theirs, and after 25 seconds with no answer.
- **The AI refuses or isn't ready:** that chapter says so with Try again, as on the iPhone. Chapters it did stay.
- **The phone runs out of space:** a download says so and leaves no half file.

## Database and website

- One migration for lending: the address may be Drive's as well as iCloud's, the apps say which clouds they can read, and the switch for Android. It changes no existing row. A book already shared from one cloud can't be given another's address by accident. Older iPhone apps keep working unchanged.
- Places, marks, passages, quotes and recaps need nothing new.
- The privacy page and Google Play's data answers say what Google Drive and Gemini Nano do, before the part that brings them.
- `/acknowledgements` and the app's own list get the new typefaces and the dictionary.

## How it is checked

- **Same place, same words:** the iPhone engine's tests are carried over with it. The two test books of the trial and the iPhone's own test files run on both engines, and a file with the iPhone's answers (text, places, chapter starts, spacing) is compared on every change. Writing that file is the first task of part 1: a new test in `ReaderKit` makes it, and fails when the iPhone's engine and the file no longer agree. It runs with the iPhone's other tests, so it starts them on Connor's Mac once when it is added, and later only when `ios/` changes. The Android side never waits for it. The trial's comparison was done by hand and left no such file.
- **Every page:** the free classics used for the iPhone are laid out from cover to cover at the smallest, normal and largest text, on a phone, a tall phone and a tablet. No line may be cut, missing or shown twice.
- **The rules:** the browsing guard, which place wins, highlights that merge, finding words in another edition, which file belongs to which book, which copy is free, when an open copy closes.
- **Against the real database:** two made-up readers and a stranger, as before. A mark ahead of a reader's place never reaches their phone.
- **On the simulated phones:** read a book and log it, close the app in the middle and come back, highlight and find it again, one comments and the other sees it only once there. Drive, Dropbox and Audiobookshelf are pretend ones there.
- **Each part** ends with its screens beside the iPhone's, and a fresh reviewer who hasn't seen the work.
- **On a real phone**, with a short list for whoever has one: how the page turn feels, one real Google Drive, one real Dropbox, recaps, and a borrowed book in both directions.

## Done means

- Every line of the stage says `android: true`, except `story-so-far`, `club-lending` and `club-share-file` if no real phones could try them yet.
- A place, a highlight and a note written by each engine are found again by the other, in the test that compares them. On a real phone beside an iPhone with the same account, the same is tried by hand once.
- A book was lent in each direction between real phones. If nobody has an Android phone by then, part 7 stays switched off with its own switch until somebody does, and its two lines say so.
- Each part's review has no open finding that a reader would notice.

## Needed from Connor

Nothing for parts 1 to 4. Exact steps come with the part.

- **Part 5:** in Google Cloud, the project that Google sign-in already uses gets Drive switched on and the Android app added. Ten minutes, free. Google may ask for its basic check of the app, which takes days on their side. Dropbox is ready, as its app is the same one.
- **Parts 1 and 6:** somebody with a real Android phone for a quarter of an hour each, for part 6 one with Gemini Nano.
- **Part 7:** two keys, made before its trial: one for websites in the CloudKit Console, and one in Google Cloud that is limited to reading Drive. Both are the kind that apps carry and that opens nothing private. And two people to try it, one on each kind of phone.

## Left to the builder

File and class names; how the engine is split up inside the new part `reader`; how each part is split into pull requests; which older way of drawing the curl uses; how the app stores its library of files.

Things to know:

- Take from the trial what it proved, not its code.
- Throw away a page's picture and forget that it was drawn in one step. Otherwise turning back shows an empty page.
- The iPhone takes style rules meant for a screen turned sideways on an upright phone (its CSS parser). Android doesn't copy that. It changes how a few books look, never their places.
- A place is counted along the chapter's own text. Nothing may change that text: not the style, not the phone's language, not a typeface that lacks a letter.
- Lending gives the free copy of any member, so an app that can't read it must never be given it. That is why the apps say what they can read, and why that has to be live before the first Android owner shares.
- The engine must not need the rest of the app, so that it is tested without a phone, like `ReaderKit`.

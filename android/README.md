# Book Worms for Android

A native app in Kotlin and Compose. It isn't public yet: `src/domain/app-features.ts` lists what the iPhone app does
and which of it is here. How it is put together: "Android app" in [docs/architecture.md](../docs/architecture.md).

| Folder | What's in it |
| --- | --- |
| `rules` | Plain Kotlin without Android: rules, words, and the generated `Tokens.kt` and `Reads.kt` |
| `reader` | The reading engine: opens an EPUB and makes pages of it. It knows nothing of the app |
| `app` | The app: `auth`, `shell` (tabs and pages), `home`, `library`, `search`, `discover`, `awards`, `author`, `series`, `pick` (friends vote on your next read), `importing`, `book` (a book's page), `stats` (your numbers, the books behind them and your reading history), `goals`, `share` (your reading as pictures), `log`, `timer`, `finish`, `social` (the Social tab), `friends` (friends, finding people and somebody's page), `settings`, `theme` (Theme and colors), `news` (what's new), `notifications` (the bell and its list), `messages`, `push` (alerts), `usage` (usage stats and crash reports), `design`, `data` (the service and what the phone keeps) |
| `phone` | Tests that use the app from the outside, on a simulated phone |

## Building

You need JDK 21 and the Android SDK (`platforms;android-37.1`), with `ANDROID_HOME` set. Android Studio brings both. The
project's address and publishable key come from the environment, or from `~/.gradle/gradle.properties`, under the names
`AURORA_SUPABASE_URL` and `AURORA_SUPABASE_KEY`. They are never committed: this repository is public. Without them it
builds and its tests run, but nobody can sign in.

```bash
cd android
./gradlew :app:installDebug     # on the phone that's plugged in
```

A debug build may also talk to a local Supabase: use `http://127.0.0.1:54321` and run `adb reverse tcp:54321 tcp:54321`.
The website it asks for searches, covers and imports is bookworms.live, which only knows readers of the real service. For a
local one set `AURORA_WEBSITE=http://127.0.0.1:3000` and run `adb reverse tcp:3000 tcp:3000` too.

A build from a computer sends no usage stats and no crash reports. To try them, build with `AURORA_REPORTS=test`: they
arrive marked as a test (TelemetryDeck's test mode; Sentry project `bookworms-android`, environment `test`).

Alerts come through Firebase Cloud Messaging. A build gets them with four values of the Firebase project's Android app, also
from the environment or `gradle.properties` and never committed: `AURORA_FIREBASE_PROJECT` (`project_id` in its
`google-services.json`), `AURORA_FIREBASE_APP` (`mobilesdk_app_id`), `AURORA_FIREBASE_KEY` (`current_key`) and
`AURORA_FIREBASE_SENDER` (`project_number`). Without them the app has no push, and no button for it. The tests on a phone
need none: a debug build has somebody who stands in for Google when they ask (`PretendGoogle`).

## Tests

```bash
./gradlew :rules:test :reader:testDebugUnitTest :app:verifyRoborazziDebug :app:assembleDebug     # everything but the phone, as GitHub runs it
./gradlew :app:testDebugUnitTest --tests '*ShelfModelTest'             # one of them
```

They run on the computer (Robolectric), with no phone and no network.

- **Cases:** `rules` replays `shared/cases/*.json`, which the website's own code writes. After a rule, color or column
  list changes there, run `npm run cases`, `npm run tokens` or `npm run reads`, then make the Kotlin give the same answers.
- **The reading engine** has to find the same words at the same places as the iPhone's, or a place, a highlight or a
  progress note from one is wrong on the other. Both are tested against the same recorded answers, in
  `ios/Packages/ReaderKit/Tests/ReaderKitTests/Answers`: made-up chapters (`chapters.json`) and two whole free books,
  which the tests fetch and the repository doesn't keep. After a change that is meant to change them, on a Mac run
  `READER_ANSWERS=write swift test --filter AnswersTest` in `ios/Packages/ReaderKit`, read what differs, then make
  `./gradlew :reader:testDebugUnitTest` pass. Without a Mac, Swift leaves out the `para` lines (how each paragraph
  stands on its page): `READER_ANSWERS=write ./gradlew :reader:testDebugUnitTest --tests '*AnswersTest'` adds them,
  and the Mac's tests have to confirm them.
- **Pictures:** every screen is drawn at phone, fold and tablet sizes, in Paper and Night and with large text, and
  compared with `app/src/test/pictures`. After changing a screen on purpose, draw them again and look at each one:
  `./gradlew :app:recordRoborazziDebug --tests '*Pictures*'`. With `PICTURES_TO=/some/folder` they go there instead.
  When GitHub finds a difference it keeps the comparison with the run ("android-pictures-that-differ").
- A new screen gets `everyTargetIsBigEnough()` and pictures, as the ones here have.
- **Waiting:** what the phone keeps is read at once in tests (`copiesHere()`), and the Library is laid out on another
  thread, so a test waits for what it looks for. GitHub's machines are slower than yours: one that only looks fails there.

## A release

- Set `AURORA_SOURCE_DATE` to when its commit was made (`git log -1 --format=%ct`). The app then tells what's new up to
  that moment and nothing after it. Without it a build counts as one from a computer, which never hears of a newer version.
- Once Google Play has the version for everyone, raise `NEWEST_ANDROID_VERSION` in `src/domain/app-update.ts`, and phones
  with an older one say so. Raise `OLDEST_ANDROID_VERSION` only when an old version can't be kept working any longer.

## On a simulated phone

`phone-test.sh` starts a local Supabase (needs Docker) and a copy of the website with a made-up catalog, makes fifty-four
readers, and does what everybody does: signs up with an emailed code, comes back with a password, looks at the Library, closes the app and opens it
again, loses the connection, signs out, and checks that nothing of theirs is left on the phone. It finds a book by its name and adds it, and brings books from a Goodreads file.
It searches the Library, puts a series together, moves two books at once and back, tags one, and saves the library as a file.
It makes a shelf for two books at once, adds a third, renames it and deletes it. It stacks books, renames the stack, takes one out and back,
takes the stack apart, and stacks every series by itself. It stands the books spine-out on oak shelves, sets a keepsake out among them and moves it to another shelf, and finds it all so after the app was closed. It carries one book before another with a finger, puts one onto another, and takes it out again. It puts a picture of its own on a book and takes it off. It shares what it read as a picture the website draws, keeps one in the phone's photos and hands one to Android's share sheet. It accepts a friend request another reader sent from outside, sees in Activity what they finished but not the book they keep to themselves, cheers it, answers their review and takes that back, opens their page and bookcase, and blocks them, after which they can't find who did. It sees on Home who reads now and who cheered, and puts the cheer away. It starts a club, opens its invite as somebody else and joins, finds the club on Home after a restart, and finds it gone once they're taken out of it. It plans when a club meets, says somebody is coming, moves it and calls it off. It asks a club something, votes, changes the vote and closes the poll, and brings two people's wishlists together. It starts a vote on a club's next book, and two people put books forward, rank them and see which one won. It looks up a free classic for a club's library, which somebody else starts and can't take off, and takes it off again. It sets a club's goal for the year, toward which somebody else's book counts, changes it and takes it away. It decorates a club's room, finds the club's page on the tab it left, gives the club a color, an emblem and a motto and has it hand out superlatives, which somebody else in it sees and can't change, and who gets the club's card as a picture. It shares what a club votes on, and somebody follows that link, looks at one of the books, joins and ranks them. It joins the weekly league and challenges a friend to a race through a book it keeps to itself, which they accept without being told how far it is, and calls it off once they read on. It recommends a book to a friend and leaves them a note further on in another, whose words they only get once they have read that far. It starts reading a book together with a friend and splits it into weeks, which the friend joins and leaves a note in, and leaves it to them. It lends a friend a paper book they asked for, who finds it in their Library and gives it back. It numbers a shelf, says why a book is on it and shares it with a friend, who finds it in Activity without the book that's kept private, cheers and answers it, suggests a book that then goes on it, and saves a copy. It finds the printed edition of a book a friend wants to read, both to give them and to get one itself. Who runs a club sets the goal Home asks for in December and January, finds a book the club read before, says when that was, makes it the favorite and takes it off again, which a member sees and can't do. It sees on the bell that a friend cheered and recommended a book, opens it from the list, marks the rest read, and turns off an email about meetings. It writes to a friend, sees the answers come in by themselves, says which book a message is about, doesn't get the words of one that's about a later part until it has read that far, answers it, and can't write anymore once they aren't friends. It says yes to alerts, hears while it's closed that a friend wrote, comes to the chat with a tap, and gets none anymore once it's signed out. It opens a link to somebody's page before it's signed in, and one to a book, where it finds who else reads it and since when. It saves a quote from a book, keeps it to itself, sees it on a picture and deletes it. It customizes its page, which a friend then gets to see, makes a bookplate, and has it and then a drawing as its picture. Somebody new goes through Make it yours, which comes by itself once, then opens their page to anyone and closes it again. It also logs a place,
times some reading, finishes a book and takes that back, finds the entry in its reading history from the week on Home and deletes it, and fills in a log from screenshots of a player. Those are
made up: `node android/phone/player-pictures.mjs` draws them and holds the website's reader to the same words. Run it
after changing `src/lib/ocr.ts` or `clearPicture`.

```bash
"$ANDROID_HOME/emulator/emulator" -avd <name> &     # Android 16, any size; needs a computer that can run one fast (KVM)
android/phone-test.sh
npx supabase stop                                   # when done
```

GitHub runs it as the job "phone" of the Android workflow, shared by ten phones: a new test goes to the eighth unless one of the others names it (`FIRST` to `TENTH`). Each has 30 minutes, and a slow machine takes twice as long as a quick one, so move a class when one needs more than 15. A failed run keeps a picture of the screen, what was on it,
and the phone's log ("android-phone-…").

Not tested by anything here: Google's and Apple's own sign-in pages, and that Google brings an alert. Somebody signs in with
each, and gets one, on a real phone before a release.

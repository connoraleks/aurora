# Aurora for iPhone

The native reading app for Book Worms / Aurora: a SwiftUI app with its own EPUB reader
engine (**ReaderKit**, in `Packages/ReaderKit`) that signs in to the same Supabase backend as
the website and syncs your reading position to your Aurora shelf.

## What works

- **Home:** greeting, streak and goal chips, a "Continue reading" hero with time left and
  finish date, this week's bars, and an "Up next" strip, over a blurred cover backdrop
  (the website's Sleek Night look; Paper in light mode).
- **Book page:** progress and estimates, half-star rating, moods, pace and review, and
  "What friends thought" from clubmates and friends. Log progress for books read elsewhere.
- **Stats:** streaks, last 7 days, yearly goal with on-track pace, books per month, a year
  heatmap and all-time totals, from `GET /api/v1/stats` so the numbers match the website.
  "History" on the year of squares (or a day of the last seven) opens the reading history: a
  month as a calendar and the picked day's books and log entries, from `GET /api/v1/history`.

- **Settings** (Account menu → Settings): profile photo, name, username, bio and favorite
  genres; theme (Night / Paper / Match device) and background style and strength; reading
  defaults, yearly goal and language filter; privacy; download your data; delete account.
  Saved to the account, so the website matches.

- **Sign in** with the same 6-digit email code as the website (one account everywhere).
- **Library:** add DRM-free EPUBs from Files, or "Open in Aurora" / share from another app.
  Files are copied into the app's private storage on this device and are **never uploaded**.
- **Reader:** ReaderKit parses the EPUB, applies the book's CSS (with its embedded fonts),
  typesets each chapter with TextKit and paginates it. Edge-tap / swipe page turns, tap the
  middle to show or hide controls, table of contents, in-book links, and a settings sheet:
  **Publisher** layout (the book's own typography) or **Aurora** layout (your typeface: New
  York, Iowan, Helvetica or OpenDyslexic; line spacing; justify), Paper / Sepia / Night /
  Auto, size, margins, keep the screen awake. The page's look (color, layout, typeface,
  size, spacing, margins) can be saved by name as a **setup** ("Bedtime", "Daylight"), up
  to 8 on the phone, and switched with one tap from the top of that sheet
  (`Reader/ReaderPresets.swift`). Pages re-lay when you rotate, fold or unfold
  and keep your place. It reopens exactly where you left off (books read with the old
  Readium reader are migrated, and a book new to this phone opens at your synced percent).
  Select a word for the system dictionary ("Look Up").
- **Time left:** the reader times your page turns (ignoring jumps and pauses) and shows
  minutes left in the chapter and in the book.
- **Reading sessions:** each sitting is logged on the phone (start, end, how far you got) and
  shown on the Stats tab as reading time today, over the last week, and per day.
- **Link to Aurora:** after adding a book you link it to a book on your shelf (it suggests a
  match by ISBN or title), or add it as a new book.
- **Progress sync:** while you read, your position goes to `progress_events` as an in-app
  ebook read, which moves your shelf percent and so your spoiler gate in club discussions.
  It sends on every 1% of movement, when you finish, after two minutes, and when you close
  the book or leave the app, and only ever forwards: flicking back to the contents never
  moves your shelf or spoiler gate back. If you're offline it tries again on the next move.

- **Audiobooks:** import a DRM-free M4B, M4A or MP3 (or pick the folder that holds a book's
  MP3 parts) and listen in the app: chapters from the file, speed, a sleep timer with a
  fade, 15 and 30 second skips, lock screen and headphone controls, and playing on behind
  the app with a bar above the tabs. The files are copied into the app and never leave the
  phone. Listening logs itself to `progress_events` as an in-app audiobook listen with the
  time, under the same forward-only rules as reading; a jump far from your place doesn't
  move your progress until you've listened there for half a minute, and "Set my place here"
  moves it on purpose.
- **Read and listen to the same book:** link an EPUB and an audiobook to one book and each
  opens where the other stopped, offering the way back. The audiobook's chapter marks are
  matched to the book's text chapters by name (`AudioPlace`), so the place carries over by
  chapter, not just by time; without matching chapters it goes by time.

DRM-locked books (Kindle, Apple Books, Audible) can't be opened; log those on the website.

## Run it

Needs a Mac with Xcode 26 or later.

```sh
cd ios
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig   # then fill in the key and your team id
open Aurora.xcodeproj
```

- `AURORA_SUPABASE_PUBLISHABLE_KEY`: Supabase dashboard → Project Settings → API Keys.
- `DEVELOPMENT_TEAM`: only needed to run on your iPhone. Your team id is in Xcode → Settings →
  Accounts (a free Apple ID works for running on your own phone, with 7-day signing).

Pick the **Aurora** scheme, then a simulator or your plugged-in iPhone, and press Run.
Tests: `xcodebuild test -scheme Aurora -destination 'platform=iOS Simulator,name=iPhone 17'`
(or ⌘U in Xcode). The reader engine has its own tests that run on the Mac itself, no
simulator needed:

```sh
cd ios/Packages/ReaderKit && swift test
```

`ios/scripts/check.sh` is what GitHub runs. On every pull request that touches `ios/`: `build`, `test`
(the tests above), `reader`, and of the click-through the tests whose own lines the pull request changes
(`SINCE`). That is about 5 minutes, and nothing merges before it passes. On `main` after a merge,
because it takes half an hour: all of `click` (AuroraUITests: uses the app by tapping and typing, and
opens every screen). To run it all on a branch before that merges, start the "iPhone click-through"
workflow there. The script gives the app a phone's amount of stack, so a page that would only crash on a
real phone fails there. Connor's own Mac runs it when it's awake (`ios/scripts/mac-runner`), and
GitHub's Macs when it isn't or has a long line. When no Mac takes a check, `iphone-retry.yml` starts it
again by itself. A failed run prints each failed test's last steps
and any crash report. A test is started once more only when the Mac couldn't start or close the app
at all, and the log says so; a crash or anything else stays failed.

`ios/scripts/check.sh pictures` takes pictures of the screens you choose on the sample library (the
top of the script lists the choices). To have GitHub do it, start the "iPhone pictures" workflow,
for example with `gh api -X POST repos/connoraleks/aurora/actions/workflows/iphone-pictures.yml/dispatches
-f ref=main -f 'inputs[screens]=home,book' -f 'inputs[themes]=night,paper' -f 'inputs[text]=normal,largest' -f 'inputs[fold]=folded,unfolded,unfolded-tall'`,
and fetch them once it ends (about 25 minutes for 24 folded, and 5 to 10 more for each way unfolded; `main` is the branch it ran on):

```sh
git fetch origin +refs/pictures/main:refs/pictures/main
git log -1 --format=%s refs/pictures/main   # which run they are from
git archive refs/pictures/main | tar -x -C some/empty/folder
```

`Aurora.xcodeproj` is committed and is the project's only definition (no XcodeGen). Its source
folders (`Aurora`, `Shared`, `AuroraWidgets`, `AuroraTests`, `AuroraUITests`) are Xcode synchronized folders: new,
moved or deleted files are picked up automatically, so after a `git pull` you just build.
Targets, packages and build settings are changed in Xcode (or in `project.pbxproj`) and
committed; Info.plist keys live in `Aurora/Info.plist` and `AuroraWidgets/Info.plist`.

The committed project is in the exact format Xcode saves, so opening it leaves `git status`
clean. If you change a project setting in Xcode, commit the `project.pbxproj` it saves along
with your change; don't hand-edit it into another format, or Xcode will rewrite it on the next open.

## Ship a TestFlight build

On the Mac, `ios/scripts/release-testflight.sh` does the whole release from a clean checkout of
`main`: picks the next build number, archives, uploads, waits for App Store Connect to
process the build, writes "What to Test" from the PRs merged since the last build, marks export
compliance, adds the build to the internal and external TestFlight groups and submits it for
Beta App Review. `--dry-run` checks access and shows the notes without building;
`--commit <sha>` builds the commit of main that was tested, when main has moved on;
`--internal-only` skips external testers; `--distribute-only <build>` does just the TestFlight
steps for a build uploaded from Xcode's Organizer. It needs an App Store Connect API key with the
**Admin** role (see the top of the script).

## Layout

| Folder | What's there |
|---|---|
| `Aurora/App` | App entry, configuration, root navigation |
| `Aurora/Auth` | Email-code sign-in (supabase-swift) |
| `Aurora/Home`, `Aurora/Shelf`, `Aurora/Stats` | Home, book page with reviews, stats and the shelf model (Supabase + `/api/v1/stats`) |
| `Aurora/Library` | On-device library, importing, linking a file to an Aurora book, and the places the reader keeps books: iCloud, folders, a home server, Dropbox (`BookPlaces`) |
| `Packages/ReaderKit` | The EPUB engine: zip/OPF/nav parsing, font de-obfuscation, CSS cascade, canonical text and positions, typesetting (Publisher/Aurora), TextKit pagination. No UI |
| `Aurora/Reader` | `BookSession` (cached chapters and layouts), the paged controller and page views, reader UI and settings, progress syncing |
| `Aurora/Audio` | The audiobook player: importing audio files, the app-wide `AudiobookPlayer` (AVPlayer, lock screen, sleep timer, saving and logging the place), its screen and the bar above the tabs |
| `Aurora/Services` | `AuroraAPI` (Supabase queries under RLS), reading stats |
| `Aurora/Domain` | Pure logic with unit tests: ISBN parsing, title matching, sync policy, reading pace, sessions |
| `Aurora/Design` | Paper/Night colour tokens mirrored from the web app |

## Ground rules

- Never upload, share or host book files. Only metadata and positions reach the server. The reader's
  own iCloud is the one other place a file may go, and only after they say yes (`CloudLibrary`). From
  a home server, Dropbox or a folder, files are only read.
- iCloud needs `AURORA_ENTITLEMENTS` (a signed build). Without it, or signed out of iCloud, the app
  works as if the feature weren't there. To see it on a simulator, open the sample library with
  `-layoutHarness showcase-library -showcaseCloud ask` (or `on`), which puts a folder in its place.
  `-showcaseServer on` (or `away`) does the same for a home server (`SampleHomeServer`), and
  `-showcaseDropbox on` (or `none`, to connect it) for Dropbox (`SampleDropbox`).
- Authorization is enforced by Postgres RLS, exactly as for the website; the app has no
  special access.

## Next up

The native reader lands in phases (design: `docs/superpowers/specs/2026-12-09-native-reader-design.md`):
B page curl, two-page spread when the iPhone Duo is unfolded, scrubber and bookmarks;
C highlights, notes, search and footnote popovers; D font picker, themes and brightness;
E a cover-grid library.

- Highlights and notes, shared to clubs (ReaderKit positions + a `highlights` table).
- Spoiler-safe club discussion inside the reader, gated by the same position.
- AI reading companion ("story so far", questions about what you've read). The reader
  already knows the exact position (a character offset in the book's own text), so anything sent to a model
  can be cut off at that point and never see text ahead of the reader.
- Report / block / filter in-app (App Store requirement for user content).
- Sign in with Apple (required on iOS once Google sign-in is offered).

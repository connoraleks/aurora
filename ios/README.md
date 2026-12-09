# Aurora for iPhone

The native reading app for Book Worms / Aurora: a SwiftUI app with a built-in EPUB reader
([Readium](https://github.com/readium/swift-toolkit)) that signs in to the same Supabase
backend as the website and syncs your reading position to your Aurora shelf.

## What works

- **Home:** greeting, streak and goal chips, a "Continue reading" hero with time left and
  finish date, this week's bars, and an "Up next" strip, over a blurred cover backdrop
  (the website's Sleek Night look; Paper in light mode).
- **Book page:** progress and estimates, half-star rating, moods, pace and review, and
  "What friends thought" from clubmates and friends. Log progress for books read elsewhere.
- **Stats:** streaks, last 7 days, yearly goal with on-track pace, books per month, a year
  heatmap and all-time totals, from `GET /api/v1/stats` so the numbers match the website.

- **Settings** (Account menu → Settings): profile photo, name, username, bio and favorite
  genres; theme (Night / Paper / Match device) and background style and strength; reading
  defaults, yearly goal and language filter; privacy; download your data; delete account.
  Saved to the account, so the website matches.

- **Sign in** with the same 6-digit email code as the website (one account everywhere).
- **Library:** add DRM-free EPUBs from Files, or "Open in Aurora" / share from another app.
  Files are copied into the app's private storage on this device and are **never uploaded**.
- **Reader:** paginated or scrolling EPUB with edge-tap / swipe page turns, tap the middle to
  show or hide controls, table of contents, and a settings sheet: Paper / Sepia / Night / Auto,
  typeface (book's own, serif, sans, OpenDyslexic), size, line spacing, margins, keep the
  screen awake. It reopens exactly where you left off. Select a word for the system
  dictionary ("Look Up").
- **Time left:** the reader times your page turns (ignoring jumps and pauses) and shows
  minutes left in the chapter and in the book.
- **Reading sessions:** each sitting is logged on the phone (start, end, how far you got) and
  shown on the Stats tab as reading time today, over the last week, and per day.
- **Link to Aurora:** after adding a book you link it to a book on your shelf (it suggests a
  match by ISBN or title), or add it as a new book.
- **Progress sync:** while you read, your position goes to `progress_events` as an in-app
  ebook read, which moves your shelf percent and so your spoiler gate in club discussions.
  It sends on every 1% of movement, when you finish, after two minutes, and when you close
  the book or leave the app. If you're offline it tries again on the next move.

DRM-locked books (Kindle, Apple Books, Audible) can't be opened; log those on the website.

## Run it

Needs a Mac with Xcode 26 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
cd ios
cp Config/Secrets.example.xcconfig Config/Secrets.xcconfig   # then fill in the key and your team id
xcodegen generate
open Aurora.xcodeproj
```

- `AURORA_SUPABASE_PUBLISHABLE_KEY`: Supabase dashboard → Project Settings → API Keys.
- `DEVELOPMENT_TEAM`: only needed to run on your iPhone. Your team id is in Xcode → Settings →
  Accounts (a free Apple ID works for running on your own phone, with 7-day signing).

Pick the **Aurora** scheme, then a simulator or your plugged-in iPhone, and press Run.
Tests: `xcodebuild test -scheme Aurora -destination 'platform=iOS Simulator,name=iPhone 17'`
(or ⌘U in Xcode).

`project.yml` is the source of truth for the Xcode project; `Aurora.xcodeproj` and
`Aurora/Info.plist` are generated and git-ignored. Re-run `xcodegen generate` after pulling
changes that add files.

## Layout

| Folder | What's there |
|---|---|
| `Aurora/App` | App entry, configuration, root navigation |
| `Aurora/Auth` | Email-code sign-in (supabase-swift) |
| `Aurora/Home`, `Aurora/Shelf`, `Aurora/Stats` | Home, book page with reviews, stats and the shelf model (Supabase + `/api/v1/stats`) |
| `Aurora/Library` | On-device library, importing, linking a file to an Aurora book |
| `Aurora/Reader` | Readium navigator host, reader UI, progress syncing |
| `Aurora/Services` | `AuroraAPI` (Supabase queries under RLS), `PublicationService` (Readium) |
| `Aurora/Domain` | Pure logic with unit tests: ISBN parsing, title matching, sync policy, reading pace, sessions |
| `Aurora/Design` | Paper/Night colour tokens mirrored from the web app |

## Ground rules

- Never upload, share or host book files. Only metadata and positions reach the server.
- Authorization is enforced by Postgres RLS, exactly as for the website; the app has no
  special access.

## Next up

- Highlights and notes, shared to clubs (Readium decorations + a `highlights` table).
- Spoiler-safe club discussion inside the reader, gated by the same position.
- AI reading companion ("story so far", questions about what you've read). The reader
  already knows the exact position (`Locator.totalProgression`), so anything sent to a model
  can be cut off at that point and never see text ahead of the reader.
- Report / block / filter in-app (App Store requirement for user content).
- Sign in with Apple (required on iOS once Google sign-in is offered).

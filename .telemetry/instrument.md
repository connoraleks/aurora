# Instrumentation guide (TelemetryDeck, hand-rolled sender)

No SDK on either platform: a signal is one JSON object posted to
`https://nom.telemetrydeck.com/v2/namespace/com.bookworms/`. There is no identify() or group()
call; every signal carries `clientUser = sha256("bookworms-usage-v1:<account uuid>")`.

## One source of names

`src/domain/usage-stats.ts` holds every signal (`USAGE_EVENTS`), screen (`SCREENS`), detail and
allowed value (`UsagePayloads`, `USAGE_PROPERTIES`), and the shared context lists. The iPhone
mirrors it in `ios/Aurora/Services/UsageStats.swift`. `src/domain/usage-parity.test.ts` parses
the Swift file and fails when names or values differ. Add a name on the website first.

## Website

| Piece | File | Job |
| --- | --- | --- |
| Definitions | `src/domain/usage-stats.ts` | Lists, `buildSignal`, `screenName`, `countScreenOnce`, `usageCookieOff` |
| Server sender | `src/lib/usage-stats.ts` | `trackUsage(type, payload)` from server actions, sent in `after()`; reads the off-switch cookie, and looks up the account's age without holding the action up. No layout or theme: the server can't see them and no cookie carries them |
| Browser sender | `src/lib/usage-client.ts` | `trackClient`, `trackScreen` (once per visit), `useNoResultsSignal`. Saves nothing in the browser: visit id and screens counted are in memory |
| Components | `src/components/usage-stats.tsx` | `<UsageStats>` (setup + screens), `<ErrorSignal>` (inside danger `Alert`), `<StoreLink>`, `<NoResultsSignal>` |
| Mount | `src/components/usage-stats-mount.tsx` | In the signed-in layout, Welcome and Join a club; skips the demo account |

Typed calls: `trackUsage("Book.added", { "Book.status": …, "Book.via": …, "Book.kind": … })`
will not compile with a missing detail or a value outside its list. Values that arrive from a
form or the database go through `fromList(LIST, value, fallback)`.

## iPhone

`UsageStats` (enum, `ios/Aurora/Services/UsageStats.swift`) has one helper per signal
(`bookAdded`, `progressLogged`, `readerOpened`, `clubJoined`, `discussionPosted`,
`friendRequested`, `storeOpened`, `searchNoResults`, `errorShown`, `onboardingFinished`,
`feedbackSent`) plus `.usageScreen("…")` and `.usageNoResults(kind, when:)` on views. The raw
`send` is private. Details chosen in code are enums; values from the database are checked
against a list and dropped or sent as "other" when unknown.

## Hook points

| Signal | Website | iPhone |
| --- | --- | --- |
| `Screen.viewed` | `<UsageStats>` on path change | `.usageScreen` on each screen |
| `Onboarding.finished` | `welcome/actions.ts` | `AuroraAPI.saveProfile` |
| `Book.added` | `books/actions.ts` (add, shelve, already read, series catch-up), `shelf/discover/actions.ts` | `SocialAPI.shelve(bookId:…via:)` (only when a row was inserted), `ensureShelfEntry`, `catchUpComics` |
| `Progress.logged` | `logProgressAction`, `updateShelfAction` (finished today) | `logManualProgress`, `finishToday` |
| `Reader.opened` | (no reader on the website) | `ReaderView`, `ComicReaderView` |
| `Club.joined` | `join/[code]/page.tsx`, `clubs/actions.ts` (create, accept invite) | `redeemInvite`, the in-app invite answer in `ClubInvitesAPI`, `createClub` |
| `Discussion.posted` | `postCommentAction` | `SocialAPI.postComment` |
| `Friend.requested` | `sendFriendRequestAction` (new request only) | `SocialAPI.addFriend` (new request only) |
| `Store.opened` | `<StoreLink>` in `get-a-copy.tsx` | `GetACopyCard` rows and the free ebook button |
| `Search.noResults` | `book-search.tsx`, `comic-search.tsx`, `friends/page.tsx` | `BookSearchSheet`, `FriendsView` |
| `Error.shown` | `<Alert tone="danger">` | `errorAlert` |
| `Feedback.sent` | `settings/actions.ts` | `FeedbackView` |

## Who never sends

Signed-out visitors (no account id), the App Review demo account (`USAGE_EXCLUDED_USERS`, by
hash), and anyone whose switch is off (`user_settings.share_usage_stats`, mirrored to the
`aurora-usage-stats` cookie / UserDefaults key).

The website keeps nothing in the browser for stats except that cookie, and only while stats are
off (`src/domain/usage-stats.test.ts` fails if `localStorage`, `sessionStorage` or another cookie
appears in the browser sender). The Privacy page says so.

## Checking it

- `npm test -- usage` runs the definitions, hash and parity tests; `ios/AuroraTests/UsageStatsTests.swift` covers the iPhone rules.
- Development builds and preview deploys send with `isTestMode: true`: switch the TelemetryDeck dashboard to Test Mode to see them, and confirm nothing lands in live data.
- A failed send never blocks or surfaces to the reader on either platform.

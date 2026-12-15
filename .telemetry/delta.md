# Delta: Current → Target (2026-12-15)

Target: 12 events. ADD 5 + CHANGE 5 + KEEP 2 = 12. Nothing removed or renamed.

### Add (not tracked today)
| Event | Category | Why |
|-------|----------|-----|
| `Discussion.posted` | collaboration | The funnel's last step ("talks in a club") has no signal today |
| `Friend.requested` | collaboration | Second way a new reader gets connected; needed for activation |
| `Store.opened` | navigation | Leaving the app through Get a copy is invisible to the database |
| `Search.noResults` | friction | Marks searches that fail without sending the words |
| `Error.shown` | friction | Shows which screens throw errors at readers |

### Change (tracked, wrong shape)
| Event | Changes |
|-------|---------|
| `Screen.viewed` | Once per screen per day (volume cap; see "As built" for the website). One shared name list: iPhone gains the ~20 names only the website has; Welcome is sent on web; sheets that act as screens get names (Story So Far, Find a book, Send feedback on web). |
| `Book.added` | New adds only on web (today moves count too). Sent from every add path on both platforms except Import. Adds `Book.via` and `Book.kind`. |
| `Progress.logged` | `Progress.mode` on iPhone too. Adds `Progress.via`. `Progress.finished` stays. |
| `Reader.opened` | Adds `Reader.kind`; also sent by the comic reader. The duplicate `Screen.viewed` "Reader" stays as a screen-reach row only. |
| `Club.joined` | Also sent when a reader creates a club (`Club.via: created`). |

### Keep (unchanged)
| Current Event | Target Event | Notes |
|--------------|-------------|-------|
| `Onboarding.finished` | `Onboarding.finished` | Same on both platforms |
| `Feedback.sent` | `Feedback.sent` | Same on both platforms |

### Context on every signal (new)
`BookWorms.channel`, `BookWorms.layout`, `BookWorms.theme`, `BookWorms.accountAge`, web app version,
iPhone build number, device model and text size. `BookWorms.platform` and the iOS version stay.

### Plumbing
1. One opt-out per account (new `user_settings` column) so the switch covers web and iPhone together; the per-device cookie/AppStorage keeps working as a cache.
2. App Review demo account never sends.
3. Parity test: the iPhone event and screen names must match the website's lists.
4. iPhone: small in-memory retry for signals made offline (bounded, dropped on quit).
5. Docs: `docs/ux-process.md` section 2, the privacy page wording, AGENTS.md rule.

### Outside the code (Connor)
- App Store Connect > App Privacy: add **Identifiers > User ID** (Analytics, not linked, not used for tracking). TelemetryDeck's guide says a hashed account id still counts as a user identifier; the label currently lists Product Interaction only.
- Build the eight charts in the TelemetryDeck dashboard (can be done in his browser on request).

### Order
1. Fix what's inconsistent (Book.added, Progress.logged, Club.joined, screen names, daily cap, context).
2. Add the five new events.
3. Account-level opt-out, demo-account exclusion, parity test, docs.

---

## As built (2026-12-15, approved by Connor: "Build the full plan")

Everything above is implemented in one pull request, web + iPhone. Where the build differs from the proposal:

- `Book.via` has no `preview` value: the iPhone's book preview is the website's book page, so both send `book page`. New value `file` (iPhone only): a file on the phone tied to a book that wasn't on the list yet.
- `Progress.mode: finished` is the "Finished it today" button on both platforms (the website now sends it too).
- `Error.shown` covers the website's red alerts and the iPhone's error alerts (`errorAlert`). Errors the iPhone shows as inline text in a sheet are not counted yet.
- The account switch is read with the other settings but saved on its own on iPhone, so a phone that hasn't heard it was turned off elsewhere can't turn it back on by saving another setting. A device that had the old per-device switch off hands that to the account once, instead of being switched back on.
- Screen names only one platform has: website only `Landing`, `Sign in` (never sent: signed out), `People`, `Reports inbox`; iPhone only `Reader`, `Story so far`. On iPhone, Discover is a mode of the Library and counts as `Discover` when opened.
- The website saves nothing in the browser for stats (a rule main gained while this was in review: no cookie, no storage, except the reader's own off switch). So on the website the visit id and the list of screens already counted live in memory: a screen counts once per visit rather than once per day, and a reload counts it again. The iPhone app keeps its list on the phone and stays once per day. People reached per screen is the same either way.
- For the same reason there is no details cookie. Signals the website sends from the server (a finished action: `Book.added`, `Progress.logged`, `Club.joined`, `Discussion.posted`, `Friend.requested`, `Onboarding.finished`, `Feedback.sent`) carry `BookWorms.accountAge` but not `BookWorms.layout` or `BookWorms.theme`; the ones the browser sends (`Screen.viewed`, `Store.opened`, `Search.noResults`, `Error.shown`) carry all three. Layout and theme charts for the website should be built on `Screen.viewed`.
- The off-switch cookie has two values: `off` (set in this browser before the switch was saved on the account) and `account-off` (a copy of the account). That is how the older choice is handed to the account once, without a flag in storage.
- New screen name `Acknowledgements` (both platforms).
- iPhone retry: signals that fail for lack of a connection wait in memory (at most 20) and go out with the next signal; they are dropped on quit, on sign-out and when the switch goes off.

Where the code lives: `.telemetry/instrument.md`.

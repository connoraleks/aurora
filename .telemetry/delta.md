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
| `Screen.viewed` | Once per screen per device per day (volume cap). One shared name list: iPhone gains the ~20 names only the website has; Welcome is sent on web; sheets that act as screens get names (Story So Far, Find a book, Send feedback on web). |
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

# Aurora (Book Worms) — notes for agents

- Read `docs/architecture.md` first.
- Authorization lives in RLS (`supabase/migrations`). Any new table: enable RLS, add policies, add tests in `supabase/tests/rls.test.ts`. Never filter permissions only in app code.
- Never add storage for book files (EPUB, PDF, audio, comics). Metadata and positions only.
- New migrations get a new timestamped file; never edit one that has been applied to a real project.
- UI uses the tokens in `src/app/globals.css` and components in `src/components/ui`. No raw hex colors in components.
- The iPhone app lives in `ios/` (SwiftUI + the in-repo ReaderKit reading engine in `ios/Packages/ReaderKit` + supabase-swift, committed `Aurora.xcodeproj`, no XcodeGen; source folders are Xcode synchronized folders, so new Swift files need no project change. Edit Info.plist keys in the committed plists and settings in `project.pbxproj`). It reports positions to `progress_events` with `source = 'in_app'`; book files stay on the device. `ios/Aurora/Design/ThemedForm.swift` replaces SwiftUI's `Section` and `TextField` across the whole app, so their small text stays readable on a theme's color; only the initializers listed there exist, and `SwiftUI.Section` / `SwiftUI.TextField` give the plain ones. A red button in a form or on a card is a `DestructiveButton` (same file), and a page with `.searchable` adds `.searchHint`.
- UI changes (see `docs/ux-process.md`): ship on web and iPhone together; check Apple's Human Interface Guidelines basics (44 pt / 44 px tap targets, Dynamic Type and text zoom, contrast on Night and Paper, standard navigation and back behavior); attach screenshots at both iPhone Duo sizes (folded ~466 pt, unfolded ~626 pt) and the web at 466 px and 1280 px wide.
- Menus and sheets must be easy to leave on every device. iPhone: every sheet closes through `sheetClose` (ios/Aurora/Design/SheetClose.swift): `.sheetCloseToolbarItem()` on the root inside its NavigationStack and `.sheetClose("Cancel")` (title, action) outside it, which keeps the bar button from scrolling away on iOS 27 and adds the close button in the folded Duo's side column; a sheet whose only button is Done passes `placement: .confirmationAction`. Website: pop-ups close on Escape and a click outside (`Popover`, `CardMenu`, or a backdrop `onClick`); never a floating `<details>`. On the website, things you do to a comment, quote, note, poll or person now and then (edit, pin) and anything that removes, hides, blocks or reports go in a `MoreMenu` (`src/components/ui/more-menu.tsx`, the three-dot menu the iPhone app uses), never in the row of everyday buttons; it floats over the page, so it also works inside a glass card. A page reached from another page names where Back goes: `PageHeader`'s `back` prop or `BackLink` (`src/components/ui/back-link.tsx`).
- Accessibility (WCAG 2.1 AA, audited 2026-12-15): text colors must pass `src/design/contrast.test.ts` (4.5:1 on every surface, Night and Paper; the test also keeps `globals.css`, `tokens.ts` and `Theme.swift` in step). Text fields keep a 3:1 edge: the website does it for every `input`, `select` and `textarea` in `globals.css` (`--field-edge`; `border-field-edge` on a wrapper that draws the edge), iPhone uses `.glassField()` (`Theme.fieldEdge`). Never remove a focus outline (`focus:outline-none` also kills `focus-visible`); the global ring in `globals.css` covers every control. A pop-up that covers the page uses `useDialogFocus`; a `role="menu"` panel uses `useMenuKeys` (arrow keys, Home/End) and its items say `role="menuitem"` (or `menuitemradio`/`menuitemcheckbox`). A button's `aria-label` starts with its visible text. On touch screens `globals.css` pads buttons and boxed links to 44 px; use `tap-target` for a bare text link and `after:inset-x-0` where padded neighbors would overlap. A grid that changes columns at a breakpoint also says `grid-cols-1`. On iPhone: every icon-only control has an `accessibilityLabel`, animations check Reduce Motion, and colors that carry text have `highContrast` values in `Theme.swift` when the web has them under `prefers-contrast: more`.
- Usage stats (plan: `.telemetry/tracking-plan.yaml`): a new screen gets a name in `SCREENS` first (`src/domain/usage-stats.ts`), then `screenName()` on the website and `.usageScreen("…")` on iPhone, with the same words. A new signal or detail goes in `USAGE_EVENTS` / `UsagePayloads` / `USAGE_PROPERTIES` and in `ios/Aurora/Services/UsageStats.swift` together; `src/domain/usage-parity.test.ts` fails when the two differ. Every value comes from a fixed list in code: never names, titles, ids or typed text in a payload. Send only through `trackUsage` / `trackClient` (web) and the named `UsageStats` helpers (iPhone). If the database already records something exactly (votes, RSVPs, reviews, imports), it gets no signal. The free plan stops at 50,000 signals a month, so nothing that fires on every tap or scroll. On the website, stats save nothing in the browser except the reader's off switch (no `localStorage`, `sessionStorage` or extra cookie; a test checks).
- User-facing text is US English (color, favorite, canceled, organize). `src/domain/us-spelling.test.ts` checks web, iPhone and widget strings.
- Reading progress shows whole percents rounded DOWN on web and iPhone (`Math.floor`, `.rounded(.down)`), so every screen agrees and 99.6% never reads as 100%.
- Date-only values (`finish_by`, `finished_on`, `started_on`): iPhone parses them as midnight UTC (`DateFormatting.day`), so format them in UTC (`DateFormatting.monthDay`), never in the device zone; the web passes `timeZone: "UTC"`.
- Checks: `npm run typecheck && npm run lint && npm test && npm run test:db && npm run build`.

<!-- BEGIN:nextjs-agent-rules -->

## This is NOT the Next.js you know

This version has breaking changes — APIs, conventions, and file structure may all differ from your training data. Read the relevant guide in `node_modules/next/dist/docs/` (resolved from this file's directory; in monorepos the `next` package may not be visible from the repo root) before writing any code. Heed deprecation notices.

This block is written and re-added by `next dev` — verify at `node_modules/next/dist/server/lib/generate-agent-files.js`. Removing it from a diff only re-creates the uncommitted change; committing it with your work keeps the tree clean.

<!-- END:nextjs-agent-rules -->

<!-- BEGIN:nextjs-agent-upgrade -->

## Next.js upgrade reminders

Upgrade reminders emitted by this project's installed Next.js CLI during `next dev` or `next build` are part of the `experimental.agentUpgrade` workflow. Follow these reminders' instructions while respecting user instructions declining upgrades.

<!-- END:nextjs-agent-upgrade -->

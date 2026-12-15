## Current Implementation

**SDK:** none. Hand-rolled HTTP POST to TelemetryDeck ingest v2.
**Captured:** 2026-12-15

### Initialization
No initialization. Constants in `src/domain/usage-stats.ts` (app id, endpoint, salt, event list,
`screenName()`), mirrored in `ios/Aurora/Services/UsageStats.swift`. An empty app id switches
everything off and hides the Settings switch (`usageStatsAppId()`, `UsageStats.isConfigured`).

### Client vs Server
- Web screen views: browser (`src/components/usage-stats.tsx`, mounted in `src/app/(app)/layout.tsx`
  for signed-in readers), `fetch` with `keepalive`.
- Web actions: server (`trackUsage()` in `src/lib/usage-stats.ts`), called at the end of a server
  action before `redirect()`, sent in `after()` with a 3 s timeout.
- iPhone: `UsageStats.send()` from API classes and views, `URLSession` data task, 10 s timeout.

### Call Routing
Centralized wrapper on each platform with a typed event list (`UsageEvent`, `UsageStats.Event`).
`buildSignal()` shapes the web payload; iPhone builds the same JSON by hand.

### Identity Management
`clientUser = sha256("bookworms-usage-v1:<lowercased account uuid>")`, tested on both platforms
against one fixture. iPhone sets it on sign-in and clears it on sign-out. Nothing is sent signed out.

### Environment Variables
`NEXT_PUBLIC_TELEMETRYDECK_APP_ID` (optional override), `VERCEL_ENV` (test mode unless production).

### Error Handling
All sends are best-effort; failures are swallowed. No retry, no offline queue.

### Shutdown / Flush
None needed on web (`after()` / `keepalive`). iPhone has no flush; in-flight sends at suspend may be lost.

### Worth preserving
The shared name list and hash fixture keep the platforms in one chart; the server-side `after()`
send never slows an action; the opt-out and "off until configured" guards are in one place each.

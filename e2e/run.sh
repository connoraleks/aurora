#!/bin/bash
# The click-through tests: starts a local Supabase (needs Docker), builds the website against it
# and runs Playwright. Arguments go to Playwright: `npm run test:e2e -- club --project=phone`.
#
# It leaves Supabase running so the next run starts at once (`npx supabase stop` ends it), and
# uses a build that is already there with SKIP_BUILD=1. See docs/click-through-tests.md.
set -euo pipefail
cd "$(dirname "$0")/.."

# Only the parts the website talks to: database, API, sign-in, storage and the mail catcher.
npx supabase start --exclude studio,imgproxy,edge-runtime,logflare,vector,postgres-meta,supavisor,realtime >/dev/null
# A database kept from an earlier run doesn't have the migrations added since.
npx supabase migration up >/dev/null
# These are the same on every machine and open nothing but this local copy.
eval "$(npx supabase status --output env 2>/dev/null | grep -E '^(API_URL|PUBLISHABLE_KEY|SECRET_KEY|MAILPIT_URL)=')"
export NEXT_PUBLIC_SUPABASE_URL="$API_URL" NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY="$PUBLISHABLE_KEY"
export SUPABASE_SECRET_KEY="$SECRET_KEY" MAILPIT_URL NEXT_PUBLIC_SITE_URL=http://localhost:3000 NEXT_TELEMETRY_DISABLED=1

[ -n "${SKIP_BUILD:-}" ] || npm run build
exec npx playwright test "$@"

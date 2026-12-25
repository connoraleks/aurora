# Aurora (Book Worms)

The rebuild of Book Worms: a social reading app for book clubs and reading friends.
Log progress however you read (paper, ebook, audiobook), discuss without spoilers, and plan meetings.

**Stack:** Next.js 16 (App Router) · TypeScript · Tailwind CSS 4 · Supabase (Postgres, Auth, RLS) · Vitest

## Ground rules

- **Never store, host or share book files.** The schema has no place for them on purpose.
- Every table has row-level security. Authorization lives in the database, so the web app and a future native app get the same rules.
- Kindle, Audible and Apple Books are DRM-locked; those reads are logged manually.
- App Store guideline 1.2: report, block and filtering exist from day one.

## Getting started

```bash
npm install
cp .env.example .env.local

# Option A: full local Supabase (needs Docker)
npm run db:start          # prints the API URL and publishable key for .env.local
npm run dev

# Option B: a hosted Supabase project
npx supabase link --project-ref <ref>
npx supabase db push      # applies supabase/migrations
```

Sign-in emails go to the local Inbucket UI (http://127.0.0.1:54324) when running Supabase locally.

## Tests

```bash
npm test          # domain logic (src/**/*.test.ts)
npm run test:db   # schema + RLS policies against a real Postgres (supabase/tests)
npm run test:e2e  # the website in a real browser, doing what readers do (needs Docker)
```

`test:db` needs `TEST_DATABASE_URL` pointing at any Postgres 15+ where the user can create databases.
It applies a small Supabase shim (`supabase/tests/supabase-shim.sql`) plus every migration into a
throwaway database, then runs queries as specific signed-in users so the policies are really exercised.
CI runs everything on each PR.

## Layout

| Path | What |
|---|---|
| `supabase/migrations/` | Schema, RLS policies and RPCs. The source of truth for authorization. |
| `supabase/tests/` | RLS tests and harness. |
| `supabase/config.jsonc` | Local Supabase config: email-code auth, Apple/Google placeholders, redirect URLs. |
| `src/domain/` | Pure TypeScript rules (progress maths, spoiler gate, invites, profanity filter). No framework imports. |
| `src/lib/supabase/` | Clients: browser, server (cookies), proxy (session refresh), request (cookie **or** bearer token). |
| `src/components/ui/` | The design system components. See `/design` for the living style guide. |
| `src/design/tokens.ts` | Design tokens as data, for generating native themes later. |
| `src/app/` | Routes. `(app)/` is the signed-in area. |
| `docs/architecture.md` | How auth, the schema and spoiler gating fit together. |
| `docs/deploy.md` | Production: Vercel, domain, environment variables, Supabase auth URLs. |

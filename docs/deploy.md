# Deploying the web app

Production runs on **Vercel** at **https://bookworms.live** (the old address
`bookworms.connoraleks.com` redirects there), backed by the hosted
Supabase project `amgprbtvwavtianzmgpy`.

| Piece | Where it is configured |
|---|---|
| Web app build + hosting | Vercel project imported from this repo. Every push to `main` deploys; every PR gets a preview URL. |
| Database schema, auth settings | `supabase/migrations/` and `supabase/config.jsonc` (`remotes.production`). The Supabase GitHub integration applies them on merge to `main`. |
| Sign-in email | Supabase Auth custom SMTP (Resend), sender `noreply@bookworms.live` once that domain is verified in Resend (was `noreply@connoraleks.com`). |
| DNS | Cloudflare: `bookworms.live` zone (site, mail) and `connoraleks.com` zone (old address). |
| Support mail | `support@bookworms.live`. |

## Environment variables (Vercel → Project → Settings → Environment Variables)

| Name | Value |
|---|---|
| `NEXT_PUBLIC_SUPABASE_URL` | `https://amgprbtvwavtianzmgpy.supabase.co` |
| `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` | Supabase dashboard → Project Settings → API Keys → publishable key |
| `NEXT_PUBLIC_SITE_URL` | `https://bookworms.live` |

All three are public by design (they ship to the browser). Never put a Supabase secret or
service-role key in a `NEXT_PUBLIC_` variable. These are read at build time, so redeploy after
changing them.

## First-time setup

1. Vercel: **Add New → Project**, import `connoraleks/aurora`. Framework preset Next.js, defaults
   for everything else. Add the three variables above, then **Deploy**.
2. Vercel → Project → **Settings → Domains**: add `bookworms.connoraleks.com`. Vercel shows a
   CNAME target.
3. Cloudflare → `connoraleks.com` → **DNS → Add record**: type `CNAME`, name `bookworms`, target
   the value Vercel showed, proxy status **DNS only** (grey cloud) so Vercel can issue the
   certificate. Vercel marks the domain valid within a few minutes.
4. Supabase auth URLs come from `remotes.production` in `supabase/config.jsonc` and are applied
   when that change merges. To check: Supabase dashboard → Authentication → URL Configuration
   should show the site URL `https://bookworms.live`.

## Changing the domain

Update `NEXT_PUBLIC_SITE_URL` in Vercel, the domain in Vercel and DNS, the
`remotes.production.auth` URLs in `supabase/config.jsonc`, `webURL` in
`ios/Aurora/App/AppConfig.swift`, the `webcredentials:` entry in `ios/Aurora/Aurora.entitlements`,
and the Google OAuth origin and authorized domain. Keep the old domain in Vercel set to redirect
(308) to the new one, and keep its `/auth/callback` in the redirect list until nobody uses it.

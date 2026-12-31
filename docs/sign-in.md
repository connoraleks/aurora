# Sign-in

Book Worms accounts work the same on the website and in the iPhone and Android apps (Android is being
built and isn't public yet).

The flow is "email first": Apple/Google, or an email and **Continue**. Accounts with a password then
get a password box (`public.sign_in_method`); new and passwordless accounts are emailed a 6-digit
code, which also creates the account. After a code sign-in we offer to add a password. That lookup
reveals whether an address has a password here, an accepted trade-off for a small friends app.

Email confirmation is on (`auth.email.enable_confirmations`): an account only gets a session once
its address is proved with a code. Both code emails (`magic_link` for a known address, `confirmation`
for a new one) use the same 6-digit template, and both are verified with `type: "email"`.

| Way in | Web | iPhone | Android | Setup |
|---|---|---|---|---|
| Email + password | ✓ | ✓ | ✓ | None. Offered right after an email-code sign-in, and under Profile → Sign-in (web) or the account menu → Set a password (app). |
| 6-digit email code | ✓ | ✓ | ✓ | None (Resend SMTP). Creates new accounts and doubles as "forgot password": sign in with a code, then set a new password. |
| Google | ✓ | ✓ | ✓ | Google Cloud + Supabase, below. The apps use a secure web page, so one web client covers all three. |
| Apple | opt-in | ✓ | ✓, on a web page | Paid Apple Developer team + Supabase, below. |

Apple and Google buttons appear on their own once the provider is switched on in Supabase; the web
caches that answer for five minutes, the iPhone app asks at launch, the Android app each time its
sign-in page comes up.

## How long you stay signed in

- **Web**: the session lives in cookies that last 400 days and are refreshed on each visit (`src/proxy.ts`).
  Sign-in now runs in server actions, so the cookie is set by the server. Safari limits cookies set by
  page script to 7 days, which used to sign people out weekly.
- **iPhone**: supabase-swift keeps the session in the Keychain and refreshes it, so it survives app
  restarts and reinstalls until you sign out.
- **Android**: the session is a file only the app can read, sealed with a key in the phone's key store
  and never backed up, so it survives restarts but not a reinstall or a new phone. Signing out deletes
  it with everything else the app kept (`auth/SealedSession.kt`, `data/SavedCopies.kt`).
- **Vercel preview links** (`*.vercel.app`) are separate sites with their own cookies, so each new
  preview asks you to sign in. A saved password makes that one tap.
- The Supabase free plan has no session time limit (`auth.sessions` in config is Pro-only).

## Google

1. [Google Cloud console](https://console.cloud.google.com/) → pick or create a project → **Google Auth
   Platform** (APIs & Services → OAuth consent screen). App name *Book Worms*, your support email,
   audience **External**. Under **Branding → Authorized domains** add `bookworms.live`.
2. **Audience**: click **Publish app** (otherwise only listed test users can sign in). Basic
   email/profile scopes need no Google review.
3. **Clients → Create client** → *Web application*.
   - Authorized JavaScript origins: `https://bookworms.live`
   - Authorized redirect URIs: `https://amgprbtvwavtianzmgpy.supabase.co/auth/v1/callback`
4. Supabase dashboard → **Authentication → Sign In / Providers → Google**: turn on, paste the client
   ID and secret, save. The client ID is also in `remotes.production.auth.external.google` in
   `supabase/config.jsonc`, so merges keep Google on; the secret stays in the dashboard only.

## Apple (needs the paid Apple Developer Program)

1. On the Mac, add to `ios/Config/Secrets.xcconfig`:
   `AURORA_ENTITLEMENTS = Aurora/Aurora.entitlements`
   With automatic signing, Xcode adds *Sign in with Apple* and *Associated Domains* to the App ID
   on the next build.
2. Supabase: the Apple provider is switched on with **Client IDs** `com.connoraleks.aurora` and no
   secret in `supabase/config.jsonc` (`remotes.production.auth.external.apple`), so the GitHub
   integration applies it on merge. That is all native iOS sign-in needs. Check it under
   **Authentication → Sign In / Providers → Apple** if the button doesn't appear.
3. Apple on the website (set up 2026-12-11):
   - Apple Developer → Identifiers → **Services IDs** `com.connoraleks.aurora.web`, Sign in with
     Apple configured with primary App ID `com.connoraleks.aurora`, domain
     `amgprbtvwavtianzmgpy.supabase.co`, return URL
     `https://amgprbtvwavtianzmgpy.supabase.co/auth/v1/callback`.
   - A Sign in with Apple **key** (.p8) signs the client secret. Keep the .p8 somewhere safe.
   - Supabase Apple provider: Client IDs `com.connoraleks.aurora.web,com.connoraleks.aurora`
     (mirrored in `config.jsonc`), secret pasted in the dashboard only.
   - Vercel: `AUTH_APPLE_ON_WEB=true`.
   - **Every 6 months** generate a new secret from the .p8 and paste it into Supabase, or Apple
     sign-in on the website **and in the Android app** stops working: Android has no Apple sign-in of
     its own, so it opens the same web page. The iPhone app isn't affected.

### Deleting an Apple account

Apple asks apps to revoke their Sign in with Apple tokens when someone deletes their account.
The iPhone app's Settings → Delete account asks Apple for a fresh authorization code and sends it
to `POST /api/v1/me/apple-revoke`, which swaps it for a token and revokes it
(`src/lib/apple-revoke.ts`). That needs one Vercel environment variable:
`APPLE_SIGN_IN_PRIVATE_KEY`, the full text of the Sign in with Apple `.p8` key (BEGIN/END lines
included). Without it the account is still deleted; only the revoke is skipped. If the key is
rotated, set `APPLE_SIGN_IN_KEY_ID` to the new key id.

## Password AutoFill between the app and the website

Set `APPLE_APP_ID` in Vercel to `<team id>.com.connoraleks.aurora` (the team id is
`DEVELOPMENT_TEAM` in `Secrets.xcconfig`) and redeploy. The site then serves
`/.well-known/apple-app-site-association`, and with the entitlements from step 1 above, iCloud
Keychain offers the same saved password in the app and on the site.

For the Android app, set `ANDROID_APP_CERTS` to the SHA-256 fingerprint of the key Google Play signs it
with (Play Console → App integrity → App signing key certificate) and redeploy. The site then serves
`/.well-known/assetlinks.json`: links to books and people open in the app, and Google's password
manager offers the same saved password in both. More than one key goes in separated by commas. To see
what a phone made of it: `adb shell pm get-app-links live.bookworms.app`.

## Keeping provider settings after merges

The Supabase GitHub integration applies `supabase/config.jsonc` (`remotes.production`) to the live
project on merge, and where the file and the dashboard differ the file wins. After switching a
provider on in the dashboard, mirror it in `remotes.production.auth.external` (client IDs are public;
secrets stay in the dashboard), or check after the next merge that it is still on.

# Dropbox

The iPhone app can open books from one folder of its own in the reader's Dropbox: **Apps > Book
Worms**. It only reads. Until the app has a Dropbox key (step 3) nothing in it mentions Dropbox.

## Setting it up (once)

1. Open https://www.dropbox.com/developers/apps and choose **Create app**: Scoped access, **App
   folder**, and the name **Book Worms** (it is also the folder's name; one that is taken needs
   another, and then the words in `DropboxSheet` and `PlacesView` change with it).
2. In the new app:
   - **Permissions:** tick `files.metadata.read` and `files.content.read`, then Submit. Leave every
     "write" one off.
   - **Settings > OAuth 2:** leave **Allow public clients (Implicit Grant & PKCE)** on **Allow**. The
     app comes back through `db-<App key>://2/token`, the address Dropbox's own iPhone kit uses
     without registering it. Only if signing in says the redirect is unknown, add it there.
3. Put the **App key** in `ios/Config/Aurora.xcconfig` as `AURORA_DROPBOX_KEY`. It is public by
   design. The **App secret** isn't used anywhere: don't copy it.
4. Try it with a real account (docs/release-checks.md), then add it to What's new, the website's
   support page and the privacy page.

## When people use it

A new Dropbox app can be linked by 500 people. Once 50 have, Dropbox gives two weeks to apply for
production status (Settings > Apply for production) and be approved; after that nobody new can
connect until it is. They don't look at an application before those 50.

## How it works

- Signing in happens on Dropbox's own page in a system browser sheet, so the app never sees a
  password (`DropboxSheet`, `Dropbox.Visit`: OAuth with PKCE). The sign-in is kept in the Keychain on
  that device only. The files' names and the account's email stay on the device too.
- `Domain/Dropbox.swift` says which files are books: an EPUB, a comic or an M4B is one each; MP3s and
  the like in a folder are one audiobook, named by the folder.
- Its name may only be used to point at the connection itself, and nothing may suggest that Dropbox
  made or endorses the app: https://www.dropbox.com/developers/reference/branding

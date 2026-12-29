# Checks before a release build

Two parts: what GitHub can check, and the few things only a real phone shows. Do both on the
commit the build is made from, before `ios/scripts/release-testflight.sh`. If main has
moved on since, `--commit <sha>` builds the one you checked.

## On GitHub

All four must be green on that commit of `main`: **CI**, **Click-through** (the website), **iPhone**
(the app's tests, with a phone's stack) and **iPhone click-through** (half an hour). They run on
pushes to `main`, and "Run workflow" starts one by hand. While an iPhone run is going only the newest
push waits for the next, so the one that counts is the last commit's. The iPhone run makes a Debug build, so the archive the
release script makes is the first Release build of that commit.

Then read what changed since the last build (`git log testflight/<last>..`) and add to the list
below anything new that a simulator can't show.

## On the phone (about 5 minutes)

On the development build, signed in to a real account, folded and then unfolded:

1. Open three book pages: one you're reading, one finished, one you want to read. Scroll each to
   the end.
2. Open a book from a club's discussion, then go back twice.
3. Read a few pages of an EPUB: turn pages quickly, unfold in the middle of it, close it, and see
   the new percent on Home.
4. Play an audiobook, lock the phone, pause and skip from the Lock Screen, then come back.
5. Start the reading timer and look at it on the Lock Screen and beside the clock.
6. Log progress from Home and from the widget. Both show the new place.
7. Have someone cheer or comment: the notification arrives and opens the right page.
8. Swipe the app away and open it again: it comes back where you were.
9. With iCloud on in Settings > Where your books live: add an EPUB, and see it in Files > iCloud Drive > Book Worms and on
   a second device signed in to the same Apple Account. Open it there (it downloads, on the page you
   left), then Remove download on one of the two and open it again.
10. If the home server code changed (`HomeServer*.swift`, `PlaceNetwork.swift`): connect a real
    Audiobookshelf server in Settings > Where your books live, by its address at home and by an https
    one if it has one. iOS asks about the local network the first time. Download an audiobook with
    several parts and lock the phone while it runs; play it with Wi-Fi off. The tests have only a
    pretend server (`SampleHomeServer`).
11. If the Dropbox code changed (`Dropbox*.swift`, `PlaceNetwork.swift`) and the build has its key:
    connect a real Dropbox, put an EPUB and a folder of MP3s in Apps > Book Worms on a computer, and
    open both. Then take the app out at dropbox.com/account/connected_apps: the place says "Sign in
    again" and does. The tests have only a pretend Dropbox (`SampleDropbox`).
12. If borrowing changed (`BookLending*.swift`, `OpenCopy.swift`, `CloudShares.swift`): it takes two
    phones with two Apple Accounts, both on the same kind of build. A build from Xcode uses
    CloudKit's development side and TestFlight and the App Store its production side, and they don't
    see each other. After a change to what is stored, deploy the schema first
    (docs/book-lending.md). Share an ebook, a comic and an audiobook with a club from one. From the
    other, away from its Wi-Fi, open each: no invitation is asked for. Open your own: theirs closes
    within about ten seconds, with your name. Ask for one offline for a day, say yes, and save it:
    it opens in airplane mode, and yours waits. Return it. Share the same ebook from both phones:
    the club has two copies. Stop sharing in Settings > Where your books live, and see the copy go
    from Settings > your name > iCloud > Storage. Share it again, take the book out of your library,
    and see it go again. Then turn borrowing off on `/reports` and see the open ones close. The
    tests have only a pretend iCloud (`SampleShares`).
Anything that closes the app, or loses what somebody typed or logged, stops the release.

# Checks before a release build

Two parts: what GitHub can check, and the few things only a real phone shows. Do both on the
commit the build is made from, before `ios/scripts/release-testflight.sh`.

## On GitHub

All three must be green on that commit of `main`: **CI**, **Click-through** (the website) and
**iPhone** (the app's tests and its click-through, with a phone's stack). All run on every push to
`main`, and "Run workflow" starts one by hand. A newer push to `main` stops an older iPhone run, so
the one that counts is the last commit's. The iPhone run makes a Debug build, so the archive the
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
12. If borrowing changed (`home-server/`, `BookLending*.swift`, `MyComputer.swift`,
    `ComputerClient.swift`): run Book Worms at home on a real computer from the download at
    `/at-home` and connect it. See the iCloud books arrive on it and share an ebook, a comic and an
    audiobook with a club. From a second account on another phone, away from home, open each: it
    reads from that computer. Open your own: theirs closes within about ten seconds, with your name.
    Turn the computer off while they read, and see what they are told. Ask for one offline for a
    day, say yes, and save it: it opens in airplane mode, and yours waits. Return it, then turn
    borrowing off on `/reports` and see the open ones close. The tests have only a pretend computer
    (`SampleComputer`).

Anything that closes the app, or loses what somebody typed or logged, stops the release.

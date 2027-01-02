# Borrowing a clubmate's book

A club member can open a clubmate's ebook, comic or audiobook on their iPhone, straight from the owner's
iCloud. Each member who shares a book adds a copy of it for the club, and one copy is one open book. The
owner always gets in: opening their own closes the borrower's. Reading with no connection takes the
owner's yes, for 1, 3 or 7 days.

Book files never pass through us. The rules are ours and the storage is the owner's.

| Who | Does |
|---|---|
| Our database (`20270405000200_book_file_lending.sql`, `20270405000400_one_copy_each.sql`) | Knows which books are shared with which club, who has one open or offline, and the address of each in its owner's iCloud. Gives that address only with a copy. |
| The owner's iPhone (`BookLendingStore`, `CloudShares`) | Puts a copy in their own iCloud, and takes it out once nothing is shared from it. |
| The borrower's iPhone (`OpenCopy`, `RemoteFile`) | Asks for a copy, reads the book from there, says every ten seconds (twenty for your own copy) that it is still open, and closes when told to. |
| The website | Shows and manages all of it. It has no reader, and sharing starts on the iPhone. |

## How many copies there are

As many as members of the club who share the book in that format. Nobody says a number, so nobody can
make one up (Connor, 2026-12-28). A borrower doesn't choose whose to read either: they press Read or
Listen, and `open_book_file` gives them a free one, the one they already have first (`app.copies_for`).
Their next time may be another member's, so the app follows the answer (`LocalBook.borrows`) and keeps
how far they were as a percent, because a place in one member's file may not exist in another's.

An owner whose copy is out offline gets a clubmate's free one like anybody else. Someone who shares the
book reads their own, so the club's page doesn't offer them the others.

A copy taken offline is one member's: the question goes to one owner, and only that owner's copy is out.

## How long a book is shared

Until its owner stops, which they can do on the club's page for the book or in Settings under Where your
books live, "Books you share" (on the website: Settings, Reading). It also ends by itself, for good, when
the owner leaves the club or is removed, and when the book leaves their library: triggers on
`club_memberships` and `user_books`. Coming back doesn't share it again. When their entry moves to another
book (two catalog entries joined, an import that had matched the wrong one), the share moves with it.
When a share ends, the owner's app takes the copy out of iCloud the next time it asks us.

A book its owner makes private stays shared but nobody can open it, and Settings says so.

## Who sees who has it

A club always sees that a copy is out. It sees whose hands it is in only where that person's reading is
open to the viewer (their library, "Reading now" for a book that is open, and a book they keep private).
Everybody else reads "Someone". An owner also knows who has it offline, because they said yes to them.
The rule is `app.who_has_it`.

## When a book closes

- The owner opens theirs, a clubmate's days offline start on that copy, or it isn't shared any more:
  at the borrower's next word, so within about ten seconds.
- No answer from us for 25 seconds: it closes by itself. We give a copy away after a minute without a
  word.
- An offline copy locks when its days are over, by the phone's own clock, and its file is deleted.
  Asked back early, it goes the next time that phone is online.

iCloud knows none of this. It would let anybody with the address read, and only the owner's app can
end a share. So a changed app could keep reading a book it once opened until its owner stops sharing
it. The people who get an address are members of a club the owner shared the book with.

## In iCloud

Container `iCloud.com.connoraleks.aurora`, private database. A shared book is a second copy: it takes
as much of the owner's storage as the book does.

- A zone for each book, `book-<reader id>-<key>`. The key is `shared_files.cloud_key`.
- `SharedBook`, one record called `book`: `endings` (list of text), `sizes` (list of whole numbers) and
  `pieceSize` (whole number).
- `BookPiece`, `<file>-<number>`: `data` (asset, 2 MB). Its parent is the record above. iCloud can't give
  part of a file, so these are what a page turn fetches.
- `cloudkit.share`, one, on the first record: public, read only, titled "Shared book". The address is
  all it takes to join, so nobody accepts an invitation. The record is shared and not the zone.

A borrower has to be signed in to iCloud. A share takes 100 people. What CloudKit fetches it leaves on
the disk for a while: `CloudShares` reads each piece and deletes it.

## Changing it, and the first release

A build from Xcode uses CloudKit's **development** side. TestFlight and the App Store use **production**,
which starts empty and refuses a record type or field it doesn't know. So, before the first release and
after a change to the list above:

1. Run a build from Xcode on an iPhone and share a book with a club. Development makes the types by
   itself, `cloudkit.share` too, but only once a book was really shared.
2. In [the CloudKit Console](https://icloud.developer.apple.com), pick the container, check that
   `SharedBook`, `BookPiece` and `cloudkit.share` are under Record Types, and choose Deploy Schema
   Changes. A type or field that is in production can't be taken out again.
3. Only then upload the build.

The App ID needs CloudKit under its iCloud capability. Xcode's automatic signing adds it from
`Aurora.entitlements` the first time a signed build is made.

## Trying it for real

The tests and the sample library have a pretend iCloud (`SampleShares`,
`-showcaseLending on|sharing|allowed|borrowed|lentout|off`), so before a release it takes two people with
two Apple Accounts, in one club, on the same kind of build. The steps are number 12 in
docs/release-checks.md. `ios/scripts/release-testflight.sh --internal-only` makes a build for both that
goes to nobody else.

## Turning it off

"Borrowing book files" on `/reports`: for everybody, or club by club. It works without an app update.
Open books close, and nobody gets an address. The copies stay in their owners' iCloud meanwhile, so
turning it on again brings everything back. Until then a member can still take theirs out in Settings,
under "Books you share".

## The home computer version

The first version read books from a program on the owner's own computer. It is complete in the history,
in commit `ef5d22b7`, and not part of what ships.

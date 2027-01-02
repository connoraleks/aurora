#if DEBUG
import SwiftUI
import UIKit

/// Plays a short scripted interaction for the showcase clips (`-showcaseScript <name>`): presses
/// buttons through their accessibility actions, scrolls, and turns reader pages, so a
/// screen recording shows the app being used without anyone at the simulator.
@MainActor
enum ShowcaseDriver {
    enum Step {
        case wait(Double)
        case tap(String)
        case scroll(CGFloat, Double)
        case turnPage
        // Timing (the perf-* scripts): every line lands in the showcase log with its time.
        /// Presses the first of these labels that is on screen.
        case tapFirst([String])
        /// Waits until something with this label is on screen (up to so many seconds).
        case waitFor(String, Double)
        /// Scrolls until the element with this label is near the top of the screen.
        case reveal(String)
        /// Notes a moment, e.g. just before a press.
        case mark(String)
        /// Waits until the sheet on top starts closing, and notes it.
        case waitSheetClosing(Double)
        /// Scrolls by this much a frame at a time (so every frame lays out), counting late frames.
        case scrollTimed(CGFloat, Double)
        // The reader's page turn (the curl-* scripts): CURL lines in the log are each turn's
        // timing (CurlTiming). Launch with `-curlSlow 8` to record a turn step by step.
        /// Taps a page turn, forward or back, and waits for it to land.
        case turn(Bool)
        /// Taps a page turn without waiting (taps in quick succession).
        case tapTurn(Bool)
        /// Taps the page at a point in the screen's unit square.
        case tapPage(CGPoint)
        /// Drags a page: from and to in the screen's unit square, how long the drag lasts,
        /// and the finger's sideways speed as it lifts (nil: the drag is called off).
        case drag(CGPoint, CGPoint, Double, CGFloat?)
        /// Turns the screen sideways (true) or upright, as rotating the phone does.
        case rotate(Bool)
    }

    /// The script named after `-showcaseScript`, if any.
    static var scriptName: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-showcaseScript"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static func script(named name: String) -> [Step] {
        switch name {
        case "home":
            return [.wait(2), .scroll(1100, 3.2), .wait(1.2), .scroll(-1100, 2), .wait(1.5)]
        // Settings, from the You tab (`showcase-you`).
        case "settings":
            return [.wait(2), .tap("Settings"), .wait(2)]
        // Settings > Reading.
        case "settings-reading":
            return [.wait(2), .tap("Settings"), .wait(2), .scroll(900, 0.8), .wait(2)]
        // Settings > Theme and colors.
        case "settings-theme":
            return [.wait(2), .tap("Settings"), .wait(2), .tap("Theme and colors…"), .wait(2.5)]
        // The Library's options (`showcase-library`), and a shelf style picked in them.
        case "library-options":
            return [.wait(4), .tap("Filter and view"), .wait(2)]
        case "library-shelf-style":
            return [.wait(4), .tap("Filter and view"), .wait(2), .tap("Oak"), .wait(2)]
        // Your files, from the Library (with `-showcaseCloud on`), and a book that has to download.
        case "library-files":
            return [.wait(4), .tap("See all"), .wait(2)]
        case "settings-files":
            return [.wait(2), .tap("Settings"), .wait(2), .scroll(1500, 0.8), .wait(2)]
        // Goals (`showcase-goals`): down the page, then the year's editor (both years in December).
        case "goals":
            return [.wait(2), .scroll(700, 1), .wait(1.5), .scroll(-700, 0.6), .wait(1), .tap("Change"), .wait(2)]
        // The bottom of Settings: Sign out and Delete account.
        case "settings-end":
            return [.wait(2), .tap("Settings"), .wait(2), .scroll(9000, 0.8), .wait(1), .scroll(3000, 0.4), .wait(1)]
        // Customize your page > Theme, from the You tab.
        case "you-theme":
            return [.wait(3), .tap("Customize your page"), .wait(2.5), .tap("Theme…"), .wait(2)]
        case "log":
            return [.wait(2.2), .tap("Log"), .wait(1.3), .tap("Page"), .wait(0.8),
                    .tap("Add 10 pages"), .wait(0.7), .tap("Add 10 pages"), .wait(1), .tap("Save"), .wait(3)]
        // With `-showcaseHome noformat`: Save asks how it's read.
        case "log-asks":
            return [.wait(3), .tap("Save"), .wait(1.5)]
        case "reader":
            return [.wait(2.5), .turnPage, .wait(1.5), .turnPage, .wait(1.5), .turnPage, .wait(2)]
        // Search inside the book (`-readerSearch <words>` opens the sheet with them): pick the
        // first result, which closes the sheet, jumps there and selects the words.
        case "reader-search":
            return [.wait(7), .tap("Page…"), .wait(2.5)]
        // The same, then highlighted (in your theme's color).
        case "reader-highlight":
            return [.wait(7), .tap("Page…"), .wait(2.5), .tap("Highlight"), .wait(1.5)]
        // One word's card, with what it means (`-readerSearch <word>`).
        case "reader-word":
            return [.wait(7), .tap("Page…"), .wait(2.5), .tap("Look Up"), .wait(3)]
        // Reading along with an audiobook: its button (with `-readerChrome 1`), the panel, follow
        // along waiting for a line, a line tapped, and pages turning by themselves (at 3.5×).
        // Listening needs `-readAlongEar words`, which reads the book out loud, in a way.
        case "readalong-sheet":
            return [.wait(3), .tap("Read along, or at a set pace"), .wait(2)]
        // What sharing covers, before iOS first asks (`-readAlong.knowsAboutSharing NO`).
        case "readalong-explain":
            return [.wait(3), .tap("Read along, or at a set pace"), .wait(1.5), .tap("Start listening"), .wait(2)]
        case "readalong-wait":
            return [.wait(3), .tap("Read along, or at a set pace"), .wait(1.5), .tapFirst(["Start listening", "Start"]), .wait(1), .tapFirst(["Continue"]), .wait(2.5)]
        case "readalong-follow":
            return [.wait(3), .tap("Read along, or at a set pace"), .wait(1.5), .tap("Start"), .wait(2),
                    .tapPage(CGPoint(x: 0.42, y: 0.36)), .wait(3), .mark("following"), .wait(60)]
        case "readalong-away":
            return [.wait(3), .tap("Read along, or at a set pace"), .wait(1.5), .tap("Start"), .wait(2),
                    .tapPage(CGPoint(x: 0.42, y: 0.36)), .wait(2), .turn(true), .wait(2.5)]
        case "readalong-controls":
            return [.wait(3), .tap("Read along, or at a set pace"), .wait(1.5), .tap("Start"), .wait(2),
                    .tapPage(CGPoint(x: 0.42, y: 0.36)), .wait(2), .tap("Show reader controls"), .wait(2)]
        // My pace (`-readAlong.version pace`): its panel, the highlight moving, and paused.
        case "pace-sheet":
            return [.wait(3), .tap("Read along, or at a set pace"), .wait(2)]
        case "pace-run":
            return [.wait(3), .tap("Read along, or at a set pace"), .wait(1.5), .tap("Start"), .wait(6), .mark("pacing"), .wait(60)]
        case "pace-paused":
            return [.wait(3), .tap("Read along, or at a set pace"), .wait(1.5), .tap("Start"), .wait(6), .tap("Pause"), .wait(2)]
        case "readalong-listen":
            return [.wait(3), .tap("Read along, or at a set pace"), .wait(1.5), .tap("Start listening"), .wait(1), .tapFirst(["Continue"]), .wait(9), .mark("listening"), .wait(45)]
        // The reader's sheets, from its controls (launch with `-readerChrome 1`).
        case "reader-settings":
            return [.wait(3), .tap("Themes and settings"), .wait(2)]
        case "reader-settings-end":
            return [.wait(3), .tap("Themes and settings"), .wait(1.5), .scroll(9000, 0.6), .wait(1)]
        case "reader-story":
            return [.wait(3), .tap("The Story So Far"), .wait(3)]
        // What the club said on the page: the comment button's menu, a comment on the page, a
        // chip opened, and the switches. The panel by selected words: `-readerSearch <words>`
        // with "reader-search" (it selects them).
        case "reader-club-menu":
            return [.wait(4), .tap("Comment to your club"), .wait(2)]
        case "reader-club-comment":
            return [.wait(4), .tap("Comment to your club"), .wait(1.5), .tap("This page…"), .wait(2.5)]
        case "reader-club-open":
            return [.wait(4), .tapFirst(["2 club comments", "1 club comment", "3 club reactions"]), .wait(2.5)]
        case "reader-club-reply":
            return [.wait(4), .tapFirst(["2 club comments"]), .wait(2.5), .tap("Comment options"), .wait(1.5), .tap("Reply"), .wait(2.5)]
        case "reader-club-settings":
            return [.wait(4), .tap("Comment to your club"), .wait(1.5), .tap("Club marks"), .wait(2.5)]
        // The same in the player (`-audioFile <path> -audioClub 41.02`).
        case "player-club-comment":
            return [.wait(8), .tap("Comment"), .wait(2.5)]
        case "player-club-open":
            return [.wait(8), .tapFirst(["1 club comment", "2 club comments"]), .wait(2.5)]
        case "reader-contents":
            return [.wait(3), .tap("Contents, bookmarks, highlights, quotes and words"), .wait(2)]
        case "reader-bookmarks", "reader-highlights", "reader-words":
            return [.wait(3), .tap("Bookmark this page"), .wait(0.5), .tap("Contents, bookmarks, highlights, quotes and words"), .wait(1.5),
                    .tap(name.dropFirst("reader-".count).capitalized), .wait(2)]
        // The comic reader's (`-layoutHarness comic`).
        case "comic-settings":
            return [.wait(3), .tap("Comic settings"), .wait(2)]
        case "comic-pages":
            return [.wait(3), .tap("Pages and bookmarks"), .wait(2)]
        case "comic-bookmarks":
            return [.wait(3), .tap("Bookmark this page"), .wait(0.5), .tap("Pages and bookmarks"), .wait(1.5), .tap("Bookmarks"), .wait(2)]
        // Home's invite card (`-showcaseHome invite,noclubs`), scrolled into view.
        case "home-invite":
            return [.wait(1.5), .scroll(300, 0.5)]
        // The goal card (`-showcaseHome newyear`): at the top of the screen, and with a goal just set on it.
        case "home-goal":
            return [.wait(1.5), .reveal("Fill your…"), .wait(1)]
        case "home-goal-set":
            return [.wait(1.5), .reveal("Fill your…"), .wait(1), .tap("Set my goal"), .wait(2)]
        // Set up your profile (`-layoutHarness welcome`) with "A friend" picked.
        case "welcome-friend":
            return [.wait(0.8), .tap("A friend")]
        case "club-more":
            return [.wait(2), .scroll(620, 0.6)]
        // From the club's room: where everyone is (its Books page), and its People page.
        case "club-books":
            return [.wait(2), .tap("You're at…"), .wait(2)]
        case "club-books-more":
            return [.wait(2), .tap("You're at…"), .wait(2), .scroll(620, 0.6)]
        // The club's other tabs, and the tabs staying at the top as Shelf scrolls.
        case "club-shelf":
            return [.wait(2), .tap("Shelf"), .wait(1.5)]
        case "club-shelf-more":
            return [.wait(2), .tap("Shelf"), .wait(1), .scroll(620, 0.6), .wait(1)]
        // The shelf's own buttons (`-showcaseHome clubadmin` for all but the club card). Past books
        // start with two picked from what members have read.
        case "club-past":
            return [.wait(2), .tap("Shelf"), .wait(1), .tap("Add past books"), .wait(3)]
        case "club-past-picked":
            return [.wait(2), .tap("Shelf"), .wait(1), .tap("Add past books"), .wait(3), .tap("Pick Ember Season"), .wait(1), .tap("Pick The Glass Orchard"), .wait(1.5)]
        // On the Books page: when the club read a book, and whether it's the favorite.
        case "club-past-change":
            return [.wait(2.5), .tap("Change Dracula"), .wait(2.5)]
        case "club-decorate":
            return [.wait(2), .tap("Shelf"), .wait(1), .tap("Decorate the club room"), .wait(3)]
        case "club-card":
            return [.wait(2), .tap("Shelf"), .wait(1), .tap("Club card"), .wait(3)]
        // Every book in common, on the club's page itself.
        case "club-common":
            return [.wait(2), .tap("Shelf"), .wait(1), .scroll(620, 0.6), .wait(1), .tap("All 6"), .wait(1.5)]
        // The club's library (`showcase-club-library`): a free book, the club's book with your own file,
        // one you have no file of, and "Add a free book". `-copyFixture free` lets "Read" find one.
        case "club-library-free":
            return [.wait(2.5), .tap("Frankenstein…"), .wait(2.5)]
        case "club-library-mine":
            return [.wait(2.5), .tap("The Lantern Keeper…"), .wait(2.5)]
        case "club-library-nocopy":
            return [.wait(2.5), .tap("A Map of Quiet Rivers…"), .wait(2.5)]
        case "club-library-add":
            return [.wait(2.5), .tap("Add a free book"), .wait(2.5)]
        // Books to borrow there: one with a copy free, one whose copies are all out, your own
        // (`-showcaseLending on`). "Share a book" is `-showcaseSheet share-book`: a script can't
        // press a row of the menu it is in.
        case "club-library-borrow":
            return [.wait(2.5), .tap("Salt and Starlight…"), .wait(2.5)]
        case "club-library-out":
            return [.wait(2.5), .tap("The Tidewater Almanac…"), .wait(2.5)]
        case "club-library-lent":
            return [.wait(2.5), .tap("Ember Season…"), .wait(2.5)]
        case "club-chat":
            return [.wait(2), .tap("Chat…"), .wait(2.5)]
        case "club-people":
            return [.wait(2), .tap("Members"), .wait(1), .tap("4 members"), .wait(2)]
        // Ways from a club to a book's page: the club page's title, an up next book, a book in
        // the vote, the discussion's title and the meeting's "Discussing …" line.
        case "club-book":
            return [.wait(2), .tap("The Lantern Keeper"), .wait(2.5)]
        case "club-upnext-book":
            return [.wait(2), .tap("You're at…"), .wait(2), .tap("A Map of Quiet Rivers…"), .wait(2.5)]
        case "club-vote":
            return [.wait(2), .scroll(400, 0.6), .wait(1), .tap("Vote…"), .wait(2.5)]
        // Sharing the vote, or Up next (`-showcaseHome clubadmin`, or `clubadmin+novote` for Up next),
        // and the switch that lets members (from `showcase-club`).
        case "club-vote-share":
            return [.wait(2.5), .tap("Share"), .wait(2.5)]
        case "club-upnext-share":
            return [.wait(2.5), .scroll(620, 0.6), .wait(1)]
        case "club-sharing":
            return [.wait(2.5), .tap("Club settings"), .wait(2.5), .scroll(900, 0.6), .wait(1)]
        // With `-showcaseHome sociable,nominating`: what to choose from before you type.
        case "club-vote-nominate":
            return [.wait(2.5), .tap("Nominate a book"), .wait(2.5)]
        case "club-vote-book":
            return [.wait(2), .scroll(400, 0.6), .wait(1), .tap("Vote…"), .wait(2), .tap("Step 1, Nominate"), .wait(1), .tap("Ember Season…"), .wait(2.5)]
        // From `club-vote` itself: two books tapped in order, and the steps before. With
        // `-showcaseHome sociable,voted` your vote is in; with `sociable,winner,voted` it's over.
        case "vote-tapped":
            return [.wait(2.5), .tap("Put Salt and Starlight…"), .wait(1), .tap("Put Ember Season…"), .wait(1.5)]
        case "vote-nominated":
            return [.wait(2.5), .tap("Step 1, Nominate"), .wait(1.5)]
        case "vote-mine":
            return [.wait(2.5), .tap("Step 2, Vote"), .wait(1.5)]
        // What won, started by an admin (`-showcaseHome sociable,winner,clubadmin`), from `club-vote`
        // or `club`; then what the page says once it is.
        case "winner-start":
            return [.wait(3), .tap("Start Ember Season"), .wait(1.5)]
        case "winner-started":
            return [.wait(3), .tap("Start Ember Season"), .wait(1.5), .tap("Start Ember Season"), .wait(2.5)]
        case "club-discussion":
            return [.wait(2), .tap("Discussion…"), .wait(2.5)]
        case "club-discussion-book":
            return [.wait(2), .tap("Discussion…"), .wait(2), .tap("The Lantern Keeper"), .wait(2.5)]
        case "club-meeting":
            return [.wait(2), .tap("Next meeting…"), .wait(2.5)]
        case "club-meeting-book":
            return [.wait(2), .tap("Next meeting…"), .wait(2), .tap("Discussing…"), .wait(2.5)]
        // Ways out of a meeting: its book's discussion, a guest's profile, and the club's name.
        case "club-meeting-discussion":
            return [.wait(2), .tap("Next meeting…"), .wait(2), .tap("Discussion"), .wait(2.5)]
        case "club-meeting-guest":
            return [.wait(2), .tap("Next meeting…"), .wait(2), .tap("Leo Martins"), .wait(2.5)]
        case "club-members":
            return [.wait(2), .tap("Members"), .wait(1.5)]
        // Home's "Listening to …?" card (with `-showcaseListening`): switched off for good, that
        // undone, and its switch in Settings.
        case "listening-off":
            return [.wait(3), .tap("Don't show again"), .wait(2)]
        case "listening-undo":
            return [.wait(3), .tap("Don't show again"), .wait(1.5), .tap("Won't ask again…"), .wait(2)]
        case "listening-settings":
            return [.wait(3), .tap("Settings"), .wait(2), .scroll(1700, 0.6), .wait(1)]
        // A genre on the book page, opening Discover on it.
        case "book-genre":
            return [.wait(2.5), .tap("Fantasy"), .wait(3)]
        // Social's Friends half, down at the activity: a name line over a sentence line.
        case "friends-activity":
            return [.wait(2.5), .scroll(760, 0.6), .wait(1)]
        // A cheer that earns Cheerleader (`-showcaseUnlockAfterCheer`): its card comes up by itself.
        case "cheer-unlock":
            return [.wait(3), .scroll(760, 0.6), .wait(1), .mark("cheer"), .tapFirst(["Applause", "Celebrate", "On fire"]), .waitFor("ACHIEVEMENT UNLOCKED", 5), .wait(4)]
        // Search (`-showcaseSearch th`), in its Books category: a book put on Want to read, which
        // then asks "Reading it now?", and one moved on to Reading now.
        case "search-want":
            return [.wait(3), .tap("Books"), .wait(1), .scroll(360, 0.5), .wait(0.8), .tap("Want to read The Mapmaker's Daughter"), .wait(1.5),
                    .tap("Want to read The Tidewater Almanac"), .wait(1.5), .tap("Reading it now?"), .wait(1.5)]
        // The same on an author's page (`showcase-author`).
        case "author-want":
            return [.wait(3), .tap("Want to read…"), .wait(1.5)]
        // The club's finish date as an admin (`showcase-club -showcaseHome clubadmin`).
        case "club-finish-by":
            return [.wait(3), .tap("Finish The Lantern Keeper…"), .wait(2.5)]
        // The club's Books page as an admin (`showcase-club-books -showcaseHome clubadmin`):
        // Mark finished asks first; then Cancel, or go ahead.
        case "club-finish":
            return [.wait(3), .tap("Mark finished"), .wait(1.5)]
        case "club-finish-confirm":
            return [.wait(3), .tap("Mark finished"), .wait(1.5), .tap("Mark finished"), .wait(1.5)]
        case "club-finish-cancel":
            return [.wait(3), .tap("Mark finished"), .wait(1.5), .tap("Cancel"), .wait(1.5)]
        // Further down a club or league page (with `-showcaseHome sociable`): the leaderboard on
        // `showcase-club-people`, and last week's podium on `showcase-league`.
        case "people-more":
            return [.wait(3), .scroll(900, 0.6), .wait(1)]
        case "league-last":
            return [.wait(3), .tap("Last week"), .wait(1.5)]
        case "discussion-more":
            return [.wait(2), .scroll(650, 0.6)]
        // The book page, further down: the cards under the header, and the bottom of the page.
        case "book-more":
            return [.wait(2.5), .scroll(600, 0.6)]
        case "book-end":
            return [.wait(2.5), .scroll(4000, 0.8)]
        // The whole summary open (`showcase-book-want`, unfolded sideways): beside it, the card on the left keeps its height.
        case "book-summary":
            return [.wait(2.5), .tap("Read more"), .wait(1)]
        // The book page's "More" card with a row open: its shelves, and its reading log.
        case "book-shelves":
            return [.wait(2.5), .scroll(4000, 0.8), .wait(0.8), .tap("Shelves…"), .wait(1), .scroll(4000, 0.6)]
        // How a copy of yours is lent (with `-showcaseHome lending`: who has it and who waits).
        case "book-lend":
            return [.wait(2.5), .tap("Lend this copy…"), .wait(1), .reveal("Lend this copy…")]
        case "book-log":
            return [.wait(2.5), .scroll(4000, 0.8), .wait(0.8), .tap("Reading log…"), .wait(1), .scroll(4000, 0.6)]
        // "Your highlights" open (the reader's marks kept on the account).
        // The row opens downward, so a short scroll keeps its heading on screen.
        case "book-highlights":
            return [.wait(2.5), .scroll(4000, 0.8), .wait(0.8), .tap("Your highlights…"), .wait(1), .scroll(100, 0.5)]
        // One highlight's menu, and the note sheet it opens.
        case "book-highlight-menu":
            return [.wait(2.5), .scroll(4000, 0.8), .wait(0.8), .tap("Your highlights…"), .wait(1), .scroll(100, 0.5), .wait(0.8),
                    .tap("Highlight options"), .wait(1)]
        case "book-highlight-note":
            return [.wait(2.5), .scroll(4000, 0.8), .wait(0.8), .tap("Your highlights…"), .wait(1), .scroll(100, 0.5), .wait(0.8),
                    .tap("Highlight options"), .wait(1), .tapFirst(["Add a note", "Edit note"]), .wait(1.5)]
        // The summary card with its ratings line open, and everyone with the book listed.
        case "book-readers":
            return [.wait(2.5), .tap("What readers say…"), .wait(0.6), .scroll(260, 0.5), .wait(0.5), .tap("Ana, Priya and Leo are reading it"), .wait(0.8)]
        // Timing runs: launch with `-showcaseLatency 90,1000` (see Showcase.latency) and read the
        // times off showcase-requests.log. PERF lines are the app's own marks (Perf.mark).
        case "perf-log":
            // On Home: open Log progress, add pages, Save. "sheet closing" is when the save
            // lets go of the sheet; PERF shelf.rows is when Home has the new progress.
            return [.wait(5), .mark("open log"), .tapFirst(["Log progress", "Log"]), .waitFor("Save", 5), .wait(1),
                    .tapFirst(["Page", "Pages"]), .wait(0.6), .tap("Add 10 pages"), .wait(0.6),
                    .mark("tap Save"), .tap("Save"), .waitSheetClosing(15), .wait(5), .mark("done")]
        case "perf-home":
            // Home, down and back three times, counting late frames (its backdrop glows with covers).
            return [.wait(5), .mark("scroll")] + (0 ..< 3).flatMap { _ in [Step.scrollTimed(1600, 1.5), .wait(0.3), .scrollTimed(-1600, 1.5), .wait(0.3)] } + [.mark("done")]
        case "perf-library":
            // In the Library (use -showcaseBooks 250): scroll down and back, counting late frames.
            return [.wait(5), .mark("scroll"), .scrollTimed(6000, 3), .wait(0.5), .scrollTimed(-6000, 3), .wait(1), .mark("done")]
        // Page turns by tap: three forward, three back.
        case "curl-taps":
            return [.wait(2.5), .mark("taps"), .turn(true), .wait(0.5), .turn(true), .wait(0.5), .turn(true), .wait(0.8),
                    .turn(false), .wait(0.5), .turn(false), .wait(0.5), .turn(false), .wait(1)]
        // Taps faster than a turn takes: each lands the one before.
        case "curl-rapid":
            var steps: [Step] = [.wait(2.5), .mark("rapid")]
            for _ in 0 ..< 6 { steps += [.tapTurn(true), .wait(0.12)] }
            steps.append(.wait(1))
            for _ in 0 ..< 6 { steps += [.tapTurn(false), .wait(0.12)] }
            steps.append(.wait(1.2))
            return steps
        // Page turns by finger: a slow pull right over, one let go early (falls back), a
        // flick, a pull from the top corner, and the same coming back.
        case "curl-drags":
            let drags: [Step] = [
                .drag(CGPoint(x: 0.9, y: 0.6), CGPoint(x: 0.1, y: 0.62), 1.2, -200),
                .drag(CGPoint(x: 0.9, y: 0.5), CGPoint(x: 0.55, y: 0.5), 0.8, 0),
                .drag(CGPoint(x: 0.85, y: 0.7), CGPoint(x: 0.6, y: 0.68), 0.12, -1800),
                .drag(CGPoint(x: 0.92, y: 0.12), CGPoint(x: 0.3, y: 0.45), 1.0, -300),
                .drag(CGPoint(x: 0.1, y: 0.6), CGPoint(x: 0.9, y: 0.6), 1.2, 200),
                .drag(CGPoint(x: 0.15, y: 0.4), CGPoint(x: 0.45, y: 0.42), 0.12, 1800),
            ]
            var steps: [Step] = [.wait(2.5), .mark("drags")]
            for drag in drags { steps += [drag, .wait(0.8)] }
            return steps
        // Rotating in the middle of a turn, sideways and back, then a turn each way.
        case "curl-rotate":
            return [.wait(2.5), .mark("rotate"), .tapTurn(true), .wait(0.15), .rotate(true), .wait(2), .turn(true), .wait(0.6),
                    .tapTurn(true), .wait(0.15), .rotate(false), .wait(2), .turn(false), .wait(1)]
        default:
            // `scroll-900`: any screen, that many points down.
            guard name.hasPrefix("scroll-"), let points = Double(name.dropFirst("scroll-".count)) else { return [] }
            return [.wait(2.5), .scroll(points, 0.6), .wait(1)]
        }
    }

    /// The script to run: `-showcaseLandscape` turns the screen sideways first (a two-page
    /// spread in the reader on a screen wide enough).
    static func steps(named name: String) -> [Step] {
        let steps = script(named: name)
        guard ProcessInfo.processInfo.arguments.contains("-showcaseLandscape") else { return steps }
        return [.wait(1.5), .rotate(true), .wait(1)] + steps
    }

    /// SwiftUI only builds its accessibility tree for an assistive client; switch on the
    /// automation mode XCTest uses so the buttons can be found and pressed.
    static func enableAccessibility() {
        guard let handle = dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW),
              let symbol = dlsym(handle, "_AXSSetAutomationEnabled") else { return }
        typealias SetEnabled = @convention(c) (Int32) -> Void
        unsafeBitCast(symbol, to: SetEnabled.self)(1)
    }

    static func run(_ steps: [Step]) async {
        for step in steps {
            switch step {
            case .wait(let seconds):
                try? await Task.sleep(for: .seconds(seconds))
            case .tap(let label):
                await drawn([label])
                if !tap(label) {
                    var labels: [String] = []
                    for w in windows { collect(w, into: &labels, depth: 0) }
                    ShowcaseRouter.log("DRIVER no element labelled \(label); saw \(labels.prefix(60))")
                }
            case .scroll(let dy, let duration):
                scroll(by: dy, duration: duration)
            case .reveal(let label):
                await drawn([label])
                if let y = top(of: label) { scroll(by: y - 120, duration: 0.6) }
            case .turnPage:
                topController()?.descendants.compactMap { $0 as? PagedReaderController }.first?.goForward()
            case .tapFirst(let labels):
                await drawn(labels)
                if let label = labels.first(where: { tap($0) }) {
                    ShowcaseRouter.log("DRIVER pressed \(label)")
                } else {
                    var seen: [String] = []
                    for w in windows { collect(w, into: &seen, depth: 0) }
                    ShowcaseRouter.log("DRIVER none of \(labels) on screen; saw \(seen.prefix(60))")
                }
            case .waitFor(let label, let timeout):
                let found = await poll(timeout) { isOnScreen(label) }
                ShowcaseRouter.log("DRIVER \(found ? "found" : "never found") \(label)")
            case .mark(let name):
                ShowcaseRouter.log("DRIVER mark \(name)")
            case .waitSheetClosing(let timeout):
                guard let sheet = topController(), sheet.presentingViewController != nil else {
                    ShowcaseRouter.log("DRIVER no sheet is up")
                    continue
                }
                let closed = await poll(timeout) { sheet.isBeingDismissed || sheet.presentingViewController == nil }
                ShowcaseRouter.log("DRIVER sheet \(closed ? "closing" : "still up after \(timeout)s")")
            case .scrollTimed(let dy, let duration):
                await FrameStepper.scroll(largestScrollView(), by: dy, duration: duration)
            case .turn(let forward):
                guard let reader else { continue }
                if forward { reader.goForward() } else { reader.goBackward() }
                _ = await poll(20) { !reader.debugIsTurning }
            case .tapTurn(let forward):
                if forward { reader?.goForward() } else { reader?.goBackward() }
            case .tapPage(let point):
                reader?.debugTap(at: point)
            case .drag(let from, let to, let duration, let release):
                guard let reader else { continue }
                await reader.debugDrag(from: from, to: to, duration: duration, release: release)
                _ = await poll(20) { !reader.debugIsTurning }
            case .rotate(let landscape):
                for scene in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) {
                    scene.requestGeometryUpdate(.iOS(interfaceOrientations: landscape ? .landscapeRight : .portrait)) { error in
                        ShowcaseRouter.log("DRIVER rotate refused: \(error.localizedDescription)")
                    }
                }
            }
        }
    }

    // MARK: Finding things

    private static var reader: PagedReaderController? {
        topController()?.descendants.compactMap { $0 as? PagedReaderController }.first
    }

    private static var windows: [UIWindow] {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).filter { !$0.isHidden }
    }

    private static func topController() -> UIViewController? {
        var vc = windows.first { $0.isKeyWindow }?.rootViewController
        while let presented = vc?.presentedViewController { vc = presented }
        return vc
    }

    /// The frontmost element with this label: searches the top presented screen first. A box to
    /// write in comes last, so "Reply" is a menu's row before it's the box behind the menu.
    @discardableResult
    static func tap(_ label: String) -> Bool {
        var roots: [UIView] = []
        if let top = topController()?.view { roots.append(top) }
        roots += windows.reversed()
        for boxes in [false, true] {
            for root in roots {
                if let element = find(label, in: root, depth: 0, boxes: boxes) {
                    return element.accessibilityActivate()
                }
            }
        }
        return false
    }

    private static func find(_ label: String, in object: NSObject, depth: Int, boxes: Bool = true) -> NSObject? {
        guard depth < 60 else { return nil }
        // "Shelves…" matches any label that starts with "Shelves" (a row's label ends in its value).
        if object.isAccessibilityElement, boxes || !(object is UITextInput), let own = object.accessibilityLabel,
           label.hasSuffix("…") ? own.hasPrefix(String(label.dropLast())) : own == label {
            return object
        }
        var children: [NSObject] = (object.accessibilityElements as? [NSObject]) ?? []
        if children.isEmpty {
            let count = object.accessibilityElementCount()
            if count != NSNotFound, count > 0 {
                children = (0 ..< count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
            }
        }
        if let view = object as? UIView, !view.isHidden, view.alpha > 0.01 { children += view.subviews }
        for child in children {
            if let found = find(label, in: child, depth: depth + 1, boxes: boxes) { return found }
        }
        return nil
    }

    private static func collect(_ object: NSObject, into labels: inout [String], depth: Int) {
        guard depth < 60 else { return }
        if object.isAccessibilityElement, let l = object.accessibilityLabel { labels.append(l) }
        var children: [NSObject] = (object.accessibilityElements as? [NSObject]) ?? []
        if children.isEmpty {
            let count = object.accessibilityElementCount()
            if count != NSNotFound, count > 0 { children = (0 ..< count).compactMap { object.accessibilityElement(at: $0) as? NSObject } }
        }
        if let view = object as? UIView { children += view.subviews }
        for c in children { collect(c, into: &labels, depth: depth + 1) }
    }

    private static func isOnScreen(_ label: String) -> Bool {
        var roots: [UIView] = []
        if let top = topController()?.view { roots.append(top) }
        roots += windows.reversed()
        return roots.contains { find(label, in: $0, depth: 0) != nil }
    }

    /// How far down the screen the element with this label starts.
    private static func top(of label: String) -> CGFloat? {
        guard let view = topController()?.view else { return nil }
        return find(label, in: view, depth: 0)?.accessibilityFrame.minY
    }

    /// Waits up to eight seconds for any of these: a slow Mac may not have drawn it yet.
    private static func drawn(_ labels: [String]) async {
        for _ in 0 ..< 20 {
            if labels.contains(where: { isOnScreen($0) }) { return }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    /// Checks every few milliseconds until `condition` holds; false if it never did in time.
    private static func poll(_ timeout: Double, _ condition: () -> Bool) async -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + timeout
        while ProcessInfo.processInfo.systemUptime < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    private static func largestScrollView() -> UIScrollView? {
        guard let root = topController()?.view else { return nil }
        let scrollViews = root.allSubviews.compactMap { $0 as? UIScrollView }
            .filter { $0.window != nil && $0.contentSize.height > $0.bounds.height + 40 && !($0 is UITextView) }
        return scrollViews.max(by: { $0.bounds.height * $0.bounds.width < $1.bounds.height * $1.bounds.width })
    }

    private static func scroll(by dy: CGFloat, duration: Double) {
        guard let scrollView = largestScrollView() else { return }
        let maxY = scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
        let minY = -scrollView.adjustedContentInset.top
        let target = min(maxY, max(minY, scrollView.contentOffset.y + dy))
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
            scrollView.contentOffset.y = target
        }
    }
}

/// Scrolls a frame at a time off the display's own clock and counts the frames that came
/// late: a frame that took over 1.5 frame times means the main thread was busy laying out.
@MainActor
private final class FrameStepper: NSObject {
    private let scrollView: UIScrollView
    private let from: CGFloat, to: CGFloat, duration: Double
    private var link: CADisplayLink?
    private var startedAt: CFTimeInterval = 0, lastAt: CFTimeInterval = 0
    private var frames = 0, late = 0, veryLate = 0
    private var worst: Double = 0
    private var done: CheckedContinuation<Void, Never>?

    static func scroll(_ scrollView: UIScrollView?, by dy: CGFloat, duration: Double) async {
        guard let scrollView else { return ShowcaseRouter.log("DRIVER nothing to scroll") }
        let stepper = FrameStepper(scrollView, by: dy, duration: duration)
        await withCheckedContinuation { stepper.start($0) }
    }

    private init(_ scrollView: UIScrollView, by dy: CGFloat, duration: Double) {
        self.scrollView = scrollView
        self.duration = duration
        let maxY = scrollView.contentSize.height - scrollView.bounds.height + scrollView.adjustedContentInset.bottom
        let minY = -scrollView.adjustedContentInset.top
        let start = scrollView.contentOffset.y
        from = start
        to = min(maxY, max(minY, start + dy))
        super.init()
    }

    private func start(_ continuation: CheckedContinuation<Void, Never>) {
        done = continuation
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func step(_ link: CADisplayLink) {
        if startedAt == 0 {
            startedAt = link.timestamp
        } else {
            // Against the display's own frame time, so it reads the same at 60 and 120 Hz.
            let gap = link.timestamp - lastAt, frame = max(link.duration, 1.0 / 120)
            frames += 1
            if gap > frame * 1.5 { late += 1 }
            if gap > frame * 3 { veryLate += 1 }
            worst = max(worst, gap * 1000)
        }
        lastAt = link.timestamp
        let t = min(1, (link.timestamp - startedAt) / duration)
        scrollView.contentOffset.y = from + (to - from) * CGFloat(t)
        guard t >= 1 else { return }
        link.invalidate()
        self.link = nil
        ShowcaseRouter.log(String(format: "DRIVER scrolled %.0f pt in %d frames: %d late, %d very late, worst %.0f ms (frame %.1f ms)",
                                  abs(to - from), frames, late, veryLate, worst, link.duration * 1000))
        done?.resume()
        done = nil
    }
}

private extension UIViewController {
    var descendants: [UIViewController] {
        [self] + children.flatMap(\.descendants) + (presentedViewController?.descendants ?? [])
    }
}

private extension UIView {
    var allSubviews: [UIView] { subviews + subviews.flatMap(\.allSubviews) }
}
#endif

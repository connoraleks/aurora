import XCTest

/// The screens the sample library can open on (`-layoutHarness showcase-<screen>`), each with words
/// only that screen has. Every launch passes through Home, and what Home says too ("Hollow Pines")
/// would pass before the screen opened. For the same reason a screen never follows one that says its
/// words too (search would after author). The goal is last: it needs its own launch (`open`).
enum SampleScreens {
    static let all: [(screen: String, says: String)] = [
        ("home", "Log"), ("library", "All books"), ("social", "Join with a code"), ("friends", "Dana Whitfield"), ("you", "Sam Lee"),
        ("author", "Born 1971"),
        ("book", "Log progress"), ("book-finished", "Write a review"), ("review", "Replies"), ("shelf", "Save a copy"), ("shelf-own", "Who can see it"), ("book-new", "The Tidewater Almanac"), ("book-want", "On your list"),
        ("search", "The Mapmaker's Daughter"), ("log", "Log progress"), ("series", "The Quiet Meridian"), ("reader", "Themes and settings"),
        ("stats", "Stats"), ("history", "Reading history"), ("goals", "Goals"), ("numbers", "Five stars"),
        ("club", "This week's book"), ("discussion", "What did you think?"), ("discussion-finished", "Fastest finish: Priya"), ("club-books", "Where everyone is"), ("club-people", "Ana Reyes"),
        ("club-polls", "Snack theme for Thursday?"), ("club-vote", "Pick the next book"), ("club-wishlists", "Club wishlists"), ("club-library", "Free for everyone"),
        ("profile", "Sam Lee"), ("friend", "Challenge to a duel"), ("league", "League and duels"),
        ("awards", "National Book Award"), ("award", "Official site"),
        ("lending", "Ask to borrow"), ("borrow", "Add a message"),
        ("club-goal", "Who's adding to it"),
    ]
}

extension XCUIApplication {
    /// Launches signed in on the sample library, at one of its screens.
    func open(_ screen: String, _ more: [String] = []) {
        // The reader's own controls start out hidden, so its test asks for them.
        // Books can't be dragged in these tests, which makes their hold menus answer at once (BookDrag.swift).
        launchArguments = ["-layoutHarness", "showcase-\(screen)", "-noBookDrags"] + (more.contains("-readerChrome") ? [] : ["-readerChrome", "1"]) + more
        // The sample club has a goal only when asked for one.
        if screen == "club-goal" { launchArguments += ["-showcaseHome", "sociable"] }
        launch()
    }

    /// Goes on to the next of the screens the app was launched with (`-showcaseNext`), without the
    /// ten or more seconds a launch takes.
    func openNext() {
        let signal = CFNotificationName("com.connoraleks.aurora.showcase.next" as CFString)
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), signal, nil, nil, true)
        // Long enough for the last screen to be gone.
        Thread.sleep(forTimeInterval: 1)
    }

    /// A button whose label has these words: a cover in the Library, a row of a menu.
    func button(_ words: String) -> XCUIElement {
        buttons.matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// Anything on screen whose label has these words.
    func text(_ words: String) -> XCUIElement {
        descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }
}

extension XCTestCase {
    func keepPicture(_ name: String, _ screenshot: XCUIScreenshot = XCUIScreen.main.screenshot()) {
        let picture = XCTAttachment(screenshot: screenshot)
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}

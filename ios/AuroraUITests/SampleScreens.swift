import XCTest

/// The screens the sample library can open on (`-layoutHarness showcase-<screen>`), each with words
/// only that screen has. Every launch passes through Home, and what Home says too ("Hollow Pines")
/// would pass before the screen opened.
enum SampleScreens {
    static let all: [(screen: String, says: String)] = [
        ("home", "Log"), ("library", "All books"), ("social", "Join with a code"), ("friends", "Dana Whitfield"), ("you", "Sam Lee"),
        ("search", "The Mapmaker's Daughter"), ("author", "Books by Ines Calder"),
        ("book", "Log progress"), ("book-finished", "Write a review"), ("book-new", "The Tidewater Almanac"),
        ("log", "Log progress"), ("reader", "Themes and settings"),
        ("stats", "Stats"), ("history", "Reading history"), ("goals", "Goals"),
        ("club", "Next book vote"), ("discussion", "Add a comment"), ("club-books", "Where everyone is"), ("club-people", "Ana Reyes"),
        ("club-polls", "Snack theme for Thursday?"), ("club-goal", "Who's adding to it"), ("club-wishlists", "Wishlist overlap"),
        ("profile", "Sam Lee"), ("friend", "Challenge to a duel"), ("league", "League and duels"),
    ]
}

extension XCUIApplication {
    /// Launches signed in on the sample library, at one of its screens.
    func open(_ screen: String, _ more: [String] = []) {
        // The reader's own controls start out hidden, so its test asks for them.
        launchArguments = ["-layoutHarness", "showcase-\(screen)", "-readerChrome", "1"] + more
        // The sample club has a goal only when asked for one.
        if screen == "club-goal" { launchArguments += ["-showcaseHome", "sociable"] }
        launch()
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

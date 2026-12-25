import XCTest

/// Uses the app the way a reader does, by tapping and typing. It runs signed in on the showcase's
/// made-up library (ShowcaseHarness), which answers every request inside the app, so nothing is
/// sent anywhere. `ios/scripts/check.sh click` runs these with a phone's amount of stack.
/// The website's are in `e2e/`: a new thing readers do gets a test in both.
final class ClickThroughTests: XCTestCase {
    private let app = XCUIApplication()

    override func setUp() {
        continueAfterFailure = false
    }

    // MARK: Signing in

    func testSignInAsksForEmailAndSaysWhenItCannotConnect() {
        app.launch()
        XCTAssertTrue(text("Sign in or create an account.").waitForExistence(timeout: 20))
        let email = app.textFields["Email"]
        email.tap()
        email.typeText("robin@example.com")
        app.buttons["Continue"].firstMatch.tap()
        // The check's build has no server to reach, so the page must say so and keep the email.
        XCTAssertTrue(text("Error:").waitForExistence(timeout: 40), "a failed sign-in says nothing")
        XCTAssertEqual(email.value as? String, "robin@example.com")
    }

    // MARK: Reading

    func testAddABookFromSearch() {
        open("search")
        let want = app.buttons["Want to read The Mapmaker's Daughter"].firstMatch
        reach(want)
        want.tap()
        XCTAssertTrue(text("Added to Want to read").waitForExistence(timeout: 10))
    }

    func testLogPagesFromTheBookPage() {
        open("book")
        let log = app.buttons["Log progress"].firstMatch
        reach(log)
        log.tap()
        XCTAssertTrue(app.navigationBars["Log progress"].waitForExistence(timeout: 10))
        app.buttons["Page"].firstMatch.tap()
        let ten = app.buttons["Add 10 pages"].firstMatch
        reach(ten)
        ten.tap()
        ten.tap()
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Log progress"].waitForNonExistence(timeout: 10), "the log sheet stayed open")
        // Page 161 of 384 and twenty more.
        XCTAssertTrue(text("47%").waitForExistence(timeout: 10), "the book page doesn't show the new place")
    }

    // MARK: You

    func testPickAReadyMadePicture() {
        open("you")
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 20))
        settings.tap()
        let add = app.buttons["Add a picture"].firstMatch
        reach(add)
        add.tap()
        let picker = app.navigationBars["Profile picture"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        let save = app.buttons["Save"].firstMatch
        XCTAssertFalse(save.isEnabled, "nothing is picked yet")
        keepPicture("picture-none")
        app.buttons["Rose"].firstMatch.tap()
        let owl = app.buttons["Owl"].firstMatch
        reach(owl)
        owl.tap()
        keepPicture("picture-owl")
        save.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 10), "the picture sheet stayed open")
        // The picker opens on what was saved.
        let change = app.buttons["Change picture"].firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 10))
        keepPicture("picture-saved")
        change.tap()
        XCTAssertTrue(app.buttons["Owl"].firstMatch.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Owl"].firstMatch.isSelected, "it doesn't open on the owl")
        XCTAssertTrue(app.buttons["Rose"].firstMatch.isSelected, "it doesn't open on rose")
    }

    /// Make it yours: a drawing tapped on the picture step opens the picture sheet on it.
    func testPickAPictureInMakeItYours() {
        open("home", ["-showcaseSheet", "makeityours", "-makeItYoursStep", "picture"])
        XCTAssertTrue(text("Choose your picture").waitForExistence(timeout: 20))
        keepPicture("make-it-yours-picture")
        let fox = app.buttons["Fox on ink"].firstMatch
        reach(fox)
        fox.tap()
        let picker = app.navigationBars["Profile picture"]
        XCTAssertTrue(picker.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Fox"].firstMatch.isSelected, "it doesn't open on the fox")
        XCTAssertTrue(app.buttons["Ink"].firstMatch.isSelected, "it doesn't open on ink")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 10), "the picture sheet stayed open")
        XCTAssertTrue(app.buttons["Change picture"].firstMatch.waitForExistence(timeout: 10))
        keepPicture("make-it-yours-picture-saved")
    }

    // MARK: Clubs

    func testCommentInAClubDiscussion() {
        open("discussion")
        let add = app.buttons["Add a comment"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 20))
        add.tap()
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "What did you think so far?")).firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 10))
        box.tap()
        box.typeText("The lamp is the best character.")
        app.buttons["Post"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["New comment"].waitForNonExistence(timeout: 10), "the comment sheet stayed open")
        let posted = text("The lamp is the best character.")
        reach(posted)
    }

    func testVoteForTheNextBook() {
        open("club")
        let vote = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Next book vote")).firstMatch
        reach(vote)
        vote.tap()
        let up = app.buttons["Move Salt and Starlight up"].firstMatch
        reach(up)
        up.tap()
        let cast = app.buttons["Cast my vote"].firstMatch
        reach(cast)
        cast.tap()
        XCTAssertTrue(text("Vote saved.").waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Update my vote"].waitForExistence(timeout: 10))
    }

    // MARK: Every screen

    /// Each screen opens, draws what it should and scrolls. With a phone's stack, a page too big
    /// for a phone closes the app here, as the book page did on 2026-12-24.
    func testEveryScreenOpens() {
        continueAfterFailure = true
        // Words that only that screen has: every launch passes through Home, and what Home says
        // too ("Hollow Pines") would pass before the screen opened.
        let screens: [(String, String)] = [
            ("home", "Log"), ("library", "All books"), ("social", "Join with a code"), ("friends", "Dana Whitfield"), ("you", "Sam Lee"),
            ("search", "The Mapmaker's Daughter"), ("author", "Books by Ines Calder"),
            ("book", "Log progress"), ("book-finished", "Write a review"), ("book-new", "The Tidewater Almanac"),
            ("log", "Log progress"), ("reader", "Themes and settings"),
            ("stats", "Stats"), ("history", "Reading history"), ("goals", "Goals"),
            ("club", "Next book vote"), ("discussion", "Add a comment"), ("club-books", "Where everyone is"), ("club-people", "Ana Reyes"),
            ("club-polls", "Snack theme for Thursday?"), ("club-goal", "Who's adding to it"), ("club-wishlists", "Wishlist overlap"),
            ("profile", "Sam Lee"), ("friend", "Challenge to a duel"), ("league", "League and duels"),
        ]
        for (screen, says) in screens {
            XCTContext.runActivity(named: screen) { _ in
                open(screen)
                XCTAssertTrue(text(says).waitForExistence(timeout: 20), "\(screen) doesn't show “\(says)”")
                keepPicture(screen)
                for _ in 0 ..< 3 where app.state == .runningForeground { app.swipeUp(velocity: .fast) }
                XCTAssertEqual(app.state, .runningForeground, "\(screen) closed the app")
            }
        }
    }

    // MARK: Helpers

    private func open(_ screen: String, _ more: [String] = []) {
        // The reader's own controls start out hidden, so its test asks for them.
        app.launchArguments = ["-layoutHarness", "showcase-\(screen)", "-readerChrome", "1"] + more
        // The sample club has a goal only when asked for one.
        if screen == "club-goal" { app.launchArguments += ["-showcaseHome", "sociable"] }
        app.launch()
    }

    /// Anything on screen whose label has these words.
    private func text(_ words: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", words)).firstMatch
    }

    /// Waits for it, then scrolls down until it can be tapped.
    private func reach(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        _ = element.waitForExistence(timeout: 20)
        for _ in 0 ..< 8 where !(element.exists && element.isHittable) { app.swipeUp() }
        XCTAssertTrue(element.exists && element.isHittable, "can't reach \(element)", file: file, line: line)
    }

    private func keepPicture(_ name: String) {
        let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        picture.name = name
        picture.lifetime = .keepAlways
        add(picture)
    }
}

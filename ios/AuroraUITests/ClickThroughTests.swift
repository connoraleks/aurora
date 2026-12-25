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
        for (screen, says) in SampleScreens.all {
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

    private func open(_ screen: String) {
        app.open(screen)
    }

    private func text(_ words: String) -> XCUIElement {
        app.text(words)
    }

    /// Waits for it, then scrolls down until it can be tapped.
    private func reach(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        _ = element.waitForExistence(timeout: 20)
        for _ in 0 ..< 8 where !(element.exists && element.isHittable) { app.swipeUp() }
        XCTAssertTrue(element.exists && element.isHittable, "can't reach \(element)", file: file, line: line)
    }
}

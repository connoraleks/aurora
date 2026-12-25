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
        XCTAssertTrue(text("Sign in or create an account.").waitForExistence(timeout: 40))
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
        XCTAssertTrue(text("Added to Want to read").waitForExistence(timeout: 20))
    }

    func testLogPagesFromTheBookPage() {
        open("book")
        let log = app.buttons["Log progress"].firstMatch
        reach(log)
        log.tap()
        XCTAssertTrue(app.navigationBars["Log progress"].waitForExistence(timeout: 20))
        app.buttons["Page"].firstMatch.tap()
        let ten = app.buttons["Add 10 pages"].firstMatch
        reach(ten)
        ten.tap()
        ten.tap()
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Log progress"].waitForNonExistence(timeout: 20), "the log sheet stayed open")
        // Page 161 of 384 and twenty more.
        XCTAssertTrue(text("47%").waitForExistence(timeout: 20), "the book page doesn't show the new place")
    }

    // MARK: You

    func testPickAReadyMadePicture() {
        open("you")
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 40))
        settings.tap()
        let add = app.buttons["Add a picture"].firstMatch
        reach(add)
        add.tap()
        let picker = app.navigationBars["Profile picture"]
        XCTAssertTrue(picker.waitForExistence(timeout: 20))
        let save = app.buttons["Save"].firstMatch
        XCTAssertFalse(save.isEnabled, "nothing is picked yet")
        keepPicture("picture-none")
        app.buttons["Rose"].firstMatch.tap()
        let owl = app.buttons["Owl"].firstMatch
        reach(owl)
        owl.tap()
        keepPicture("picture-owl")
        save.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 20), "the picture sheet stayed open")
        // The picker opens on what was saved.
        let change = app.buttons["Change picture"].firstMatch
        XCTAssertTrue(change.waitForExistence(timeout: 20))
        keepPicture("picture-saved")
        change.tap()
        XCTAssertTrue(app.buttons["Owl"].firstMatch.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Owl"].firstMatch.isSelected, "it doesn't open on the owl")
        XCTAssertTrue(app.buttons["Rose"].firstMatch.isSelected, "it doesn't open on rose")
    }

    /// Make it yours opens by itself for an account that hasn't had it, says why, and closes.
    func testMakeItYoursOpensByItselfAndCloses() {
        open("home", ["-makeItYoursDue"])
        let intro = text("A few quick ways")
        XCTAssertTrue(intro.waitForExistence(timeout: 40))
        XCTAssertTrue(text("Pick a theme").exists)
        keepPicture("make-it-yours-by-itself")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(intro.waitForNonExistence(timeout: 20), "it didn't close")
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 20))
        // Nothing takes its place, and it doesn't come back.
        XCTAssertFalse(intro.waitForExistence(timeout: 4))
    }

    /// Make it yours: a drawing tapped on the picture step opens the picture sheet on it.
    func testPickAPictureInMakeItYours() {
        open("home", ["-showcaseSheet", "makeityours", "-makeItYoursStep", "picture"])
        XCTAssertTrue(text("Choose your picture").waitForExistence(timeout: 40))
        keepPicture("make-it-yours-picture")
        let fox = app.buttons["Fox on ink"].firstMatch
        reach(fox)
        fox.tap()
        let picker = app.navigationBars["Profile picture"]
        XCTAssertTrue(picker.waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Fox"].firstMatch.isSelected, "it doesn't open on the fox")
        XCTAssertTrue(app.buttons["Ink"].firstMatch.isSelected, "it doesn't open on ink")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(picker.waitForNonExistence(timeout: 20), "the picture sheet stayed open")
        XCTAssertTrue(app.buttons["Change picture"].firstMatch.waitForExistence(timeout: 20))
        keepPicture("make-it-yours-picture-saved")
    }

    // MARK: Clubs

    func testCommentInAClubDiscussion() {
        open("discussion")
        let add = app.buttons["Add a comment"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 40))
        add.tap()
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "What did you think so far?")).firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 20))
        box.tap()
        box.typeText("The lamp is the best character.")
        app.buttons["Post"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["New comment"].waitForNonExistence(timeout: 20), "the comment sheet stayed open")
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
        XCTAssertTrue(text("Vote saved.").waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Update my vote"].waitForExistence(timeout: 20))
    }

    // MARK: Every screen

    /// Each screen opens, draws what it should and scrolls. With a phone's stack, a page too big
    /// for a phone closes the app here, as the book page did on 2026-12-24.
    func testEveryScreenOpens() {
        continueAfterFailure = true
        let names = SampleScreens.all.map(\.screen)
        var running = false
        for (place, (screen, says)) in SampleScreens.all.enumerated() {
            XCTContext.runActivity(named: screen) { _ in
                let rest = ["-showcaseNext", names[(place + 1)...].joined(separator: ",")]
                if running, screen != "club-goal" {
                    app.openNext()
                    // Going on inside the app is only the quick way: the sample library sometimes misses
                    // the next screen, and then a launch has the say. Not after a crash, which fails here.
                    if !text(says).waitForExistence(timeout: 20), app.state == .runningForeground {
                        print("Launched again for \(screen)")
                        app.open(screen, rest)
                    }
                } else {
                    app.open(screen, rest)
                }
                XCTAssertTrue(text(says).waitForExistence(timeout: 40), "\(screen) doesn't show “\(says)”")
                keepPicture(screen)
                running = scrollDown()
                XCTAssertEqual(app.state, .runningForeground, "\(screen) closed the app")
            }
        }
    }

    /// Three swipes. False when the app has to be started again: it closed, or XCTest lost track of
    /// its animations and now waits a full minute around every tap.
    private func scrollDown() -> Bool {
        for _ in 0 ..< 3 {
            guard app.state == .runningForeground else { return false }
            let start = Date()
            app.swipeUp(velocity: .fast)
            if Date().timeIntervalSince(start) > 45 { return false }
        }
        return app.state == .runningForeground
    }

    // MARK: Helpers

    private func open(_ screen: String, _ more: [String] = []) {
        app.open(screen, more)
    }

    private func text(_ words: String) -> XCUIElement {
        app.text(words)
    }

    /// Waits for it, then scrolls down until it can be tapped.
    private func reach(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        _ = element.waitForExistence(timeout: 40)
        for _ in 0 ..< 8 {
            if element.exists, element.isHittable { return }
            app.swipeUp()
        }
        XCTAssertTrue(element.exists && element.isHittable, "can't reach \(element)", file: file, line: line)
    }
}

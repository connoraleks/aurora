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

    func testKeepBooksInICloudAndOpenOneFromThere() {
        open("library", ["-showcaseCloud", "ask"])
        let yes = app.buttons["Keep in iCloud"].firstMatch
        reach(yes)
        keepPicture("icloud-ask")
        yes.tap()
        XCTAssertTrue(yes.waitForNonExistence(timeout: 20), "it goes on asking")
        let all = app.buttons["See all"].firstMatch
        reach(all)
        all.tap()
        XCTAssertTrue(app.navigationBars["Your files"].waitForExistence(timeout: 20))
        XCTAssertTrue(text("In your iCloud").waitForExistence(timeout: 20))
        keepPicture("icloud-files")
        // The sample's files can't be read, so opening one says so, offers another try and closes.
        let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "The Tidewater Almanac")).firstMatch
        reach(book)
        book.tap()
        XCTAssertTrue(app.buttons["Try again"].firstMatch.waitForExistence(timeout: 30))
        keepPicture("icloud-download")
        app.buttons["Cancel"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Your files"].waitForExistence(timeout: 20))
    }

    func testConnectAHomeServerAndOpenABookFromIt() {
        open("you", ["-showcaseServer", "none"])
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 40))
        settings.tap()
        let places = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Where your books live")).firstMatch
        XCTAssertTrue(app.navigationBars["Settings"].waitForExistence(timeout: 20))
        reach(places)
        places.tap()
        let connect = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Connect: Home server")).firstMatch
        XCTAssertTrue(connect.waitForExistence(timeout: 20))
        keepPicture("places")
        connect.tap()
        let address = app.textFields.firstMatch
        XCTAssertTrue(address.waitForExistence(timeout: 20))
        address.tap()
        address.typeText("books.local:13378\n")
        app.typeText("sam\n")
        app.typeText("wrong\n")
        XCTAssertTrue(text("isn't right").waitForExistence(timeout: 20), "it doesn't say the password is wrong")
        keepPicture("server-wrong-password")
        let password = app.secureTextFields.firstMatch
        password.tap()
        password.typeText(XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue + XCUIKeyboardKey.delete.rawValue)
        password.typeText("lantern\n")
        let server = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "13 books")).firstMatch
        XCTAssertTrue(server.waitForExistence(timeout: 30), "the server isn't in the list")
        server.tap()
        XCTAssertTrue(app.navigationBars["Home server"].waitForExistence(timeout: 20))
        keepPicture("server")
        let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "The Tidewater Almanac")).firstMatch
        reach(book)
        book.tap()
        XCTAssertTrue(app.buttons["Themes and settings"].firstMatch.waitForExistence(timeout: 40), "the book didn't open")
        keepPicture("server-book")
    }

    // MARK: Your bookcase

    func testLendABookByHoldingIt() {
        open("library")
        let lend = app.button("Lend this copy")
        // An ebook isn't a paper copy to lend.
        let ebook = app.button("The Lantern Keeper")
        reach(ebook)
        ebook.press(forDuration: 1.2)
        let recommend = app.button("Recommend to a friend")
        XCTAssertTrue(recommend.waitForExistence(timeout: 20), "holding a book doesn't open its menu")
        XCTAssertFalse(lend.exists, "it offers to lend an ebook")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.97)).tap()
        XCTAssertTrue(recommend.waitForNonExistence(timeout: 20))
        let book = app.button("Hollow Pines")
        reach(book)
        book.press(forDuration: 1.2)
        XCTAssertTrue(lend.waitForExistence(timeout: 20), "the menu doesn't offer to lend it")
        keepPicture("lend-menu")
        lend.tap()
        XCTAssertTrue(text("Friends can now borrow your paper copy").waitForExistence(timeout: 20))
        keepPicture("lend-lent")
        // The menu says so now, and opens how it's lent.
        XCTAssertTrue(lend.waitForNonExistence(timeout: 20))
        book.press(forDuration: 1.2)
        XCTAssertTrue(lend.waitForExistence(timeout: 20))
        lend.tap()
        XCTAssertTrue(app.navigationBars["Lend this copy"].waitForExistence(timeout: 20))
        let borrow = app.switches.matching(NSPredicate(format: "label CONTAINS %@", "Friends can borrow it")).firstMatch
        XCTAssertTrue(borrow.waitForExistence(timeout: 20))
        XCTAssertEqual(borrow.value as? String, "1", "it isn't on the lending shelf")
        keepPicture("lend-sheet")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Lend this copy"].waitForNonExistence(timeout: 20))
    }

    /// Under another sort a dropped book goes back, says why, and one tap puts it there in My order.
    func testADroppedBookSaysWhyItWentBack() {
        // Picked in the options: a sort given as a launch argument can't be changed while the app runs.
        openWithDrags([])
        let options = app.buttons["Filter and view"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 40))
        options.tap()
        let title = app.buttons["Title"].firstMatch
        reach(title)
        title.tap()
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(text("Sorted by title").waitForExistence(timeout: 40), "the Library doesn't say how it's sorted")
        let pines = cover("Hollow Pines"), salt = cover("Salt and Starlight")
        // By title Hollow Pines comes first; it is let go after Salt and Starlight.
        drag(pines, onto: salt, across: 0.9)
        XCTAssertTrue(text("so it went back").waitForExistence(timeout: 20), "it went back without a word")
        XCTAssertLessThan(pines.frame.minX, salt.frame.minX)
        keepPicture("library-went-back")
        pressToast("so it went back")
        XCTAssertTrue(text("Sorted by title").waitForNonExistence(timeout: 20), "it's still sorted by title")
        XCTAssertGreaterThan(pines.frame.minX, salt.frame.minX, "it isn't where it was let go")
    }

    /// A stack made by accident can be undone, and a book comes out of a stack by dragging it.
    func testDragABookOutOfAStack() {
        openWithDrags(["-library.arrange", "status.mine.0"])
        let pines = cover("Hollow Pines"), salt = cover("Salt and Starlight")
        drag(pines, onto: salt, across: 0.5)
        XCTAssertTrue(text("Stacked 2 books").waitForExistence(timeout: 20))
        keepPicture("library-stacked")
        pressToast("Stacked 2 books")
        XCTAssertTrue(pines.waitForExistence(timeout: 20), "Undo left them stacked")

        drag(pines, onto: salt, across: 0.5)
        XCTAssertTrue(pines.waitForNonExistence(timeout: 20))
        // Not the note, which starts with "Stacked".
        let stack = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Stack ")).firstMatch
        reach(stack)
        stack.tap()
        XCTAssertTrue(text("Drag a cover onto another").waitForExistence(timeout: 20))
        keepPicture("stack")
        // Down to the bar that shows along the bottom while a book is dragged.
        settle(pines)
        let bar = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 1)).withOffset(CGVector(dx: 0, dy: -60))
        pines.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.5, thenDragTo: bar, withVelocity: .slow, thenHoldForDuration: 1.5)
        XCTAssertTrue(text("Taken out of the stack").waitForExistence(timeout: 20), "it's still in the stack")
        keepPicture("stack-taken-out")
    }

    /// The Library with books that can be dragged, which the other tests leave out (SampleScreens.open).
    private func openWithDrags(_ more: [String]) {
        app.launchArguments = ["-layoutHarness", "showcase-library"] + more
        app.launch()
    }

    private func cover(_ title: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    }

    /// Waits until it's there and clear of the bottom of the screen.
    private func settle(_ book: XCUIElement) {
        XCTAssertTrue(book.waitForExistence(timeout: 60))
        for _ in 0 ..< 6 where book.frame.maxY > app.frame.maxY - 110 {
            app.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 1)
        }
    }

    /// Picks a book up and lets it go over another, `across` of the way from its left side.
    /// Held no longer than that: the hold menu opens next, and then the book doesn't come along.
    private func drag(_ book: XCUIElement, onto target: XCUIElement, across: CGFloat) {
        settle(book)
        settle(target)
        Thread.sleep(forTimeInterval: 2)
        book.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.5, thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: across, dy: 0.5)),
                   withVelocity: .slow, thenHoldForDuration: 1.5)
    }

    /// The button at the end of the note along the bottom; VoiceOver reads the two as one.
    private func pressToast(_ words: String) {
        text(words).coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
    }

    func testChangeTheShelvesFromTheLibrary() {
        open("library", ["-showcaseShelf", "walnut|plant,cat"])
        let options = app.buttons["Filter and view"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 40))
        options.tap()
        let oak = app.buttons["Oak"].firstMatch
        reach(oak)
        XCTAssertTrue(app.buttons["Walnut"].firstMatch.isSelected, "it doesn't open on your shelves")
        oak.tap()
        XCTAssertTrue(oak.isSelected, "picking Oak did nothing")
        keepPicture("library-shelf-style")
        // The way to the rest: it opens once the options are away.
        let rest = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Bookcase look")).firstMatch
        reach(rest)
        rest.tap()
        XCTAssertTrue(app.navigationBars["Bookcase look"].waitForExistence(timeout: 20))
    }

    func testBookcaseLookFromThemeAndColors() {
        open("you", ["-showcaseShelf", "walnut|plant,cat"])
        let settings = app.buttons["Settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 40))
        settings.tap()
        let theme = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Theme and colors")).firstMatch
        reach(theme)
        theme.tap()
        XCTAssertTrue(app.navigationBars["Theme"].waitForExistence(timeout: 20))
        let look = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Bookcase look")).firstMatch
        reach(look)
        keepPicture("theme-bookcase-row")
        look.tap()
        XCTAssertTrue(app.navigationBars["Bookcase look"].waitForExistence(timeout: 20))
        let save = app.buttons["Save"].firstMatch
        XCTAssertFalse(save.isEnabled, "nothing has changed yet")
        let glass = app.buttons["Glass"].firstMatch
        reach(glass)
        glass.tap()
        XCTAssertTrue(save.isEnabled, "a new shelf style can't be saved from here")
        // Back to the colors, with the pick kept for the one Save.
        app.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back' OR label == 'Theme'")).firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Theme"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Save"].firstMatch.isEnabled, "going back lost the pick")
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

    /// Reading a club's book: an emoji and a comment on selected words, a comment on the page, and
    /// opening what clubmates said.
    func testCommentAndReactWhileReading() {
        open("reader")
        let comment = app.buttons["Comment to your club"].firstMatch
        XCTAssertTrue(comment.waitForExistence(timeout: 40), "no comment button on a club's book")
        // Press a word and drag: the panel has the emoji and Comment.
        func select() {
            let page = app.windows.firstMatch
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
                .press(forDuration: 0.8, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.44)))
        }
        select()
        let wow = app.buttons["React: Wow"].firstMatch
        XCTAssertTrue(wow.waitForExistence(timeout: 10), "selecting words doesn't bring up the emoji")
        keepPicture("reader-club-panel")
        wow.tap()
        XCTAssertTrue(wow.waitForNonExistence(timeout: 10), "the panel stayed up")
        XCTAssertTrue(app.buttons["1 club reaction"].firstMatch.waitForExistence(timeout: 20), "the reaction isn't on the page")
        keepPicture("reader-club-reacted")
        let marked = app.buttons.matching(NSPredicate(format: "label CONTAINS 'club comment'"))
        let before = marked.count

        // A comment on the page, from the button. The panel put the controls away; a tap at the
        // page's foot brings them back.
        let foot = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93))
        foot.tap()
        XCTAssertTrue(comment.waitForExistence(timeout: 10))
        comment.tap()
        let thisPage = text("This page")
        XCTAssertTrue(thisPage.waitForExistence(timeout: 10))
        keepPicture("reader-club-menu")
        thisPage.tap()
        let post = app.buttons["Post"].firstMatch
        XCTAssertTrue(post.waitForExistence(timeout: 20), "no sheet to write in")
        XCTAssertFalse(post.isEnabled, "nothing is written yet")
        app.typeText("What a storm.")
        keepPicture("reader-club-comment")
        post.tap()
        XCTAssertTrue(post.waitForNonExistence(timeout: 20), "the comment didn't post")
        // Its chip shows once the controls are away again.
        foot.tap()
        XCTAssertTrue(marked.element(boundBy: before).waitForExistence(timeout: 20), "the comment isn't marked on the page")
        keepPicture("reader-club-marks")
    }

    /// Listening goes on while the reader is elsewhere in the app, and the book opens at the
    /// narrator, still listening. The narrator is the sample's own (`RehearsalEar`).
    func testListeningGoesOnWithTheBookClosed() {
        open("reader", ["-readAlongEar", "words", "-readAlongRate", "3", "-readAlong.version", "listen", "-readAlong.knowsAboutSharing", "YES"])
        let headphones = app.buttons["Read along, or at a set pace"].firstMatch
        XCTAssertTrue(headphones.waitForExistence(timeout: 40))
        headphones.tap()
        let start = app.buttons["Start listening"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        XCTAssertTrue(start.waitForNonExistence(timeout: 10))
        // The narrator needs a few words before their place is found.
        Thread.sleep(forTimeInterval: 8)
        let foot = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.93))
        if !headphones.exists { foot.tap() }
        XCTAssertTrue(headphones.waitForExistence(timeout: 10))
        XCTAssertTrue(headphones.isSelected, "it isn't listening")
        let slider = app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Position in book'")).firstMatch
        let before = percent(slider)
        app.buttons["Close book"].firstMatch.tap()

        let again = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Continue'")).firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 20))
        keepPicture("listening-elsewhere")
        Thread.sleep(forTimeInterval: 25)
        reach(again)
        again.tap()
        XCTAssertTrue(headphones.waitForExistence(timeout: 20))
        XCTAssertTrue(headphones.isSelected, "Listening ended with the book closed")
        XCTAssertGreaterThan(percent(slider), before, "the place didn't move with the narrator")
        keepPicture("listening-again")
    }

    /// Sharing ended by itself: the message over the page starts Listening again in one tap.
    func testListenAgainWhenSharingEnds() {
        open("reader", ["-readAlongEar", "words", "-readAlongRate", "3", "-readAlongEndsAfter", "3", "-readAlong.version", "listen", "-readAlong.knowsAboutSharing", "YES"])
        let headphones = app.buttons["Read along, or at a set pace"].firstMatch
        XCTAssertTrue(headphones.waitForExistence(timeout: 40))
        headphones.tap()
        let start = app.buttons["Start listening"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 10))
        start.tap()
        let again = app.buttons["Listen again"].firstMatch
        XCTAssertTrue(again.waitForExistence(timeout: 30))
        XCTAssertFalse(app.buttons["Follow along"].exists)
        keepPicture("listen-again")
        again.tap()
        XCTAssertTrue(again.waitForNonExistence(timeout: 5), "it didn't start again")
        // The stand-in ends each time, so the message coming back means it listened in between.
        XCTAssertTrue(again.waitForExistence(timeout: 30))
    }

    private func percent(_ slider: XCUIElement) -> Int {
        XCTAssertTrue(slider.waitForExistence(timeout: 10))
        return Int((slider.value as? String ?? "").prefix { $0.isNumber }) ?? 0
    }

    /// The text size and page color are at the top of the reader's settings, with no scrolling. The
    /// arrows either side of the size's slider move it 10% at a time.
    func testChangeTheTextSizeByTheArrows() {
        open("reader")
        let settings = app.buttons["Themes and settings"].firstMatch
        XCTAssertTrue(settings.waitForExistence(timeout: 40))
        settings.tap()
        let size = app.sliders["Text size"].firstMatch
        let larger = app.buttons["Larger text"].firstMatch, smaller = app.buttons["Smaller text"].firstMatch
        XCTAssertTrue(size.waitForExistence(timeout: 20), "no text size in the settings")
        XCTAssertTrue(larger.isHittable && smaller.isHittable, "the arrows need a scroll")
        XCTAssertTrue(app.buttons["Sepia"].firstMatch.isHittable, "the page colors need a scroll")
        func percent() -> Int { Int((size.value as? String ?? "").filter(\.isNumber)) ?? 0 }
        let before = percent()
        XCTAssertGreaterThan(before, 0, "the slider says \(String(describing: size.value))")
        larger.tap()
        larger.tap()
        XCTAssertEqual(percent(), before + 20)
        keepPicture("reader-text-size")
        smaller.tap()
        smaller.tap()
        XCTAssertEqual(percent(), before)
    }

    /// Reply on the second comment about a passage answers that one, and says so until it's sent.
    func testReplyToTheSecondCommentWhileReading() {
        // The marks are put away while the controls are up.
        open("reader", ["-readerChrome", "0"])
        let chip = app.buttons["2 club comments"].firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 40), "no comments marked on the page")
        chip.tap()
        let second = app.buttons.matching(NSPredicate(format: "label == 'Comment options'")).element(boundBy: 1)
        reach(second)
        second.tap()
        let reply = app.buttons["Reply"].firstMatch
        XCTAssertTrue(reply.waitForExistence(timeout: 10))
        reply.tap()
        let answering = text("Replying to Leo Martins")
        XCTAssertTrue(answering.waitForExistence(timeout: 10), "it doesn't say who is answered")
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 5)
        app.typeText("On purpose, I think.")
        keepPicture("reader-club-reply")
        app.buttons["Send"].firstMatch.tap()
        XCTAssertTrue(answering.waitForNonExistence(timeout: 20), "the reply didn't send")
        XCTAssertTrue(text("On purpose, I think.").waitForExistence(timeout: 20))
    }

    /// Holding one word selects it, and its end can be dragged on to take in a sentence. Look Up
    /// on one word still opens the word sheet, where it can be saved.
    func testDragOneWordOutToASentence() {
        open("reader")
        XCTAssertTrue(app.buttons["Comment to your club"].firstMatch.waitForExistence(timeout: 40))
        let page = app.windows.firstMatch
        let word = page.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
        let lookUp = app.buttons["Look Up"].firstMatch, saveWord = app.buttons["Save word"].firstMatch
        word.press(forDuration: 0.8)
        XCTAssertTrue(lookUp.waitForExistence(timeout: 10), "holding a word doesn't select it")
        XCTAssertFalse(saveWord.exists, "holding a word opens the word sheet over the page")
        keepPicture("reader-one-word")

        lookUp.tap()
        XCTAssertTrue(saveWord.waitForExistence(timeout: 20), "Look Up on a word doesn't open the word sheet")
        // What it means is there without another tap, whichever word is under the finger.
        let answer = app.descendants(matching: .any).matching(NSPredicate(format: "identifier IN {'word-meaning', 'word-not-found'}")).firstMatch
        XCTAssertTrue(answer.waitForExistence(timeout: 10), "the card doesn't look the word up")
        keepPicture("reader-word-card")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(saveWord.waitForNonExistence(timeout: 20))

        word.press(forDuration: 0.8)
        XCTAssertTrue(lookUp.waitForExistence(timeout: 10))
        let end = app.descendants(matching: .any)["End of selection"].firstMatch
        XCTAssertTrue(end.waitForExistence(timeout: 10))
        end.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            .press(forDuration: 0.2, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
        // More than a word: Quote is where Look Up was.
        XCTAssertTrue(app.buttons["Quote"].firstMatch.waitForExistence(timeout: 10), "the word didn't grow into a sentence")
        XCTAssertFalse(lookUp.exists)
        keepPicture("reader-sentence")
        app.buttons["Comment"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Post"].firstMatch.waitForExistence(timeout: 20))
        let quote = text("“").label
        XCTAssertGreaterThan(quote.split(separator: " ").count, 4, "only “\(quote)” was selected")
    }

    /// Highlight is a toggle: it highlights words that aren't all highlighted, and takes the
    /// highlight off words that are.
    func testHighlightIsAToggle() {
        open("reader")
        XCTAssertTrue(app.buttons["Comment to your club"].firstMatch.waitForExistence(timeout: 40))
        let page = app.windows.firstMatch
        let word = page.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.4))
        let highlight = app.buttons["Highlight"].firstMatch, unhighlight = app.buttons["Unhighlight"].firstMatch
        func holdSentence() {
            word.press(forDuration: 0.8)
            let end = app.descendants(matching: .any)["End of selection"].firstMatch
            XCTAssertTrue(end.waitForExistence(timeout: 10))
            end.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .press(forDuration: 0.2, thenDragTo: page.coordinate(withNormalizedOffset: CGVector(dx: 0.6, dy: 0.5)))
            XCTAssertTrue(app.buttons["Quote"].firstMatch.waitForExistence(timeout: 10))
        }

        word.press(forDuration: 0.8)
        // Highlights are kept between runs: one that stopped halfway leaves its own.
        if !highlight.waitForExistence(timeout: 10), unhighlight.exists {
            unhighlight.tap()
            word.press(forDuration: 0.8)
        }
        XCTAssertTrue(highlight.waitForExistence(timeout: 10))
        highlight.tap()
        word.press(forDuration: 0.8)
        XCTAssertTrue(unhighlight.waitForExistence(timeout: 10), "a highlighted word can't be unhighlighted")
        XCTAssertFalse(highlight.exists)
        keepPicture("reader-unhighlight-word")

        // One highlighted word among others: the rest is highlighted with it.
        holdSentence()
        XCTAssertTrue(highlight.exists, "a mix of words isn't offered Highlight")
        highlight.tap()
        holdSentence()
        XCTAssertTrue(unhighlight.exists, "a highlighted sentence can't be unhighlighted")
        keepPicture("reader-unhighlight-sentence")

        // Tapping the highlight, not holding it, opens the same menu.
        let note = app.buttons["Add note"].firstMatch, pink = app.buttons["Highlight color: Pink"].firstMatch
        XCTAssertTrue(note.exists && pink.exists)
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12)).tap()
        XCTAssertTrue(unhighlight.waitForNonExistence(timeout: 10))
        word.tap()
        XCTAssertTrue(unhighlight.waitForExistence(timeout: 10), "tapping a highlight opens another menu")
        XCTAssertTrue(note.exists && pink.exists)
        XCTAssertTrue(app.buttons["Comment"].firstMatch.exists)
        keepPicture("reader-highlight-tapped")
        pink.tap()
        word.tap()
        XCTAssertTrue(pink.waitForExistence(timeout: 10))
        XCTAssertTrue(pink.isSelected, "the color wasn't changed")

        // One word out of the middle leaves the words around it, then all of it goes. The
        // selection is let go first: its handles would take a finger near its ends.
        let letGo = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.12))
        letGo.tap()
        XCTAssertTrue(unhighlight.waitForNonExistence(timeout: 10))
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.62, dy: 0.4)).press(forDuration: 0.8)
        XCTAssertTrue(unhighlight.waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["Look Up"].firstMatch.exists, "more than the one word is selected")
        unhighlight.tap()
        keepPicture("reader-unhighlighted-word")
        word.press(forDuration: 0.8)
        XCTAssertTrue(unhighlight.waitForExistence(timeout: 10), "the words around it lost their highlight too")
        letGo.tap()
        XCTAssertTrue(unhighlight.waitForNonExistence(timeout: 10))
        holdSentence()
        XCTAssertTrue(highlight.exists)
        highlight.tap()
        holdSentence()
        unhighlight.tap()
        word.press(forDuration: 0.8)
        XCTAssertTrue(highlight.waitForExistence(timeout: 10), "the highlight is still there")
    }

    /// Make it yours opens by itself for an account that hasn't had it, says why, and closes.
    func testMakeItYoursOpensByItselfAndCloses() {
        open("home", ["-makeItYoursDue"])
        let intro = text("A few quick ways")
        XCTAssertTrue(intro.waitForExistence(timeout: 40))
        XCTAssertTrue(text("What do you like to read?").exists)
        keepPicture("make-it-yours-by-itself")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(intro.waitForNonExistence(timeout: 20), "it didn't close")
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 20))
        // Nothing takes its place, and it doesn't come back.
        XCTAssertFalse(intro.waitForExistence(timeout: 4))
    }

    /// Make it yours: a book found and tapped joins your favorites, beside the ones already there.
    func testPickAFavoriteInMakeItYours() {
        open("home", ["-showcaseSheet", "makeityours", "-makeItYoursStep", "books"])
        XCTAssertTrue(text("Pick your favorite books").waitForExistence(timeout: 40))
        app.buttons["Add a book"].firstMatch.tap()
        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 20))
        let found = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Salt and Starlight")).firstMatch
        XCTAssertTrue(found.waitForExistence(timeout: 20))
        found.tap()
        keepPicture("make-it-yours-find-a-book")
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(search.waitForNonExistence(timeout: 20), "the search stayed open")
        XCTAssertTrue(app.buttons["Remove Salt and Starlight"].firstMatch.waitForExistence(timeout: 20))
        keepPicture("make-it-yours-books")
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
        let add = app.buttons["What did you think?"].firstMatch
        XCTAssertTrue(add.waitForExistence(timeout: 40))
        add.tap()
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "What did you think?")).firstMatch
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
        let vote = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Vote, ")).firstMatch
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

    /// The room's shelf: another board, saved, and still there when settings open again.
    func testDecorateTheClubRoom() {
        open("club", ["-showcaseHome", "clubadmin"])
        let decorate = app.buttons["Decorate the club room"].firstMatch
        reach(decorate)
        decorate.tap()
        let oak = app.buttons["Oak"].firstMatch
        reach(oak)
        oak.tap()
        // Dragged, not swiped: a swipe carries on, and leaves the button under the sheet's title bar,
        // where it still counts as in reach but the bar gets the tap.
        let save = app.buttons["Save room"].firstMatch
        for _ in 0 ..< 4 where !(save.exists && save.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.35)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        save.tap()
        XCTAssertTrue(text("Saved.").waitForExistence(timeout: 20), "the room wasn't saved: button \(save.frame), bar \(app.navigationBars["Club settings"].frame)")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Club settings"].waitForNonExistence(timeout: 20), "club settings stayed open")
        reach(decorate)
        decorate.tap()
        reach(oak)
        XCTAssertTrue(oak.isSelected, "the club room lost its shelf")
    }

    /// Books in common open up on the page itself, and one leads to its own page.
    func testBooksTheClubHasInCommon() {
        open("club")
        let all = app.buttons["All 6"].firstMatch
        reach(all)
        all.tap()
        let book = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "The Tidewater Almanac, read by")).firstMatch
        reach(book)
        book.tap()
        let author = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "Noor Haddad")).firstMatch
        XCTAssertTrue(author.waitForExistence(timeout: 20), "the book didn't open")
    }

    func testShareWhatTheClubIsVotingOn() {
        open("club-vote", ["-showcaseHome", "clubadmin"])
        let share = app.buttons["Share"].firstMatch
        reach(share)
        share.tap()
        XCTAssertTrue(app.navigationBars["Share as picture"].waitForExistence(timeout: 20))
        reach(app.buttons["Share the link"].firstMatch)
    }

    func testOnlyAdminsShareTheVoteToBeginWith() {
        open("club-vote")
        XCTAssertTrue(app.buttons["Cast my vote"].firstMatch.waitForExistence(timeout: 40))
        XCTAssertFalse(app.buttons["Share"].exists)
    }

    /// A link somebody shared from their club's vote: the books are there before you join.
    func testASharedLinkShowsTheBooksBeforeYouJoin() {
        open("join")
        XCTAssertTrue(text("Vote on our next book").waitForExistence(timeout: 40))
        reach(app.buttons["Join and vote"].firstMatch)
        let book = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Salt and Starlight")).firstMatch
        reach(book)
        book.tap()
        XCTAssertTrue(app.navigationBars["Join a club"].waitForNonExistence(timeout: 20), "the book didn't open")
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

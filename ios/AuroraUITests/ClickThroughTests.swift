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

    /// Everything the words could mean is in one list: a series in it opens its page, where the
    /// rest of its books go on the list at once, and a pill enters one kind.
    func testASeriesFromTopResults() {
        // Series and authors come from the catalog from three letters on: the usual "ma" is too short.
        open("search", ["-showcaseSearch", "calder"])
        let series = app.button("Series · Ines Calder")
        reach(series)
        XCTAssertTrue(app.button("Author · ").exists, "Top Results has no author")
        keepPicture("top-results")
        series.tap()
        let rest = app.buttons["Add the other 4 books"].firstMatch
        XCTAssertTrue(rest.waitForExistence(timeout: 20), "the series' page didn't open")
        reach(app.button("The Quiet Meridian"))
        for _ in 0 ..< 4 where !rest.isHittable { app.swipeDown() }
        rest.tap()
        XCTAssertTrue(text("Added 4 books to Want to read").waitForExistence(timeout: 20), "adding the rest says nothing")
        keepPicture("series-added")
        goBack()
        // The pills are one line that scrolls sideways; Authors begins past its edge on a folded Duo.
        let top = app.buttons["Top Results"].firstMatch
        XCTAssertTrue(top.waitForExistence(timeout: 20), "Back from the series didn't go to the search")
        for _ in 0 ..< 4 where !top.isHittable { app.swipeDown() }
        // Past the edge a pill lies under the Duo's side column, where it still counts as hittable: go by its place.
        let authors = app.buttons["Authors"].firstMatch
        let edge = series.frame.maxX
        for _ in 0 ..< 3 where authors.frame.maxX > edge { app.buttons["Series"].firstMatch.swipeLeft() }
        // A tap on a line that is still gliding only stops it.
        for _ in 0 ..< 3 where !authors.isSelected {
            authors.tap()
            _ = authors.wait(for: \.isSelected, toEqual: true, timeout: 3)
        }
        XCTAssertTrue(authors.isSelected, "the Authors pill at \(authors.frame) wasn't picked; the list ends at \(edge)")
        XCTAssertTrue(series.waitForNonExistence(timeout: 20), "the Authors pill still shows a series")
        reach(app.button("Ines Calder"))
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
        // Half way in, nothing is finished and there's nothing to take back.
        XCTAssertFalse(text("Finished. Nice one!").exists, "an ordinary log says the book is finished")
        XCTAssertFalse(text("Undo").exists, "an ordinary log offers an Undo")
        keepPicture("log-pages")
    }

    func testTakeBackABookFinishedByMistake() {
        open("book", Self.slowUndo)
        let log = app.buttons["Log progress"].firstMatch
        reach(log)
        log.tap()
        XCTAssertTrue(app.navigationBars["Log progress"].waitForExistence(timeout: 20))
        let finished = app.buttons["I finished the book"].firstMatch
        reach(finished)
        finished.tap()
        XCTAssertTrue(app.navigationBars["Log progress"].waitForNonExistence(timeout: 20), "the log sheet stayed open")
        XCTAssertTrue(text("Finished. Nice one!").waitForExistence(timeout: 20), "finishing says nothing")
        keepPicture("finish-undo")
        tapUndo()
        // Back where the reader was, and reading it again.
        XCTAssertTrue(app.buttons["Status: Reading"].firstMatch.waitForExistence(timeout: 20), "the book stayed in Read")
        XCTAssertTrue(text("42%").waitForExistence(timeout: 20), "the reader's place didn't come back")
        keepPicture("finish-undone")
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
        XCTAssertTrue(text("so it went back").waitForExistence(timeout: 20), "it went back without a word\(insteadOfADrag)")
        XCTAssertLessThan(pines.frame.minX, salt.frame.minX)
        keepPicture("library-went-back")
        pressToast("so it went back")
        XCTAssertTrue(text("Sorted by title").waitForNonExistence(timeout: 20), "it's still sorted by title")
        // The note's button saves the order and then loads the shelf again: it has to stay there.
        Thread.sleep(forTimeInterval: 3)
        XCTAssertGreaterThan(pines.frame.minX, salt.frame.minX, "it isn't where it was let go")
    }

    /// A stack made by accident can be undone, and a book comes out of a stack by dragging it.
    func testDragABookOutOfAStack() {
        openWithDrags(["-library.arrange", "status.mine.0"])
        let pines = cover("Hollow Pines"), salt = cover("Salt and Starlight")
        drag(pines, onto: salt, across: 0.5)
        XCTAssertTrue(text("Stacked 2 books").waitForExistence(timeout: 20), "no note about the stack\(insteadOfADrag)")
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

    /// For a failed drag's message: held too long on a slow Mac, a book opens its menu and stays put.
    private var insteadOfADrag: String {
        app.button("Recommend to a friend").exists ? ": the hold menu opened instead" : ", and no hold menu is open"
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

    /// + in the Library goes straight to Search, and a change of mind goes back.
    func testCancelingASearchGoesBackToTheLibrary() {
        open("library")
        let add = app.buttons["Add"].firstMatch
        let library = app.buttons["Filter and view"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 40))
        reach(add)
        add.tap()
        let cancel = app.buttons.matching(NSPredicate(format: "label IN[c] {'Cancel', 'Close'}")).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 20), "the search box isn't ready to type in")
        keepPicture("search-from-library")
        cancel.tap()
        XCTAssertTrue(library.waitForExistence(timeout: 20), "canceling the search didn't go back to the Library")

        // Words taken along to Search: the arrow goes back.
        app.buttons["Search your books"].firstMatch.tap()
        let box = app.textFields.firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 20))
        box.typeText("mapmaker")
        let everything = app.button("Search everything for")
        reach(everything)
        everything.tap()
        let back = app.buttons["Back to Library"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 20), "Search has no way back")
        XCTAssertTrue(text("The Mapmaker's Daughter").waitForExistence(timeout: 20))
        keepPicture("search-back-arrow")
        back.tap()
        XCTAssertTrue(everything.waitForExistence(timeout: 20), "the arrow didn't go back to the Library as it was left")
    }

    /// With a shelf of yours open: one of your books and a new one, put on it from there.
    func testAddBooksToTheOpenShelf() {
        open("library")
        let shelf = app.buttons["Shelf"].firstMatch
        reach(shelf)
        shelf.tap()
        let cozy = app.button("Cozy winter")
        XCTAssertTrue(cozy.waitForExistence(timeout: 20))
        cozy.tap()
        let addBooks = app.buttons["Add books"].firstMatch
        reach(addBooks)
        keepPicture("shelf-add-books")
        addBooks.tap()
        let sheet = app.navigationBars["Add to Cozy winter"]
        XCTAssertTrue(sheet.waitForExistence(timeout: 20))
        keepPicture("add-to-shelf")
        let mine = app.buttons["Add Hollow Pines"].firstMatch
        XCTAssertTrue(mine.waitForExistence(timeout: 20))
        // Folded, it's under the keyboard: moving the list puts that away.
        if !mine.isHittable {
            let finger = app.staticTexts["In your library"].firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            finger.press(forDuration: 0.05, thenDragTo: finger.withOffset(CGVector(dx: 0, dy: -120)))
        }
        reach(mine)
        mine.tap()
        XCTAssertTrue(app.buttons["Added. Take Hollow Pines off this shelf"].firstMatch.waitForExistence(timeout: 20))
        let box = app.textFields["Search for books to add to Cozy winter"].firstMatch
        for _ in 0 ..< 4 where !box.isHittable { app.swipeDown() }
        box.tap()
        box.typeText("mapmaker")
        let new = app.buttons["Add The Mapmaker's Daughter"].firstMatch
        reach(new)
        new.tap()
        XCTAssertTrue(text("On Want to read too").waitForExistence(timeout: 20))
        keepPicture("add-to-shelf-added")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: 20), "the sheet stayed open")
        XCTAssertEqual(shelf.value as? String, "Cozy winter, 4 books")
        XCTAssertTrue(app.button("The Mapmaker's Daughter").waitForExistence(timeout: 20), "the new book isn't on the shelf")
        XCTAssertTrue(app.button("Hollow Pines").exists, "the book of yours isn't on the shelf")
        keepPicture("shelf-books-added")
    }

    func testPickAWholeStackAndPutItOnANewShelf() {
        open("library", ["-showcaseSpines"])
        let options = app.buttons["Filter and view"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 40))
        options.tap()
        let select = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Select books")).firstMatch
        reach(select)
        select.tap()
        XCTAssertTrue(app.navigationBars["Select books"].waitForExistence(timeout: 20))
        let stack = app.button("Stack Hyperion Cantos")
        reach(stack)
        stack.tap()
        XCTAssertTrue(app.navigationBars["2 selected"].waitForExistence(timeout: 20), "a tap on the stack didn't pick its books")
        XCTAssertTrue(stack.isSelected)
        keepPicture("select-a-stack")
        app.button("Add to shelf").tap()
        let new = app.button("New shelf")
        XCTAssertTrue(new.waitForExistence(timeout: 20), "there's no way to make a shelf from here")
        new.tap()
        let name = app.textFields.firstMatch
        XCTAssertTrue(name.waitForExistence(timeout: 20))
        name.tap()
        name.typeText("Far future")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(text("Added 2 books to Far future").waitForExistence(timeout: 20), "the picked books didn't go on the new shelf")
    }

    func testMoveSeveralBooksAndUndo() {
        open("library", Self.slowUndo)
        func section(_ name: String, _ count: String) -> XCUIElement {
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND label ENDSWITH %@", name, count)).firstMatch
        }
        XCTAssertTrue(section("Reading now", "2 books").waitForExistence(timeout: 40))
        app.buttons["Filter and view"].firstMatch.tap()
        let select = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Select books")).firstMatch
        reach(select)
        select.tap()
        XCTAssertTrue(app.navigationBars["Select books"].waitForExistence(timeout: 20))
        for title in ["The Lantern Keeper", "The Glass Orchard"] {
            let book = app.button(title)
            reach(book)
            book.tap()
        }
        XCTAssertTrue(app.navigationBars["2 selected"].waitForExistence(timeout: 20))
        app.button("Move to").tap()
        let didnt = app.button("Didn't finish")
        XCTAssertTrue(didnt.waitForExistence(timeout: 20))
        didnt.tap()
        XCTAssertTrue(text("Moved 2 books to Didn't finish").waitForExistence(timeout: 20), "the books weren't moved")
        XCTAssertTrue(section("Reading now", "2 books").waitForNonExistence(timeout: 20), "they still say Reading now")
        keepPicture("select-moved")
        tapUndo()
        XCTAssertTrue(section("Reading now", "2 books").waitForExistence(timeout: 20), "Undo didn't put them back")
    }

    func testSetHowSeveralBooksWereRead() {
        open("library", ["-showcaseSpines"])
        let options = app.buttons["Filter and view"].firstMatch
        XCTAssertTrue(options.waitForExistence(timeout: 40))
        options.tap()
        let select = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Select books")).firstMatch
        reach(select)
        select.tap()
        let stack = app.button("Stack Hyperion Cantos")
        reach(stack)
        stack.tap()
        XCTAssertTrue(app.navigationBars["2 selected"].waitForExistence(timeout: 20))
        app.buttons["More"].firstMatch.tap()
        let format = app.button("Format")
        XCTAssertTrue(format.waitForExistence(timeout: 20), "there's no way to say how they were read")
        keepPicture("select-more")
        format.tap()
        let audiobook = app.button("Audiobook")
        XCTAssertTrue(audiobook.waitForExistence(timeout: 20))
        keepPicture("select-format")
        audiobook.tap()
        XCTAssertTrue(text("Set 2 books to Audiobook").waitForExistence(timeout: 20), "the books weren't set")
    }

    func testLoggingAsksHowItIsReadInsteadOfGuessing() {
        open("log", ["-showcaseHome", "noformat"])
        let paper = app.buttons["Paper"].firstMatch
        XCTAssertTrue(paper.waitForExistence(timeout: 40))
        for format in ["Paper", "Ebook", "Audiobook"] {
            XCTAssertFalse(app.buttons[format].firstMatch.isSelected, "\(format) was picked for the reader")
        }
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(text("Pick Paper, Ebook or Audiobook first.").waitForExistence(timeout: 20), "Save didn't ask")
        keepPicture("log-asks")
        app.buttons["Ebook"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Ebook"].firstMatch.isSelected)
        XCTAssertFalse(text("Pick Paper, Ebook or Audiobook first.").exists, "it still asks after a pick")
    }

    func testAddAMissingBookOfASeries() {
        open("library", ["-showcaseSpines", "-library.arrange", "series.mine.0"])
        let add = app.buttons["Add Endymion"].firstMatch
        reach(add)
        keepPicture("series-add")
        add.tap()
        XCTAssertTrue(text("Added to Want to read").waitForExistence(timeout: 20), "+ Add didn't add the book")
    }

    func testASixthMoodSaysWhyNot() {
        open("book", ["-showcaseSheet", "review"])
        for mood in ["adventurous", "challenging", "dark", "emotional", "funny"] {
            let button = app.buttons[mood].firstMatch
            reach(button)
            button.tap()
        }
        XCTAssertTrue(text("That's 5. Take one off to pick another.").waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["sad"].firstMatch.isEnabled)
        keepPicture("five-moods")
        app.buttons["dark"].firstMatch.tap()
        XCTAssertTrue(app.buttons["sad"].firstMatch.isEnabled, "taking one off didn't make room")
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

    /// A book opened from a series goes over it, and Back goes the way you came. Both ways into a
    /// series from your page: your favorites, and its stack in the bookcase.
    func testOpenABookFromAFavoriteSeries() {
        open("you", ["-showcaseCovers", "-showcaseBooks", "24"])
        openABookOfTheSeries(app.buttons.matching(NSPredicate(format: "label CONTAINS 'Harbor Lights' AND label CONTAINS 'in library'")).firstMatch)
    }

    func testOpenABookFromAStackOnYourPage() {
        open("you", ["-showcaseCovers", "-showcaseBooks", "24", "-showcaseStacks"])
        openABookOfTheSeries(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Stack Harbor Lights'")).firstMatch)
    }

    private func openABookOfTheSeries(_ way: XCUIElement) {
        reach(way)
        way.tap()
        let series = app.navigationBars["Harbor Lights"]
        XCTAssertTrue(series.waitForExistence(timeout: 20), "the series didn't open")
        let book = app.button("Shelf Book 12")
        reach(book)
        book.tap()
        XCTAssertTrue(series.waitForNonExistence(timeout: 20), "the book didn't open over the series")
        XCTAssertTrue(app.buttons["Odile Marchetti"].firstMatch.waitForExistence(timeout: 20), "the book's page isn't on screen")
        keepPicture("series-book")
        goBack()
        XCTAssertTrue(series.waitForExistence(timeout: 20), "Back from the book didn't go to the series")
        goBack()
        XCTAssertTrue(series.waitForNonExistence(timeout: 20), "Back from the series stayed there")
        XCTAssertTrue(way.waitForExistence(timeout: 20), "Back from the series didn't go to your page")
    }

    /// A catalog book opens from an author's page once it has been looked up, then its own links lead on.
    func testGoOnFromABookOpenedOnAnAuthorsPage() {
        open("author")
        let book = app.button("The Quiet Meridian")
        reach(book)
        book.tap()
        let born = text("Born 1971")
        XCTAssertTrue(born.waitForNonExistence(timeout: 20), "the book didn't open")
        let author = app.buttons["Ines Calder"].firstMatch
        reach(author)
        author.tap()
        XCTAssertTrue(born.waitForExistence(timeout: 20), "the author's page didn't open over the book")
        goBack()
        XCTAssertTrue(born.waitForNonExistence(timeout: 20), "Back from the author's page didn't go to the book")
    }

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

    /// Going to the Home Screen and back leaves a folded book as it was: on its page, or on its
    /// cover. iOS lays the app out unfolded and folded again on the way out, which used to close
    /// the page and open the cover.
    func testLeavingTheAppKeepsThePageOrTheCover() {
        // A simulator that was never unfolded doesn't know it's a Duo, and shows no cover.
        open("reader", ["-reader.deviceFolds", "YES"])
        let toPage = app.buttons["Open to your page"].firstMatch, toCover = app.buttons["Close to the cover"].firstMatch
        // "Open to your page" is there as long as the cover is, even while its buttons are faded out.
        // The page's own buttons are found under the cover too, so they can't tell which is showing.
        let window = app.windows.firstMatch
        func at(_ x: Double, _ y: Double) -> XCUICoordinate { window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y)) }
        func openToPage() {
            // With the buttons faded out, the first tap only brings them back.
            for _ in 1 ... 3 where toPage.exists {
                toPage.tap()
                _ = toPage.waitForNonExistence(timeout: 3)
            }
            XCTAssertFalse(toPage.exists, "the book didn't open")
        }
        func leaveAndComeBack() {
            // A swipe up from the bottom edge: the Duo has no Home button, and pressing it does nothing.
            at(0.5, 0.999).press(forDuration: 0.02, thenDragTo: at(0.5, 0.3), withVelocity: .fast, thenHoldForDuration: 0)
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 20) || app.state == .runningBackgroundSuspended, "the app didn't leave")
            Thread.sleep(forTimeInterval: 4)
            app.activate()
            XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
            Thread.sleep(forTimeInterval: 2)
        }

        XCTAssertTrue(toPage.waitForExistence(timeout: 40), "opened folded, the book isn't on its cover")
        openToPage()
        leaveAndComeBack()
        keepPicture("reader-back-on-page")
        XCTAssertFalse(toPage.exists, "the cover came back over the page")

        // The page's controls came with the cover's; a tap brings them if those had faded.
        if !toCover.exists { at(0.4, 0.5).tap() }
        XCTAssertTrue(toCover.waitForExistence(timeout: 10))
        toCover.tap()
        XCTAssertTrue(toPage.waitForExistence(timeout: 10), "the book didn't close")
        leaveAndComeBack()
        keepPicture("reader-back-on-cover")
        XCTAssertTrue(toPage.exists, "the cover was gone")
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

    /// A version too old for the database asks for its update over the whole app, and can be left.
    func testATooOldVersionAsksForItsUpdate() {
        open("home", ["-showcaseUpdate", "needed"])
        let title = text("Time to update Book Worms")
        XCTAssertTrue(title.waitForExistence(timeout: 40))
        // By identifier: Home's own card, under this page, has buttons with the same names.
        XCTAssertTrue(app.buttons["needed-update"].isHittable, app.buttons.allElementsBoundByIndex
            .map { "\($0.identifier) \($0.label) \($0.frame) \($0.isHittable)" }.joined(separator: "; "))
        app.buttons["needed-update-later"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: 20), "it didn't close")
        XCTAssertTrue(app.buttons["Settings"].firstMatch.waitForExistence(timeout: 20))
    }

    /// At New Year Home asks for a goal: closing the card puts it away.
    func testTheGoalCardCloses() {
        open("home", ["-showcaseHome", "newyear"])
        let card = text("Fill your")
        XCTAssertTrue(card.waitForExistence(timeout: 40))
        keepPicture("home-goal-card")
        app.buttons["Hide reading goal card"].firstMatch.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 20), "it didn't close")
    }

    /// Picking a number fills the shelf; setting it saves it and leaves the card up with the spots to fill.
    func testTheGoalCardSetsAGoal() {
        open("home", ["-showcaseHome", "newyear"])
        let set = app.buttons["Set my goal"].firstMatch
        XCTAssertTrue(set.waitForExistence(timeout: 40))
        XCTAssertFalse(app.buttons["Set a goal"].exists, "This week asks for a goal too")
        // The numbers to tap are only built once they're on screen, so go to the button under them first.
        reach(set)
        let pick = app.buttons["12 books, 1 a month"].firstMatch
        reach(pick)
        pick.tap()
        app.buttons["One book more"].firstMatch.tap()
        XCTAssertTrue(app.images["A shelf with 13 books"].waitForExistence(timeout: 20), "the shelf didn't follow the number")
        reach(set)
        set.tap()
        XCTAssertTrue(app.images["A shelf with 13 spots to fill"].waitForExistence(timeout: 20), "the card doesn't show the goal")
        keepPicture("home-goal-set")
        app.buttons["Change"].firstMatch.tap()
        XCTAssertTrue(set.waitForExistence(timeout: 20), "it can't be changed")
    }

    /// A goal in pages goes through the goal editor, and then the card has nothing more to show.
    func testTheGoalCardSetsAGoalInPages() {
        open("home", ["-showcaseHome", "newyear"])
        let other = app.buttons["Pages or hours"].firstMatch
        XCTAssertTrue(other.waitForExistence(timeout: 40))
        reach(other)
        other.tap()
        let save = app.buttons["Save"].firstMatch
        XCTAssertTrue(save.waitForExistence(timeout: 20))
        XCTAssertTrue(text("pages you read").exists, "the editor didn't open on pages")
        keepPicture("home-goal-editor")
        save.tap()
        XCTAssertTrue(save.waitForNonExistence(timeout: 20), "the editor stayed open")
        XCTAssertTrue(app.buttons["Hide reading goal card"].firstMatch.waitForNonExistence(timeout: 20), "the card stayed")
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

    // MARK: Reviews

    /// Writing to a friend: the keyboard takes the place of the tabs in the folded Duo's side column,
    /// and they come back once it's put away.
    func testTheKeyboardTakesTheTabsPlaceInAChat() {
        open("chat-friend")
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "Message")).firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 40), "the chat didn't open")
        let library = app.buttons["tab-Library"].firstMatch
        XCTAssertTrue(library.waitForExistence(timeout: 20), "no tabs beside the chat")
        box.tap()
        let keyboard = app.keyboards.firstMatch
        XCTAssertTrue(keyboard.waitForExistence(timeout: 20), "the keyboard didn't come up")
        // The tabs stay for the slim bar of a hardware keyboard.
        XCTAssertGreaterThan(keyboard.frame.height, 200, "only a hardware keyboard's bar came up")
        XCTAssertTrue(library.waitForNonExistence(timeout: 20), "the tabs are still there under the keyboard")
        box.typeText("Tomorrow?")
        keepPicture("chat-keyboard")
        app.buttons["Send"].firstMatch.tap()
        XCTAssertTrue(text("Tomorrow?").waitForExistence(timeout: 20), "the message didn't go")
        // A tap beside the box puts the keyboard away.
        text("Want to start the next one together?").tap()
        XCTAssertTrue(library.waitForExistence(timeout: 20), "the tabs didn't come back")
        keepPicture("chat-keyboard-away")
        // The same the next time, once something has been typed.
        box.tap()
        XCTAssertTrue(library.waitForNonExistence(timeout: 20), "the tabs stayed the second time, with a keyboard \(keyboard.frame.height) tall")
    }

    /// A chat opens on its newest message, clear of the box, and says whose it is, also once the
    /// keyboard has moved it. iOS 27 takes a bar's title away as a page scrolls down.
    func testAClubsChatNamesTheClubAndOpensIt() {
        open("chat")
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue == %@", "Message")).firstMatch
        XCTAssertTrue(box.waitForExistence(timeout: 40), "the chat didn't open")
        keepPicture("chat-club")
        let name = text("Thursday Night Readers")
        XCTAssertTrue(name.waitForExistence(timeout: 20), "the chat doesn't say whose it is")
        XCTAssertTrue(name.isHittable, "the club's name is out of sight")
        let newest = text("See you all Thursday.")
        XCTAssertTrue(newest.waitForExistence(timeout: 20), "it didn't open on the newest message")
        XCTAssertLessThanOrEqual(newest.frame.maxY, box.frame.minY, "the box covers the newest message")
        box.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 20), "the keyboard didn't come up")
        // The list settles above it.
        Thread.sleep(forTimeInterval: 1)
        keepPicture("chat-club-keyboard")
        XCTAssertTrue(name.exists && name.isHittable, "the club's name went away with the keyboard up")
        XCTAssertLessThanOrEqual(newest.frame.maxY, box.frame.minY, "the box covers the newest message above the keyboard")
        name.tap()
        XCTAssertTrue(clubTab("Shelf").waitForExistence(timeout: 20), "its name didn't open the club")
    }

    /// A reply under a friend's review goes up and shows, and can be taken back.
    func testReplyToAFriendsReviewAndTakeItBack() {
        open("review")
        XCTAssertTrue(text("Right? I burned the rice.").waitForExistence(timeout: 40), "the review's replies didn't open")
        // The reviewer is marked on their own reply.
        XCTAssertTrue(text("Reviewer").exists)
        let box = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", "Reply to Priya")).firstMatch
        reach(box)
        box.tap()
        box.typeText("Reading it again this winter.")
        let send = app.buttons["Reply"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        send.tap()
        let posted = text("Reading it again this winter.")
        reach(posted)
        keepPicture("review-replied")

        // Sam's two replies each have Delete; the newest is the one just written.
        let deletes = app.buttons.matching(NSPredicate(format: "label == 'Delete'"))
        XCTAssertEqual(deletes.count, 2, "your own replies should each offer Delete")
        let last = deletes.element(boundBy: 1)
        reach(last)
        last.tap()
        XCTAssertTrue(text("Delete this reply?").waitForExistence(timeout: 10), "deleting doesn't ask first")
        // The question's own Delete comes after the rows' in the page.
        XCTAssertEqual(deletes.count, 3, "no Delete to confirm with")
        deletes.element(boundBy: 2).tap()
        XCTAssertTrue(posted.waitForNonExistence(timeout: 20), "the reply stayed")
        XCTAssertTrue(text("Standing up is the only way to read that ending.").exists, "the other reply went too")
    }

    // MARK: Shelves

    /// On a friend's shared shelf: a reply goes up under it, a suggestion comes back, and a copy
    /// of the shelf opens as your own.
    func testAnswerAFriendsShelfAndSaveACopy() {
        open("shelf")
        XCTAssertTrue(text("The Tidewater Almanac first, Leo.").waitForExistence(timeout: 40), "the shelf's replies didn't open")
        // The owner is marked on her own reply, and every book says where it stands with you.
        XCTAssertTrue(text("Shelf owner").exists)
        XCTAssertTrue(text("You've read 2 of 5").exists, "it doesn't say how much of the shelf you've read")
        keepPicture("shelf-friend")

        let box = app.descendants(matching: .any).matching(NSPredicate(format: "placeholderValue BEGINSWITH %@", "Reply to Priya")).firstMatch
        reach(box)
        box.tap()
        box.typeText("Starting with the almanac.")
        let send = app.buttons["Reply"].firstMatch
        XCTAssertTrue(send.waitForExistence(timeout: 10))
        send.tap()
        reach(text("Starting with the almanac."))
        keepPicture("shelf-replied")

        // The book Sam suggested still waits for Priya, and can be taken back.
        let takeBack = app.buttons["Take back"].firstMatch
        reach(takeBack)
        takeBack.tap()
        XCTAssertTrue(takeBack.waitForNonExistence(timeout: 20), "the suggestion stayed")

        let save = app.buttons["Save a copy"].firstMatch
        reach(save)
        save.tap()
        // The copy is Sam's own shelf: its Sharing card, and where it came from.
        XCTAssertTrue(text("Who can see it").waitForExistence(timeout: 30), "the copy didn't open")
        XCTAssertTrue(text("Saved from Priya's shelf").exists, "the copy doesn't say whose shelf it was")
        keepPicture("shelf-copy")
    }

    /// On your own shelf: a friend's suggestion goes on, and the shelf is shared once.
    func testAddASuggestionAndShareYourShelf() {
        open("shelf-own")
        XCTAssertTrue(text("Who can see it").waitForExistence(timeout: 40), "your shelf's page didn't open")
        keepPicture("shelf-own")
        let add = app.buttons["Add to shelf"].firstMatch
        reach(add)
        add.tap()
        XCTAssertTrue(add.waitForNonExistence(timeout: 20), "the suggestion stayed")
        XCTAssertTrue(text("Suggested by Ana").waitForExistence(timeout: 20), "the suggested book isn't on the shelf")

        let share = app.buttons["Share with friends"].firstMatch
        reach(share)
        share.tap()
        XCTAssertTrue(text("Share this shelf with friends?").waitForExistence(timeout: 10), "sharing doesn't ask first")
        app.buttons["Share"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Shared with friends"].firstMatch.waitForExistence(timeout: 20), "the shelf doesn't say it's shared")
        keepPicture("shelf-shared")
    }

    /// A book on your shelf is dragged by its handle; a tap on the handle offers the other ways and
    /// takes it off, and Undo puts it back where it stood with its note.
    func testDragABookOnYourShelfAndUndoTakingItOff() {
        open("shelf-own", Self.slowUndo)
        let add = app.buttons["Add to shelf"].firstMatch
        reach(add)
        add.tap()
        XCTAssertTrue(text("Suggested by Ana").waitForExistence(timeout: 20), "the suggested book isn't on the shelf")
        let handle = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Move The Tidewater Almanac")).firstMatch
        reach(handle)
        XCTAssertEqual(handle.value as? String, "Place 3 of 3")
        let stood = handle.frame
        let grip = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.3, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: -110)), withVelocity: .slow, thenHoldForDuration: 0.3)
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value != %@", "Place 3 of 3"), object: handle)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 20), .completed, "dragging didn't move it: the handle was at \(stood) and is at \(handle.frame), on a screen of \(app.frame)")
        let place = handle.value as? String
        keepPicture("shelf-dragged")

        reach(handle)
        handle.tap()
        XCTAssertTrue(app.buttons["Move to the end"].firstMatch.waitForExistence(timeout: 20), "a tap on the handle offers nothing")
        keepPicture("shelf-handle-choices")
        app.buttons["Take off this shelf"].firstMatch.tap()
        XCTAssertTrue(text("is off this shelf").waitForExistence(timeout: 20), "taking it off says nothing")
        XCTAssertTrue(handle.waitForNonExistence(timeout: 20), "the book stayed")
        tapUndo()
        XCTAssertTrue(handle.waitForExistence(timeout: 20), "Undo didn't put it back")
        XCTAssertEqual(handle.value as? String, place, "it came back somewhere else")
        reach(text("All tea and fog. It belongs here."))
        XCTAssertTrue(text("Suggested by Ana").exists, "it came back without Ana's name")
        keepPicture("shelf-put-back")
    }

    // MARK: Trophies and the numbers on a profile

    /// A friend's trophy in Activity opens on their trophies page, with what it took; the others
    /// they have are under it, and each opens its details.
    func testOpenAFriendsTrophyFromActivity() {
        open("friends", ["-showcaseHome", "trophy"])
        let trophy = app.button("earned Night owl")
        reach(trophy)
        trophy.tap()
        let page = app.navigationBars["Leo's trophies"]
        XCTAssertTrue(page.waitForExistence(timeout: 20), "the trophy didn't open their trophies")
        XCTAssertTrue(text("Read between midnight and 4 am").waitForExistence(timeout: 20), "it doesn't say what the trophy took")
        keepPicture("trophies-from-activity")
        let other = app.button("Read and listen")
        reach(other)
        other.tap()
        XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: 20), "another trophy's details didn't open")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(page.waitForExistence(timeout: 20))
        goBack()
        XCTAssertTrue(page.waitForNonExistence(timeout: 20), "Back from the trophies stayed there")
    }

    /// Each number at the top of a profile opens what it counts, and Back comes back to it.
    func testTheNumbersOnAProfileOpenWhatTheyCount() {
        open("friend")
        for (number, title) in [("trophies", "Leo's trophies"), ("reading now", "Reading now")] {
            let link = app.button(number)
            XCTAssertTrue(link.waitForExistence(timeout: 40), "their page has no number for \(number)")
            link.tap()
            let page = app.navigationBars[title]
            XCTAssertTrue(page.waitForExistence(timeout: 20), "\(number) didn't open")
            keepPicture("profile-\(number)")
            goBack()
            XCTAssertTrue(page.waitForNonExistence(timeout: 20), "Back from \(number) stayed there")
        }
        app.button("books read").tap()
        XCTAssertTrue(text("34 books · average 4.0 stars").waitForExistence(timeout: 20), "books read didn't open the books")
    }

    // MARK: Books in numbers

    /// Your books in numbers: all time counts every year, a number opens the books behind it,
    /// and those go in another order when asked.
    func testCountEveryYearAndOpenTheBooksBehindANumber() {
        open("numbers")
        XCTAssertTrue(text("Five stars").waitForExistence(timeout: 40), "your books in numbers didn't open")
        // The newest year to begin with.
        XCTAssertTrue(app.button("Books finished: 27").exists, "the year's books aren't counted")
        keepPicture("numbers")

        app.buttons["All time"].firstMatch.tap()
        let all = app.button("Books finished: 34")
        XCTAssertTrue(all.waitForExistence(timeout: 20), "all time doesn't count every year")
        all.tap()
        XCTAssertTrue(text("34 books · average 4.0 stars").waitForExistence(timeout: 20), "the books behind the number didn't open")
        // Best rated first, and all time says which year each was finished.
        XCTAssertTrue(text("Salt and Starlight").exists)
        XCTAssertTrue(text(", 2026").exists, "all time doesn't say the year a book was finished")
        keepPicture("numbers-books")

        let order = app.button("Order: Highest rated")
        XCTAssertTrue(order.exists, "the books have no order to choose")
        order.tap()
        let byTitle = app.buttons["Title"].firstMatch
        XCTAssertTrue(byTitle.waitForExistence(timeout: 10))
        byTitle.tap()
        XCTAssertTrue(app.button("Order: Title").waitForExistence(timeout: 10), "the order didn't change")

        // Back on the page, a genre's row opens that genre's books.
        goBack()
        let fantasy = app.button("Fantasy")
        reach(fantasy)
        fantasy.tap()
        XCTAssertTrue(text("7 books · average 4.4 stars").waitForExistence(timeout: 20), "the genre's books didn't open")
    }

    // MARK: Clubs

    /// One of a club page's three tabs. Reading can have a count after its name.
    private func clubTab(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", name, "\(name), ")).firstMatch
    }

    private func openShelf() {
        let shelf = clubTab("Shelf")
        XCTAssertTrue(shelf.waitForExistence(timeout: 40), "the club page has no tabs")
        shelf.tap()
    }

    /// Home's card for the book you're reading has the club that is on it: who is where, and when it meets.
    func testOpenTheClubFromTheBookOnHome() {
        open("home")
        let club = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Your club meets ")).firstMatch
        reach(club)
        XCTAssertTrue(club.label.contains("You 42%"), "the line doesn't say where you are: \(club.label)")
        keepPicture("home-book-club")
        club.tap()
        XCTAssertTrue(clubTab("Shelf").waitForExistence(timeout: 20), "the faces didn't open the club")
    }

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
        XCTAssertTrue(vote.label.contains("Your turn"), "the tile doesn't ask for a vote: \(vote.label)")
        vote.tap()
        // Your favorites, tapped in order. Each says the place it would go to.
        let first = app.buttons["Put Ember Season in place 1"].firstMatch
        reach(first)
        first.tap()
        let second = app.buttons["Put Salt and Starlight in place 2"].firstMatch
        reach(second)
        second.tap()
        // Then dragged by its handle over the first one.
        let handle = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Move Salt and Starlight")).firstMatch
        reach(handle)
        XCTAssertEqual(handle.value as? String, "Place 2 of 2")
        let grip = handle.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        grip.press(forDuration: 0.3, thenDragTo: grip.withOffset(CGVector(dx: 0, dy: -110)), withVelocity: .slow, thenHoldForDuration: 0.3)
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "Place 1 of 2"), object: handle)
        XCTAssertEqual(XCTWaiter.wait(for: [moved], timeout: 20), .completed, "dragging didn't move it")
        // The step before shows who suggested what, and the order waits.
        let nominate = app.buttons["Step 1, Nominate"].firstMatch
        reach(nominate)
        nominate.tap()
        XCTAssertTrue(text("These are the 3 books to vote on.").waitForExistence(timeout: 20))
        XCTAssertFalse(app.buttons["Step 3, Winner"].exists, "there's no winner to look at yet")
        app.buttons["Step 2, Vote"].firstMatch.tap()
        // The order isn't lost by leaving before it's sent, and a book can be left out.
        let unsent = text("Not sent yet.")
        XCTAssertTrue(unsent.waitForExistence(timeout: 20), "a new order looks sent")
        reach(app.buttons["Put The Glass Orchard in place 3"].firstMatch)
        keepPicture("vote-unsent")
        goBack()
        XCTAssertTrue(unsent.waitForNonExistence(timeout: 20), "the vote page stayed open")
        reach(vote)
        vote.tap()
        XCTAssertTrue(unsent.waitForExistence(timeout: 20), "the order was lost on leaving")
        let cast = app.buttons["Cast my vote"].firstMatch
        reach(cast)
        cast.tap()
        XCTAssertTrue(text("Your vote is in").waitForExistence(timeout: 20))
        XCTAssertTrue(text("Salt and Starlight is your first pick.").exists)
        keepPicture("vote-in")
        // Changing it opens the ballot again, and it can be left as it was.
        let change = app.buttons["Change my vote"].firstMatch
        reach(change)
        change.tap()
        let keep = app.buttons["Keep my vote as it was"].firstMatch
        reach(keep)
        keep.tap()
        XCTAssertTrue(change.waitForExistence(timeout: 20))
        // The club has your vote, so its page stops asking.
        goBack()
        let voted = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT label CONTAINS %@", "Vote, ", "Your turn")).firstMatch
        XCTAssertTrue(voted.waitForExistence(timeout: 20), "the tile still asks for a vote")
        keepPicture("club-voted")
    }

    func testTakeBackADeclinedClubInvite() {
        open("social", ["-showcaseHome", "invited"] + Self.slowUndo)
        let decline = app.buttons["Decline"].firstMatch
        reach(decline)
        decline.tap()
        XCTAssertTrue(text("The Paper Boats can invite you again in a week").waitForExistence(timeout: 20), "declining says nothing")
        XCTAssertTrue(decline.waitForNonExistence(timeout: 20))
        keepPicture("invite-declined")
        tapUndo()
        XCTAssertTrue(decline.waitForExistence(timeout: 20), "the invite didn't come back")
    }

    func testTakeBackNotNowToAFriendWhoAsked() {
        open("friends", ["-showcaseHome", "lending"] + Self.slowUndo)
        let notNow = app.buttons["Not now: Salt and Starlight"].firstMatch
        reach(notNow)
        notNow.tap()
        XCTAssertTrue(text("They can ask again in two weeks").waitForExistence(timeout: 20), "Not now says nothing")
        XCTAssertTrue(notNow.waitForNonExistence(timeout: 20))
        keepPicture("loan-not-now")
        tapUndo()
        XCTAssertTrue(notNow.waitForExistence(timeout: 20), "the request didn't come back")
    }

    func testTakeBackNotInterested() {
        open("discover", ["-showcaseHome", "suggestions"] + Self.slowUndo)
        let every = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "More options for "))
        XCTAssertTrue(every.firstMatch.waitForExistence(timeout: 40))
        // The rows go sideways, and the first one listed can be off to the right.
        let screen = app.frame
        guard let options = every.allElementsBoundByIndex.first(where: { $0.frame.minX >= 0 && $0.frame.maxX <= screen.width }) else {
            return XCTFail("no suggestion is in view")
        }
        reach(options)
        let book = options.label
        options.tap()
        let never = app.buttons["Not interested"].firstMatch
        XCTAssertTrue(never.waitForExistence(timeout: 20))
        never.tap()
        XCTAssertTrue(text("It won't be suggested again").waitForExistence(timeout: 20), "Not interested says nothing")
        XCTAssertTrue(app.buttons[book].waitForNonExistence(timeout: 20))
        keepPicture("not-interested")
        tapUndo()
        XCTAssertTrue(app.buttons[book].firstMatch.waitForExistence(timeout: 20), "the suggestion didn't come back")
    }

    /// Home's cheers open in Social, which offers the way back.
    func testALinkToAnotherTabHasAWayBack() {
        open("home")
        let cheers = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", " cheered ")).firstMatch
        reach(cheers)
        cheers.tap()
        let back = app.buttons["Back to Home"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 20), "there's no way back to Home")
        keepPicture("back-to-home")
        back.tap()
        XCTAssertTrue(cheers.waitForExistence(timeout: 20))
        XCTAssertTrue(back.waitForNonExistence(timeout: 20))
    }

    func testShowSpoilersAndHideThemAgain() {
        open("discussion")
        let show = app.buttons["Show everything"].firstMatch
        reach(show)
        show.tap()
        let hide = app.buttons["Hide spoilers again"].firstMatch
        XCTAssertTrue(hide.waitForExistence(timeout: 20), "there's no way back from Show everything")
        keepPicture("spoilers-showing")
        hide.tap()
        XCTAssertTrue(show.waitForExistence(timeout: 20))
    }

    func testStartingTheNextClubBookSaysWhichOneEnds() {
        open("club-books", ["-showcaseHome", "clubadmin"])
        let options = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Options for ")).firstMatch
        reach(options)
        options.tap()
        let start = app.buttons["Start reading it now"].firstMatch
        XCTAssertTrue(start.waitForExistence(timeout: 20))
        start.tap()
        let asks = text("The Lantern Keeper moves to the club's finished books")
        XCTAssertTrue(asks.waitForExistence(timeout: 20), "it doesn't ask first")
        keepPicture("club-start-asks")
        let yes = app.buttons["Start A Map of Quiet Rivers"].firstMatch
        reach(yes)
        yes.tap()
        XCTAssertTrue(asks.waitForNonExistence(timeout: 20))
        // Its label goes on to say how many comments are new.
        let discussion = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Discussion for The Lantern Keeper")).firstMatch
        XCTAssertTrue(discussion.waitForExistence(timeout: 20), "the last book isn't finished")
    }

    /// What won waits until an admin starts it, on the Winner step or the club's page.
    func testStartTheVotesWinner() {
        open("club", ["-showcaseHome", "clubadmin,winner"])
        let start = app.buttons["Start Ember Season"].firstMatch
        reach(start)
        XCTAssertTrue(text("Ember Season won the vote").exists)
        start.tap()
        let asks = text("Start Ember Season now?")
        XCTAssertTrue(asks.waitForExistence(timeout: 20), "it doesn't ask first")
        let notYet = app.buttons["Not yet"].firstMatch
        reach(notYet)
        notYet.tap()
        XCTAssertTrue(asks.waitForNonExistence(timeout: 20))

        open("club-vote", ["-showcaseHome", "clubadmin,winner"])
        reach(start)
        XCTAssertTrue(text("You're still reading The Lantern Keeper").exists)
        start.tap()
        XCTAssertTrue(asks.waitForExistence(timeout: 20))
        reach(app.buttons["No date"].firstMatch)
        app.buttons["No date"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Set a day to finish Ember Season by"].firstMatch.waitForExistence(timeout: 20))
        keepPicture("vote-start-asks")
        reach(start)
        start.tap()
        XCTAssertTrue(text("You're all reading Ember Season").waitForExistence(timeout: 20), "it didn't start")
        XCTAssertTrue(text("Started today.").exists)
    }

    /// A book the club read before Book Worms: picked, added, and made the club's favorite.
    func testAddABookTheClubReadBefore() {
        open("club-books", ["-showcaseHome", "clubadmin"])
        let add = app.buttons["Add past books"].firstMatch
        reach(add)
        add.tap()
        let ember = app.buttons["Pick Ember Season"].firstMatch
        reach(ember)
        ember.tap()
        let save = app.buttons["Add 1 book"].firstMatch
        reach(save)
        keepPicture("past-books-picked")
        save.tap()
        XCTAssertTrue(app.navigationBars["Add past books"].waitForNonExistence(timeout: 20), "the book wasn't added")
        let change = app.buttons["Change Ember Season"].firstMatch
        drag(downTo: change)
        change.tap()
        let favorite = app.switches["Club favorite"].firstMatch
        XCTAssertTrue(favorite.waitForExistence(timeout: 20), "the book's details didn't open")
        favorite.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
        XCTAssertEqual(favorite.value as? String, "1", "the switch didn't turn on")
        keepPicture("past-book-details")
        app.buttons["Save"].firstMatch.tap()
        XCTAssertTrue(favorite.waitForNonExistence(timeout: 20), "the favorite wasn't saved")
        let starred = app.buttons.matching(NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", "Ember Season", "Club favorite")).firstMatch
        XCTAssertTrue(starred.waitForExistence(timeout: 20), "the book isn't the favorite")
    }

    /// The room's shelf: another board, saved, and still there when settings open again.
    func testDecorateTheClubRoom() {
        open("club", ["-showcaseHome", "clubadmin"])
        openShelf()
        let decorate = app.buttons["Decorate the club room"].firstMatch
        reach(decorate)
        decorate.tap()
        let oak = app.buttons["Oak"].firstMatch
        reach(oak)
        oak.tap()
        let save = app.buttons["Save room"].firstMatch
        drag(downTo: save)
        save.tap()
        XCTAssertTrue(text("Saved.").waitForExistence(timeout: 20), "the room wasn't saved: button \(save.frame), bar \(app.navigationBars["Club settings"].frame)")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Club settings"].waitForNonExistence(timeout: 20), "club settings stayed open")
        reach(decorate)
        decorate.tap()
        reach(oak)
        XCTAssertTrue(oak.isSelected, "the club room lost its shelf")
    }

    /// The club's color, picked apart from its emblem: saved, and still there when settings open again.
    func testPickAColorForTheClub() {
        open("club", ["-showcaseHome", "clubadmin"])
        openShelf()
        let decorate = app.buttons["Decorate the club room"].firstMatch
        reach(decorate)
        decorate.tap()
        // By its identifier: the emblem further down has a Plum of its own.
        let plum = app.buttons["Club color Plum"].firstMatch
        drag(downTo: plum)
        XCTAssertFalse(plum.isSelected)
        plum.tap()
        XCTAssertTrue(plum.isSelected, "the color wasn't picked")
        keepPicture("club-color")
        let save = app.buttons["Save look"].firstMatch
        drag(downTo: save)
        save.tap()
        XCTAssertTrue(text("It prints in the emblem's ink. Saved.").waitForExistence(timeout: 20), "the look wasn't saved")
        app.buttons["Done"].firstMatch.tap()
        XCTAssertTrue(app.navigationBars["Club settings"].waitForNonExistence(timeout: 20), "club settings stayed open")
        reach(decorate)
        decorate.tap()
        drag(downTo: plum)
        XCTAssertTrue(plum.isSelected, "the club lost its color")
    }

    /// Books in common open up on the page itself, and one leads to its own page.
    func testBooksTheClubHasInCommon() {
        open("club")
        openShelf()
        // The tabs say which one is open, and Reading comes back to the club's book.
        XCTAssertTrue(clubTab("Shelf").isSelected)
        XCTAssertFalse(app.buttons["Log progress"].exists, "two tabs are showing at once")
        keepPicture("club-shelf")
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

    /// Undo stays 30 seconds instead of 7: a slow Mac can need more to get to it.
    private static let slowUndo = ["-undoSeconds", "30"]

    /// The note at the foot is one element for VoiceOver, with Undo at its end.
    private func tapUndo() {
        text("Undo").coordinate(withNormalizedOffset: CGVector(dx: 0.88, dy: 0.5)).tap()
    }

    /// Waits for it, then scrolls until it can be tapped. A fast swipe can carry it past the top of a
    /// folded screen, so once the page knows where it is, it's pulled to the middle instead.
    private func reach(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        _ = element.waitForExistence(timeout: 40)
        for turn in 0 ..< 16 {
            if element.exists, element.isHittable { return }
            if element.exists, !element.frame.isEmpty {
                pull(from: element.frame.midY)
            } else if turn < 8 {
                app.swipeUp()
            } else {
                app.swipeDown()
            }
        }
        let place = element.exists ? "it's at \(element.frame), on a screen of \(app.frame)" : "it isn't on the page"
        XCTAssertTrue(element.exists && element.isHittable, "can't reach \(element): \(place)", file: file, line: line)
    }

    /// Down a sheet's form a step at a time. Dragged, not swiped: a swipe carries on, and leaves the
    /// button under the sheet's title bar, where it still counts as in reach but the bar gets the tap.
    private func drag(downTo element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0 ..< 14 where !(element.exists && element.isHittable) {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.7))
                .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.35)), withVelocity: .slow, thenHoldForDuration: 0.3)
        }
        XCTAssertTrue(element.exists && element.isHittable, "can't reach \(element) further down", file: file, line: line)
    }

    /// Moves the page so that what is at this height comes to the middle, or a good way there.
    private func pull(from y: CGFloat) {
        let screen = app.frame
        guard screen.height > 0 else { return }
        let part = min(max((y - screen.midY) / screen.height, -0.4), 0.4)
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 + part / 2))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 - part / 2))
        start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .default, thenHoldForDuration: 0.1)
    }

    /// Back from a pushed page. A folded iPhone Duo has its back button in the side column, not in a
    /// navigation bar.
    private func goBack() {
        let back = app.buttons.matching(NSPredicate(format: "identifier == 'BackButton' OR label == 'Back'")).firstMatch
        if back.waitForExistence(timeout: 5), back.isHittable {
            back.tap()
        } else {
            let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.002, dy: 0.5))
            edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        }
    }
}

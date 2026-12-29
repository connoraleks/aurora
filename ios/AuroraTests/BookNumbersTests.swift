import XCTest
@testable import Aurora

/// Your books in numbers on iPhone: the app counts nothing, so these check that it reads the
/// website's answer whole. The answers are the website's own for the sample reader
/// (ShowcaseNumbers, written by `npm run numbers`); the counting is tested in
/// src/domain/book-numbers.test.ts.
final class BookNumbersTests: XCTestCase {
    private func answer(_ scope: String) throws -> ReaderNumbers {
        let text = try XCTUnwrap(ShowcaseNumbers.answers[scope], "no sample answer for \(scope)")
        return try JSONDecoder().decode(ReaderNumbers.self, from: Data(text.utf8))
    }

    func testEveryAnswerOfTheWebsiteIsRead() throws {
        XCTAssertEqual(Set(ShowcaseNumbers.answers.keys), ["2026", "2025", "2024", "all"])
        for scope in ShowcaseNumbers.answers.keys {
            let page = try answer(scope)
            XCTAssertEqual(page.numbers.scope.param, scope)
            XCTAssertEqual(page.numbers.years, [2026, 2025, 2024])
            XCTAssertTrue(page.datesShown)
            // Every book a number names is there to draw, in each order.
            XCTAssertEqual(page.numbers.all.ids.count, page.numbers.all.books)
            XCTAssertEqual(Set(page.numbers.all.ids), Set(page.numbers.library.keys))
            XCTAssertEqual(Set(page.orders.title), Set(page.numbers.library.keys))
            XCTAssertEqual(Set(page.orders.finished), Set(page.numbers.library.keys))
            XCTAssertEqual(page.numbers.ratings.bars.count, 10)
            XCTAssertEqual(page.numbers.length.bars.count, 4)
            for book in page.numbers.library.values { XCTAssertNotNil(book.bookId, "\(book.title) has no id to open") }
        }
    }

    func testTheYearAndAllTimeSayTheirOwnCounts() throws {
        let year = try answer(ShowcaseNumbers.year)
        XCTAssertEqual(year.numbers.all.books, 27)
        XCTAssertEqual(year.numbers.scope.label, "2026")
        XCTAssertFalse(year.numbers.scope.isAll)
        XCTAssertEqual(year.numbers.genres.most.first?.label, "Fantasy")
        XCTAssertEqual(year.numbers.ratings.most?.label, "4 stars")
        XCTAssertEqual(year.numbers.decades.oldest?.title, "Frankenstein")
        XCTAssertEqual(year.numbers.authors.fresh?.books, 8)
        XCTAssertEqual(year.teaser?.books, 27)
        XCTAssertEqual(year.teaser?.author?.name, "Mara Ellison")

        let all = try answer("all")
        XCTAssertEqual(all.numbers.all.books, 34)
        XCTAssertEqual(all.numbers.scope.label, "All time")
        XCTAssertTrue(all.numbers.scope.isAll)
        XCTAssertEqual(all.numbers.all.heading, "Books finished, all time")
        // New authors are a year's question.
        XCTAssertNil(all.numbers.authors.fresh)
    }

    func testANumberFindsItsBooks() throws {
        let numbers = try answer("all").numbers
        XCTAssertEqual(numbers.group(.all, "")?.books, 34)
        XCTAssertEqual(numbers.group(.genre, "fantasy")?.books, 7)
        XCTAssertEqual(numbers.group(.genre, "none")?.key, "none")
        XCTAssertEqual(numbers.group(.rating, "10")?.books, 3)
        XCTAssertEqual(numbers.group(.rating, "unrated")?.books, 3)
        XCTAssertEqual(numbers.group(.author, "mara ellison")?.books, 4)
        XCTAssertEqual(numbers.group(.decade, "earlier")?.books, 4)
        XCTAssertEqual(numbers.group(.length, "600-up")?.books, 1)
        XCTAssertEqual(numbers.group(.format, "audiobook")?.books, 5)
        // A book re-filed since the page was opened: nothing fits any more.
        XCTAssertNil(numbers.group(.genre, "westerns"))
        XCTAssertNil(numbers.group(.author, "new"))
    }

    func testBooksFollowTheWebsitesOrders() throws {
        let page = try answer("all")
        let everything = page.numbers.all
        XCTAssertEqual(page.books(of: everything, by: .rating).prefix(2).map(\.title), ["Salt and Starlight", "The Cartographer's Winter"])
        XCTAssertEqual(page.books(of: everything, by: .title).prefix(2).map(\.title), ["Ashfall Road", "Borrowed Weather"])
        XCTAssertEqual(page.books(of: everything, by: .finished).prefix(2).map(\.title), ["Notes from a Borrowed Kitchen", "Hollow Pines"])
        // A smaller group keeps the same order among its own books.
        let fantasy = try XCTUnwrap(page.numbers.group(.genre, "fantasy"))
        let byTitle = page.books(of: fantasy, by: .title).map(\.id)
        XCTAssertEqual(byTitle, page.orders.title.filter { fantasy.ids.contains($0) })
        XCTAssertEqual(page.books(of: fantasy, by: .rating).map(\.id), fantasy.ids)
        XCTAssertEqual(NumbersOrder.allCases.map(\.label), ["Highest rated", "Latest finish", "Title"])
    }

    func testTheShortCardIsReadOnItsOwn() throws {
        let card = try JSONDecoder().decode(NumbersCard.self, from: Data(#"{"teaser":null,"datesShown":false}"#.utf8))
        XCTAssertNil(card.teaser)
        XCTAssertFalse(card.datesShown)
        let full = try XCTUnwrap(ShowcaseNumbers.answers["2025"])
        let short = try JSONDecoder().decode(NumbersCard.self, from: Data(full.utf8))
        XCTAssertEqual(short.teaser?.books, 4)
        XCTAssertNil(short.teaser?.author)
        XCTAssertEqual(short.teaser?.genres.map(\.label), ["Classics", "Fantasy", "Science fiction"])
    }

    func testWordsSayWhoseNumbersTheyAre() {
        let mine = NumbersWords(NumbersRoute())
        XCTAssertTrue(mine.mine)
        XCTAssertEqual(mine.title, "Your books in numbers")
        XCTAssertEqual(mine.readsMost, "You read most")
        let priya = NumbersWords(NumbersRoute(reader: NumbersRoute.Reader(id: UUID(), firstName: "Priya")))
        XCTAssertEqual(priya.title, "Priya's books in numbers")
        XCTAssertEqual(priya.readsMost, "Reads most")
        XCTAssertEqual(NumbersWords(name: "Agnes").title, "Agnes' books in numbers")
        XCTAssertEqual(priya.nothingFinished, "Priya hasn't finished a book here yet.")
        XCTAssertEqual(NumbersWords.average(4), "4.0")
        XCTAssertEqual(NumbersWords.average(4.3), "4.3")
    }

    func testALinkToYourNumbersOpensThePage() {
        XCTAssertEqual(AppNotification.destination(forPath: "/stats/numbers"), .numbers)
        XCTAssertEqual(AppNotification.destination(forPath: "/stats/numbers?scope=all"), .numbers)
        // A friend's opens their profile, which leads to it.
        XCTAssertEqual(AppNotification.destination(forPath: "/people/priya/numbers"), .person("priya"))
    }
}

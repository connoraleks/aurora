import XCTest
@testable import Aurora

private struct Book: BookcaseItem {
    let id = UUID()
    var status = "finished"
    var rating: Int?
    var finishedOn: String?
    var updatedAt = "2026-01-01T00:00:00+00:00"
    var progressPercent: Double = 0
    let bookcaseTitle: String
    var bookcaseAuthors: [String] = []
    var bookcaseCoverURL: URL? { nil }
    let bookcaseBookId = UUID()
    var bookcaseIsComic = false
}

/// Mirrors src/domain/arrangement.test.ts.
final class ArrangementTests: XCTestCase {
    private func shape(_ sections: [Bookcase.Section<Book>]) -> [String] {
        sections.map { "\($0.id): " + $0.entries.map(\.bookcaseTitle).joined(separator: " ") }
    }

    private func tiles(_ items: [Bookcase.SectionItem<Book>]?) -> [String] {
        (items ?? []).map { item in
            switch item {
            case .book(let e): return e.bookcaseTitle
            case .stack(_, let name, let entries): return "[\(name): " + entries.map(\.bookcaseTitle).joined(separator: " ") + "]"
            }
        }
    }

    func testTheSettingRoundTrips() {
        let all = [LibraryArrangement(), LibraryArrangement(by: .series, order: .recent, stackSeries: true),
                   LibraryArrangement(by: .shelves, order: .mine), LibraryArrangement(by: .author, order: .rating, stackSeries: true)]
        for a in all { XCTAssertEqual(LibraryArrangement(rawValue: a.rawValue), a) }
        XCTAssertEqual(LibraryArrangement(by: .series, order: .recent, stackSeries: true).rawValue, "series.recent.1")
        XCTAssertEqual(LibraryArrangement(rawValue: ""), LibraryArrangement())
        XCTAssertEqual(LibraryArrangement(rawValue: "genre.title.1"), LibraryArrangement())
        XCTAssertEqual(LibraryArrangement(rawValue: "author"), LibraryArrangement(by: .author, order: .recent))
    }

    func testOrdersAndOldSorts() {
        XCTAssertTrue(ArrangeBy.year.orders.contains(.mine))
        XCTAssertTrue(ArrangeBy.shelves.orders.contains(.mine))
        XCTAssertFalse(ArrangeBy.author.orders.contains(.mine))
        XCTAssertFalse(ArrangeBy.status.orders.contains(.mine))
        XCTAssertEqual(ArrangeBy.series.orders, [])
        XCTAssertEqual(LibraryArrangement(by: .author, order: .mine).normalized, LibraryArrangement(by: .author, order: .recent))
        XCTAssertEqual(LibraryArrangement(sort: .custom), LibraryArrangement())
        XCTAssertEqual(LibraryArrangement(sort: .finished), LibraryArrangement(by: .year, order: .recent))
        XCTAssertEqual(LibraryArrangement(sort: .title), LibraryArrangement(by: .status, order: .title))
        XCTAssertEqual(LibraryArrangement(sort: .rating), LibraryArrangement(by: .status, order: .rating))
        XCTAssertEqual(LibraryArrangement(sort: .author), LibraryArrangement(by: .author, order: .recent))
        XCTAssertEqual(LibraryArrangement(sort: .series), LibraryArrangement(by: .series, order: .recent))
        XCTAssertEqual(LibraryArrangement(by: .shelves, order: .mine, stackSeries: true).summary, "My shelves · series stacked")

        let defaults = UserDefaults(suiteName: "arrangement-tests")!
        defaults.removePersistentDomain(forName: "arrangement-tests")
        XCTAssertEqual(LibraryArrangement.migrated(from: defaults), LibraryArrangement())
        defaults.set("series", forKey: "library.sort")
        XCTAssertEqual(LibraryArrangement.migrated(from: defaults), LibraryArrangement(by: .series, order: .recent))
        defaults.removePersistentDomain(forName: "arrangement-tests")
    }

    func testArrangedSections() {
        let now = Book(status: "reading", bookcaseTitle: "now")
        let b26 = Book(finishedOn: "2026-03-01", bookcaseTitle: "b26")
        let a26 = Book(finishedOn: "2026-01-01", bookcaseTitle: "a26")
        let z25 = Book(rating: 4, finishedOn: "2025-05-01", bookcaseTitle: "z25")
        let y25 = Book(rating: 9, finishedOn: "2025-02-01", bookcaseTitle: "y25")
        let next = Book(status: "want_to_read", bookcaseTitle: "next")
        let library = [now, b26, a26, z25, y25, next]

        // By year in your own order is the Library's custom order.
        XCTAssertEqual(shape(Bookcase.arrangedSections(library, LibraryArrangement(), libraryOrder: [a26.id: 1, b26.id: 2])),
                       ["reading: now", "finished-2026: a26 b26", "finished-2025: z25 y25", "want_to_read: next"])
        XCTAssertEqual(shape(Bookcase.arrangedSections(library, LibraryArrangement(by: .year, order: .recent)))[1], "finished-2026: b26 a26")
        XCTAssertEqual(shape(Bookcase.arrangedSections(library, LibraryArrangement(by: .year, order: .rating)))[2], "finished-2025: y25 z25")
        // By status keeps Read as one shelf.
        XCTAssertEqual(shape(Bookcase.arrangedSections(library, LibraryArrangement(by: .status, order: .title))),
                       ["reading: now", "finished: a26 b26 y25 z25", "want_to_read: next"])
        XCTAssertEqual(shape(Bookcase.arrangedSections(library, LibraryArrangement(by: .status, order: .recent)))[1], "finished: b26 a26 z25 y25")

        // By your shelves: your order, a book on each of its shelves, then the rest.
        let s1 = UUID(), s2 = UUID(), s3 = UUID()
        let shelves: [(id: UUID, name: String, entryIds: [UUID])] = [
            (id: s1, name: "Cozy", entryIds: [z25.id, now.id, UUID()]),
            (id: s2, name: "Empty", entryIds: []),
            (id: s3, name: "Favorites", entryIds: [y25.id, z25.id]),
        ]
        let mine = Bookcase.arrangedSections(library, LibraryArrangement(by: .shelves, order: .mine), shelves: shelves)
        XCTAssertEqual(shape(mine), ["\(Bookcase.shelfSectionId(s1)): z25 now", "\(Bookcase.shelfSectionId(s3)): y25 z25", "unshelved: b26 a26 next"])
        XCTAssertEqual(mine.map(\.title), ["Cozy", "Favorites", "Not on a shelf"])
        let byTitle = Bookcase.arrangedSections(library, LibraryArrangement(by: .shelves, order: .title), shelves: shelves)
        XCTAssertEqual(byTitle.first?.entries.map(\.bookcaseTitle), ["now", "z25"])
        XCTAssertEqual(Bookcase.arrangedSections(library, LibraryArrangement(by: .shelves, order: .mine)).map(\.title), ["No shelves yet"])
    }

    func testArrangedByAuthor() {
        func by(_ title: String, _ author: String?) -> Book { Book(bookcaseTitle: title, bookcaseAuthors: author.map { [$0] } ?? []) }
        let authors = [by("a1", "Ann Leckie"), by("c1", "Susanna Clarke"), by("l1", "Ursula K. Le Guin"), by("l2", "Ursula K. Le Guin"),
                       by("l3", "ursula k. le guin"), by("a2", "Ann Leckie"), by("anon", nil)]
        let sections = Bookcase.arrangedSections(authors, LibraryArrangement(by: .author, order: .title))
        XCTAssertEqual(sections.map(\.title), ["Ursula K. Le Guin", "Ann Leckie", "One book each"])
        XCTAssertEqual(shape(sections), ["author-ursula-k-le-guin: l1 l2 l3", "author-ann-leckie: a1 a2", "author-single: anon c1"])
        XCTAssertEqual(Bookcase.arrangedSections([by("x", "A"), by("y", "B")], LibraryArrangement(by: .author, order: .recent)).map(\.title), ["Authors"])
    }

    func testStackSeries() {
        func dune(_ n: Int, _ status: String = "finished", _ day: String? = nil) -> Book {
            Book(status: status, finishedOn: day, bookcaseTitle: "D\(n) (Dune, #\(n))")
        }
        func short(_ list: [String]) -> [String] { list.map { $0.replacingOccurrences(of: #" \(Dune, #\d\)"#, with: "", options: .regularExpression) } }

        // A series read over several years: one stack in the year of the latest finish.
        let three = dune(3, "finished", "2026-02-01"), two = dune(2, "finished", "2025-06-01"), one = dune(1, "finished", "2024-09-01")
        let solo = Book(finishedOn: "2026-01-05", bookcaseTitle: "solo")
        let years = Bookcase.arrangedSections([three, solo, two, one], LibraryArrangement(by: .year, order: .recent, stackSeries: true))
        let layout = Bookcase.libraryLayout(years, stackOf: [:], names: [:], stackSeries: true)
        XCTAssertEqual(short(tiles(layout["finished-2026"]?.items)), ["[Dune: D1 D2 D3]", "solo"])
        XCTAssertEqual(layout["finished-2025"]?.elsewhere, [Bookcase.StackElsewhere(ref: .series("dune"), name: "Dune", count: 1, home: "finished-2026")])
        XCTAssertEqual(tiles(layout["finished-2024"]?.items), [])
        // Off unless asked for.
        XCTAssertEqual(short(tiles(Bookcase.libraryLayout(years, stackOf: [:], names: [:])["finished-2026"]?.items)), ["D3", "solo"])

        // Each shelf stacks its own books; never Reading now or a one-series shelf.
        let mixed = [dune(1), dune(2), dune(3, "want_to_read"), dune(4, "want_to_read"), dune(5, "reading"), dune(6, "reading")]
        let status = Bookcase.arrangedSections(mixed, LibraryArrangement(by: .status, order: .title, stackSeries: true))
        let byStatus = Bookcase.libraryLayout(status, stackOf: [:], names: [:], stackSeries: true)
        XCTAssertEqual(short(tiles(byStatus["reading"]?.items)), ["D5", "D6"])
        XCTAssertEqual(short(tiles(byStatus["finished"]?.items)), ["[Dune: D1 D2]"])
        XCTAssertEqual(short(tiles(byStatus["want_to_read"]?.items)), ["[Dune: D3 D4]"])
        XCTAssertEqual(byStatus["want_to_read"]?.elsewhere, [])
        let shelf = Bookcase.libraryLayout([Bookcase.Section(id: "series-dune", title: "Dune", entries: mixed)], stackOf: [:], names: [:], stackSeries: true)
        XCTAssertEqual(shelf["series-dune"]?.items.count, 6)

        // By series with Stack series: one shelf of stacks; a series with one book stays a book.
        let earthsea = Book(status: "want_to_read", bookcaseTitle: "E1 (Earthsea, #1)")
        let series = Bookcase.arrangedSections([two, solo, one, earthsea], LibraryArrangement(by: .series, order: .recent, stackSeries: true))
        XCTAssertEqual(series.map(\.id), [Bookcase.allSeriesId, "standalone"])
        XCTAssertEqual(series.first?.count, "2 series")
        let bySeries = Bookcase.libraryLayout(series, stackOf: [:], names: [:], stackSeries: true)
        XCTAssertEqual(short(tiles(bySeries[Bookcase.allSeriesId]?.items)).sorted(), ["E1 (Earthsea, #1)", "[Dune: D1 D2]"])

        // A stack of your own that is exactly one series gives way; your other stacks stay.
        let d1 = dune(1), d2 = dune(2), d3 = dune(3)
        let x = Book(bookcaseTitle: "x"), y = Book(bookcaseTitle: "y")
        let ownSeries = UUID(), cozy = UUID()
        let read = [Bookcase.Section(id: "finished", title: "Read", entries: [d1, d2, d3, x, y])]
        let taken = Bookcase.libraryLayout(read, stackOf: [d1.id: ownSeries, d2.id: ownSeries, x.id: cozy, y.id: cozy],
                                           names: [ownSeries: "My Dune", cozy: "Cozy"], stackSeries: true)
        XCTAssertEqual(short(tiles(taken["finished"]?.items)), ["[Dune: D1 D2 D3]", "[Cozy: x y]"])
        XCTAssertEqual(taken["finished"]?.items.map(\.id), [Bookcase.StackRef.series("dune").key, cozy.uuidString])
        // A stack of your own that mixes a series with other books is kept.
        let mix = UUID()
        let kept = Bookcase.libraryLayout([Bookcase.Section(id: "finished", title: "Read", entries: [d1, x, d2, d3])],
                                          stackOf: [d1.id: mix, x.id: mix], names: [mix: "Mixed"], stackSeries: true)
        XCTAssertEqual(short(tiles(kept["finished"]?.items)), ["[Mixed: D1 x]", "[Dune: D2 D3]"])
    }
}

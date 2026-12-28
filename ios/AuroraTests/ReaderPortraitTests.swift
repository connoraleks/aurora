import XCTest
@testable import Aurora

/// Mirrors src/domain/reader-portrait.test.ts: the same numbers in, the same words out.
final class ReaderPortraitTests: XCTestCase {
    /// What reader_portrait() sends for a well-read night owl.
    private static let raw = #"""
    {"books":133,
     "genres":[{"slug":"fantasy","books":48},{"slug":"mystery","books":21},{"slug":"romance","books":12}],
     "genre_books":120,
     "formats":{"physical":71,"ebook":19,"audiobook":39},
     "length":{"median_pages":352,"books":118},
     "series":{"started":14,"continued":9,"completed":4,"books":61},
     "pace":{"median_days":9,"dated_books":80,"last_year":27},
     "hours":{"morning":12,"afternoon":20,"evening":60,"night":140,"days":190,"weekend_days":70},
     "dates_hidden":false}
    """#

    private func decode(_ json: String) throws -> ReaderPortrait? {
        try JSONDecoder().decode(ReaderPortrait?.self, from: Data(json.utf8))
    }

    private func portrait(_ change: (inout ReaderPortrait) -> Void = { _ in }) -> ReaderPortrait {
        var p = try! decode(Self.raw)!
        change(&p)
        return p
    }

    private func fact(_ p: ReaderPortrait, _ key: ReaderPortrait.FactKey) -> String? {
        p.facts.first { $0.key == key }?.value
    }

    private func hours(_ morning: Int, _ afternoon: Int, _ evening: Int, _ night: Int, _ days: Int, _ weekendDays: Int) -> ReaderPortrait.Hours {
        .init(morning: morning, afternoon: afternoon, evening: evening, night: night, days: days, weekendDays: weekendDays)
    }

    func testReadsWhatTheDatabaseSendsAndNothingFromJunk() throws {
        let p = portrait()
        XCTAssertEqual(p.books, 133)
        XCTAssertEqual(p.genres.map(\.slug), ["fantasy", "mystery", "romance"])
        XCTAssertEqual(p.length, .init(medianPages: 352, books: 118))
        XCTAssertEqual(p.pace, .init(medianDays: 9, datedBooks: 80, lastYear: 27))
        XCTAssertEqual(p.hours?.night, 140)
        XCTAssertNil(try decode("null"))
        let odd = try decode(#"{"books":"many","genres":[{"slug":"knitting","books":4},{"slug":"poetry","books":-1},7],"formats":null,"pace":null,"hours":null}"#)!
        XCTAssertEqual(odd.books, 0)
        XCTAssertTrue(odd.genres.isEmpty)
        XCTAssertEqual(odd.formats, [.physical: 0, .ebook: 0, .audiobook: 0])
        XCTAssertNil(odd.length)
        XCTAssertNil(odd.pace)
        XCTAssertNil(odd.hours)
        XCTAssertFalse(odd.datesHidden)
    }

    func testNeedsThreeFinishedBooks() {
        XCTAssertEqual(ReaderPortrait.minBooks, 3)
        XCTAssertFalse(portrait { $0.books = 2 }.isReady)
        XCTAssertTrue(portrait { $0.books = 3 }.isReady)
    }

    func testWritesTheWholeCardForAWellReadNightOwl() {
        let p = portrait()
        XCTAssertEqual(p.headline, "Night-owl fantasy reader")
        XCTAssertEqual(p.facts.map(\.label), ["Top genres", "Format", "When", "Pace", "Length", "Series"])
        XCTAssertEqual(p.facts.map(\.value), [
            "Fantasy, Mystery, Romance",
            "Paper 55% · Audiobook 30% · Ebook 14%",
            "Mostly late at night",
            "About 9 days a book · 27 books in the last year",
            "Around 350 pages a book",
            "Series finisher: 4 read start to finish",
        ])
    }

    func testSetsAFewNumbersBigAndLeavesTheLinesWhatTheyDontSay() {
        XCTAssertEqual(portrait().numbers, [
            BigNumber(value: 27, label: "in the last year"), BigNumber(value: 350, label: "pages a book"),
            BigNumber(value: 9, label: "days a book"), BigNumber(value: 4, label: "series finished"),
        ])
        XCTAssertEqual(portrait().lines.map(\.key), [.genres, .when])
        let quiet = portrait {
            $0.length = .init(medianPages: 352, books: 2)
            $0.pace = .init(medianDays: 1, datedBooks: 3, lastYear: 0)
            $0.series = .init(started: 4, continued: 3, completed: 0, books: 9)
        }
        XCTAssertEqual(quiet.numbers, [BigNumber(value: 1, label: "day a book")])
        XCTAssertTrue(quiet.lines.map(\.key).contains(.series))
        XCTAssertEqual(portrait { $0.length = nil; $0.pace = nil; $0.series = .init() }.numbers, [])
    }

    func testNamesAGenreOnlyWhenTheReaderLeansToIt() {
        XCTAssertEqual(portrait().leadingGenre, "fantasy")
        // One book of a kind isn't a lean, and neither is under three in ten.
        XCTAssertNil(portrait { $0.genres = [.init(slug: "poetry", books: 1)]; $0.genreBooks = 1 }.leadingGenre)
        XCTAssertNil(portrait { $0.genres = [.init(slug: "poetry", books: 5)]; $0.genreBooks = 20 }.leadingGenre)
        XCTAssertEqual(portrait { $0.genres = [.init(slug: "poetry", books: 6)]; $0.genreBooks = 20 }.leadingGenre, "poetry")
        XCTAssertEqual(portrait { $0.genres = []; $0.genreBooks = 0 }.headline, "Night-owl reader")
        XCTAssertEqual(portrait { $0.hours = nil }.headline, "Fantasy reader")
        XCTAssertEqual(portrait { $0.hours = nil; $0.genres = []; $0.genreBooks = 0 }.headline, "Wide-ranging reader")
        XCTAssertEqual(portrait {
            $0.genres = [.init(slug: "science-fiction", books: 9)]
            $0.genreBooks = 10
            $0.hours = self.hours(9, 0, 0, 0, 9, 1)
        }.headline, "Early-bird science fiction reader")
    }

    func testSaysWhenTheyReadOnlyWithEnoughDaysBehindIt() {
        XCTAssertNil(portrait { $0.hours = self.hours(1, 1, 1, 1, 4, 0) }.leadingDayPart)
        XCTAssertNil(portrait { $0.hours = self.hours(2, 2, 2, 2, 8, 0) }.leadingDayPart)
        XCTAssertEqual(portrait { $0.hours = self.hours(0, 1, 4, 0, 5, 0) }.leadingDayPart, .evening)
        XCTAssertEqual(fact(portrait { $0.hours = self.hours(2, 2, 2, 2, 8, 0) }, .when), "At all hours")
        XCTAssertEqual(fact(portrait { $0.hours = self.hours(2, 2, 2, 2, 8, 4) }, .when), "Weekends most of all")
        XCTAssertEqual(fact(portrait { $0.hours = self.hours(0, 9, 1, 0, 10, 5) }, .when), "Mostly in the afternoon, weekends most of all")
        XCTAssertEqual(fact(portrait { $0.hours = self.hours(8, 0, 0, 0, 8, 1) }, .when), "Mostly in the morning")
        XCTAssertNil(fact(portrait { $0.hours = self.hours(1, 0, 1, 0, 2, 2) }, .when))
        XCTAssertNil(fact(portrait { $0.hours = nil }, .when))
    }

    func testShowsHowTheyReadAsWholePercentsRoundedDownBiggestFirst() {
        XCTAssertEqual(portrait().formatShares.map(\.label), ["Paper", "Audiobook", "Ebook"])
        XCTAssertEqual(portrait().formatShares.map(\.percent), [55, 30, 14])
        XCTAssertEqual(fact(portrait { $0.formats = [.physical: 0, .ebook: 0, .audiobook: 7] }, .formats), "Audiobook 100%")
        XCTAssertTrue(portrait { $0.formats = [.physical: 1, .ebook: 1, .audiobook: 0] }.formatShares.isEmpty)
    }

    func testCountsWhatWasFollowedWithTheAudiobookAsAudiobook() throws {
        // Three ebooks, one of them read with the audiobook all the way through, one for half of it.
        let p = try decode(#"{"books":3,"formats":{"physical":0,"ebook":3,"audiobook":0},"format_parts":{"physical":0,"ebook":1500,"audiobook":1500}}"#)!
        XCTAssertEqual(p.formatShares.map(\.label), ["Ebook", "Audiobook"])
        XCTAssertEqual(p.formatShares.map(\.percent), [50, 50])
        // Still three whole books' worth before it says anything.
        XCTAssertTrue(portrait { $0.formatParts = [.physical: 0, .ebook: 1500, .audiobook: 1499] }.formatShares.isEmpty)
        XCTAssertNil(portrait().formatParts)
    }

    func testDescribesPaceLengthAndSeriesFromWhatsKnown() {
        XCTAssertEqual(fact(portrait { $0.pace = .init(medianDays: 1, datedBooks: 5, lastYear: 1) }, .pace), "A book in a day · 1 book in the last year")
        XCTAssertNil(fact(portrait { $0.pace = .init(medianDays: 12, datedBooks: 2, lastYear: 0) }, .pace))
        XCTAssertEqual(fact(portrait { $0.pace = .init(medianDays: nil, datedBooks: 0, lastYear: 1204) }, .pace), "1,204 books in the last year")
        XCTAssertNil(fact(portrait { $0.pace = nil }, .pace))

        XCTAssertEqual(fact(portrait { $0.length = .init(medianPages: 184, books: 9) }, .length), "Quick reads, around 180 pages")
        XCTAssertEqual(fact(portrait { $0.length = .init(medianPages: 612, books: 9) }, .length), "Long reads, around 610 pages")
        XCTAssertNil(fact(portrait { $0.length = .init(medianPages: 300, books: 2) }, .length))
        XCTAssertNil(fact(portrait { $0.length = nil }, .length))

        XCTAssertEqual(fact(portrait { $0.series = .init(started: 5, continued: 3, completed: 0, books: 12) }, .series), "Sticks with a series: past book one in 3 of 5")
        XCTAssertEqual(fact(portrait { $0.series = .init(started: 6, continued: 1, completed: 0, books: 7) }, .series), "Series sampler: 6 started")
        XCTAssertEqual(fact(portrait { $0.books = 40; $0.series = .init(started: 1, continued: 0, completed: 0, books: 1) }, .series), "Mostly standalones")
        XCTAssertNil(fact(portrait { $0.books = 4; $0.series = .init() }, .series))
    }

    func testTheHarnessPortraitReadsLikeTheFixture() {
        XCTAssertEqual(LayoutHarness.portrait, portrait())
    }
}

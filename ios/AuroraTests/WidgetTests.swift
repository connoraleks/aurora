import UIKit
import XCTest
@testable import Aurora

final class WidgetStreakTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }()

    private func date(_ day: String, hour: Int = 12) -> Date {
        let start = WidgetSnapshot.Streak.dayFormatter.date(from: day)!
        return calendar.date(byAdding: .hour, value: hour, to: start)!
    }

    func testSameDayKeepsTheStreak() {
        let streak = WidgetSnapshot.Streak(current: 5, atRisk: true, day: "2026-12-09")
        XCTAssertTrue(streak.value(on: date("2026-12-09"), calendar: calendar) == (5, true))
    }

    func testReadTodaySurvivesIntoTomorrowAtRisk() {
        let streak = WidgetSnapshot.Streak(current: 5, atRisk: false, day: "2026-12-09")
        XCTAssertTrue(streak.value(on: date("2026-12-10", hour: 0), calendar: calendar) == (5, true))
    }

    func testUnreadDayBreaksAtMidnight() {
        let streak = WidgetSnapshot.Streak(current: 5, atRisk: true, day: "2026-12-09")
        XCTAssertTrue(streak.value(on: date("2026-12-10", hour: 0), calendar: calendar) == (0, false))
    }

    func testTwoDaysLaterIsBroken() {
        let streak = WidgetSnapshot.Streak(current: 5, atRisk: false, day: "2026-12-09")
        XCTAssertTrue(streak.value(on: date("2026-12-11"), calendar: calendar) == (0, false))
    }
}

final class WidgetSnapshotTests: XCTestCase {
    private func book(_ title: String) -> WidgetSnapshot.Book {
        .init(id: UUID(), bookId: UUID(), title: title, authors: [], percent: 10, remaining: nil, finishText: nil, coverFile: nil)
    }

    func testPicksTheChosenBookElseTheCurrentOne() {
        let first = book("First")
        let second = book("Second")
        let snapshot = WidgetSnapshot(reading: [first, second], goal: nil, streak: nil, updatedAt: Date())
        XCTAssertEqual(snapshot.book(id: nil), first)
        XCTAssertEqual(snapshot.book(id: second.id), second)
        // A book that's no longer being read falls back to the current one.
        XCTAssertEqual(snapshot.book(id: UUID()), first)
    }
}

/// The Book and stats widget's "this week" numbers.
final class WidgetWeekTests: XCTestCase {
    private let calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }()

    private func date(_ day: String) -> Date {
        calendar.date(byAdding: .hour, value: 12, to: WidgetSnapshot.Streak.dayFormatter.date(from: day)!)!
    }

    /// Seven days ending Thursday 2026-12-10: 5 pages a day, plus listening on the Sunday.
    private func snapshot() -> WidgetSnapshot {
        var s = WidgetSnapshot(reading: [], goal: nil, streak: .init(current: 7, atRisk: false, day: "2026-12-10"), updatedAt: .distantPast)
        s.days = (4 ... 10).map { .init(date: String(format: "2026-12-%02d", $0), pages: 5, seconds: $0 == 6 ? 1800 : 0, percent: 0) }
        return s
    }

    func testWeekCountsFromMonday() {
        let week = snapshot().week(on: date("2026-12-10"), calendar: calendar)
        XCTAssertEqual(week?.days.map(\.date).first, "2026-12-04")
        XCTAssertEqual(week?.days.count, 7)
        // Monday the 7th to Thursday the 10th: four days, and Sunday's listening is last week's.
        XCTAssertEqual(week?.pages, 20)
        XCTAssertEqual(week?.seconds, 0)
        XCTAssertEqual(week?.activeDays, 4)
        XCTAssertEqual(week?.summary, "20 pages")
    }

    func testDaysTheSnapshotHasNotSeenAreEmpty() {
        // Two days on with the app not opened: the bars slide along and the new days are empty.
        let week = snapshot().week(on: date("2026-12-12"), calendar: calendar)
        XCTAssertEqual(week?.days.map(\.pages), [5, 5, 5, 5, 5, 0, 0])
        XCTAssertEqual(week?.pages, 20)
    }

    func testANewWeekStartsFromZero() {
        let week = snapshot().week(on: date("2026-12-14"), calendar: calendar) // the next Monday
        XCTAssertEqual(week?.pages, 0)
        XCTAssertEqual(week?.activeDays, 0)
        XCTAssertEqual(week?.summary, "Nothing logged yet")
        XCTAssertEqual(week?.days.map(\.pages), [5, 5, 5, 0, 0, 0, 0])
    }

    func testSundayStillBelongsToTheWeekThatStartedOnMonday() {
        var s = snapshot()
        s.days = (7 ... 13).map { .init(date: String(format: "2026-12-%02d", $0), pages: 10, seconds: 0, percent: 0) }
        XCTAssertEqual(s.week(on: date("2026-12-13"), calendar: calendar)?.pages, 70)
    }

    func testAFixedDayIsNotBlankAndAddsNoReading() throws {
        var s = snapshot()
        s.days?[4] = .init(date: "2026-12-08", pages: 0, seconds: 0, percent: 0, fixed: true)
        s.days?[5] = .init(date: "2026-12-09", pages: 0, seconds: 0, percent: 0)
        let saved = try WidgetStore.decoder.decode(WidgetSnapshot.self, from: WidgetStore.encoder.encode(s))
        let week = try XCTUnwrap(saved.week(on: date("2026-12-10"), calendar: calendar))
        XCTAssertEqual(week.days.map(\.keepsStreak), [true, true, true, true, true, false, true])
        XCTAssertEqual(week.pages, 10)
        XCTAssertEqual(week.activeDays, 2, "a fixed day isn't a reading day")
        XCTAssertEqual(week.spoken, "Read 5 of the last 7 days, and 1 more marked as read")
    }

    func testTheWidgetsAreToldWhichDaysWereFixed() throws {
        let json = """
        {"timeZone":"UTC","today":"2026-12-27","streaks":{"current":3,"longest":9,"atRisk":false},
         "thisWeek":{"pages":40,"seconds":0,"activeDays":2},
         "lastSevenDays":[{"date":"2026-12-24","pages":20,"seconds":0,"percent":5},{"date":"2026-12-25","pages":0,"seconds":0,"percent":0},
                          {"date":"2026-12-26","pages":0,"seconds":0,"percent":0},{"date":"2026-12-27","pages":20,"seconds":0,"percent":5}],
         "year":{"year":2026,"pages":40,"seconds":0,"activeDays":2,"booksFinished":0,"finishedPages":0,
                 "finishedSeconds":0,"finishedByMonth":[0,0,0,0,0,0,0,0,0,0,0,0],"didNotFinish":0},
         "heatmap":[],"allTime":{"pages":40,"seconds":0,"activeDays":2,"booksFinished":0},
         "hasActivity":true,"goal":null,"estimates":{},
         "streakFix":{"days":[{"date":"2026-12-24","state":"read"},{"date":"2026-12-25","state":"fixed"},{"date":"2026-12-26","state":"missed"}],"left":3}}
        """
        let stats = try JSONDecoder().decode(ReadingStats.self, from: Data(json.utf8))
        XCTAssertEqual(WidgetSync.days(of: stats).map(\.keepsStreak), [true, true, false, true])
        XCTAssertEqual(WidgetSync.days(of: stats).map(\.isActive), [true, false, false, true])
    }

    func testOlderSnapshotsHaveNoWeek() {
        var s = snapshot()
        s.days = nil
        XCTAssertNil(s.week(on: date("2026-12-10"), calendar: calendar))
    }

    func testHeadlinePrefersPagesThenListeningThenDays() {
        func week(pages: Int, seconds: Int, days: Int) -> WidgetSnapshot.Week { .init(days: [], pages: pages, seconds: seconds, activeDays: days) }
        XCTAssertTrue(week(pages: 84, seconds: 7800, days: 4).headline == ("84", "pages"))
        XCTAssertTrue(week(pages: 1, seconds: 0, days: 1).headline == ("1", "page"))
        XCTAssertTrue(week(pages: 0, seconds: 7800, days: 2).headline == ("2h 10m", "listened"))
        XCTAssertTrue(week(pages: 0, seconds: 0, days: 3).headline == ("3", "days"))
        XCTAssertEqual(week(pages: 84, seconds: 7800, days: 4).summary, "84 pages · 2h 10m listened")
        XCTAssertEqual(week(pages: 0, seconds: 0, days: 3).summary, "3 days read")
    }

    func testAWidgetLogCountsTowardTheWeekAndUndoTakesItBack() {
        let today = WidgetSnapshot.Streak.dayFormatter.string(from: Date())
        let book = WidgetSnapshot.Book(id: UUID(), bookId: UUID(), title: "Book", authors: [], percent: 50, remaining: nil, finishText: nil,
                                       coverFile: nil, format: "physical", totalPages: 300)
        var s = WidgetSnapshot(reading: [book], goal: nil, streak: .init(current: 3, atRisk: true, day: today, longest: 3), updatedAt: .distantPast)
        s.days = [.init(date: today, pages: 4, seconds: 0, percent: 0)]
        let before = s.days
        let log = WidgetActions.apply(step: .init(kind: .pages, amount: 10), to: book.id, in: &s)
        XCTAssertEqual(s.days?.last?.pages, 14)
        XCTAssertEqual(s.week(on: Date())?.days.last?.pages, 14)
        XCTAssertEqual(s.streak?.longest, 4, "a streak that passes the longest carries it along")
        XCTAssertNotNil(WidgetActions.undo(log!.id, in: &s))
        XCTAssertEqual(s.days, before)
        XCTAssertEqual(s.streak?.longest, 3)
    }

    func testReadsSnapshotsFromOlderBuilds() throws {
        let json = #"{"reading":[],"updatedAt":"2026-12-10T10:00:00Z","streak":{"current":2,"atRisk":false,"day":"2026-12-10"}}"#
        let s = try WidgetStore.decoder.decode(WidgetSnapshot.self, from: Data(json.utf8))
        XCTAssertNil(s.days)
        XCTAssertNil(s.streak?.longest)
        XCTAssertEqual(s.streak?.current, 2)
    }
}

/// The Year bookshelf's spine lettering.
final class WidgetSpineTests: XCTestCase {
    func testSpineTitleDropsSubtitlesAndSeriesNotes() {
        XCTAssertEqual(WidgetSnapshot.spineTitle("Mistborn: The Final Empire"), "Mistborn")
        XCTAssertEqual(WidgetSnapshot.spineTitle("Dungeon Crawler Carl (Dungeon Crawler Carl, #1)"), "Dungeon Crawler Carl")
        XCTAssertEqual(WidgetSnapshot.spineTitle("Normal People - A Novel"), "Normal People")
        XCTAssertEqual(WidgetSnapshot.Spine(title: "  Piranesi ", tint: nil).spineTitle, "Piranesi")
    }

    func testSpineTitleKeepsHyphensAndTitlesThatAreAllSubtitle() {
        XCTAssertEqual(WidgetSnapshot.spineTitle("Catch-22"), "Catch-22")
        XCTAssertEqual(WidgetSnapshot.spineTitle(": A Memoir"), ": A Memoir")
    }

    func testTwoLinesBreakWhereTheLinesComeOutMostEven() {
        XCTAssertEqual(WidgetSnapshot.twoLines("Butcher's Masquerade"), "Butcher's\nMasquerade")
        XCTAssertEqual(WidgetSnapshot.twoLines("The Butcher's Masquerade"), "The Butcher's\nMasquerade")
        XCTAssertEqual(WidgetSnapshot.twoLines("Tress of the Emerald Sea"), "Tress of the\nEmerald Sea")
        XCTAssertNil(WidgetSnapshot.twoLines("Piranesi"))
    }

    func testShorterFormsEndOnAWholeWordAndPossessivesComeLast() {
        XCTAssertEqual(WidgetSnapshot.spineTitles("Tress of the Emerald Sea"), ["Tress of the Emerald Sea", "Tress of the Emerald", "Tress"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("The Way of Kings"), ["The Way of Kings", "Way of Kings", "The Way"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("The Dungeon Anarchist's Cookbook"),
                       ["The Dungeon Anarchist's Cookbook", "Dungeon Anarchist's Cookbook", "The Dungeon", "The Dungeon Anarchist's"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("Carl's Doomsday Scenario"), ["Carl's Doomsday Scenario", "Carl's Doomsday", "Carl's"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("The Handmaid’s Tale"), ["The Handmaid’s Tale", "Handmaid’s Tale", "The Handmaid’s"])
        // Every word that names the book comes before a cut one.
        XCTAssertEqual(WidgetSnapshot.spineTitles("The Butcher's Masquerade"), ["The Butcher's Masquerade", "Butcher's Masquerade", "The Butcher's"])
        // A two-word title keeps its "The": "Martian" alone isn't the book's name.
        XCTAssertEqual(WidgetSnapshot.spineTitles("The Martian"), ["The Martian"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("Dungeon Crawler Carl"), ["Dungeon Crawler Carl", "Dungeon Crawler", "Dungeon"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("Mistborn: The Final Empire"), ["Mistborn"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("Eleanor, Park and Me"), ["Eleanor, Park and Me", "Eleanor, Park", "Eleanor"])
    }
}

/// The Year bookshelf's spines: the Library's rules on a small shelf.
final class WidgetSpinesTests: XCTestCase {
    /// A plain stand-in for measuring: every letter half as wide as it is tall.
    private let half: (String, Double) -> Double = { Double($0.count) * $1 * 0.5 }

    func testThicknessFollowsTheLibrary() {
        XCTAssertEqual(WidgetSpines.thickness(pages: nil), Spines.width(pages: 320) * 108, accuracy: 0.001)
        XCTAssertEqual(WidgetSpines.thickness(pages: 1184), 0.36 * 108, accuracy: 0.001)
        XCTAssertGreaterThan(WidgetSpines.thickness(pages: 600), WidgetSpines.thickness(pages: 400))
    }

    func testColorsAreTheLibrarysThenTheCoversThenACloth() {
        let known = Spines.Palette(base: "#0b0b0e", accent: "#951f31", ink: "#f4ebdd")
        XCTAssertEqual(WidgetSpines.palette(known, tint: "#1E6B52", title: "Dune"), known)
        let toned = WidgetSpines.palette(nil, tint: "#1E6B52", title: "Dune")
        XCTAssertEqual(toned.base, SpineColour.shelf(SpineColour.RGB(hex: "#1E6B52")!).hex)
        XCTAssertNotNil(Spines.checked(toned))
        XCTAssertEqual(WidgetSpines.palette(nil, tint: nil, title: "Dune"), Spines.fallback(title: "Dune"))
        XCTAssertEqual(WidgetSpines.palette(.init(base: "red", accent: "", ink: ""), tint: nil, title: "Dune"), Spines.fallback(title: "Dune"))
    }

    func testTitlesShrinkThenBreakThenLoseWords() {
        func fit(_ title: String, _ width: Double, _ room: Double) -> WidgetSpines.Lettering {
            WidgetSpines.lettering(title: title, width: width, room: room, style: .plain, measure: half)
        }
        XCTAssertEqual(fit("Dune", 12, 80).lines, ["Dune"])
        XCTAssertEqual(fit("The Butcher’s Masquerade", 11, 70).lines, ["The Butcher's Masquerade"])
        XCTAssertEqual(fit("The Butcher’s Masquerade", 11, 58).lines, ["Butcher's Masquerade"])
        XCTAssertEqual(fit("The Butcher’s Masquerade", 15.5, 45).lines, ["The Butcher's", "Masquerade"])
        // A touch smaller than usual, on one line or two, before any word goes.
        XCTAssertEqual(fit("To Kill a Mockingbird", 11, 52), .init(lines: ["To Kill a Mockingbird"], size: WidgetSpines.tightest))
        XCTAssertEqual(fit("Tress of the Emerald Sea", 11, 55).lines, ["Tress of the", "Emerald Sea"])
        XCTAssertEqual(fit("Tress of the Emerald Sea", 10, 55).lines, ["Tress of the Emerald"])
        // Three lines on a thick spine keep a title that two would cut to "The Dungeon".
        XCTAssertEqual(fit("The Dungeon Anarchist’s Cookbook", 19.5, 45).lines, ["The Dungeon", "Anarchist's", "Cookbook"])
        // Two lines keep "The" and set it bigger, but "The" never stands alone.
        XCTAssertEqual(fit("The Three-Body Problem", 14, 58).lines, ["The Three-Body", "Problem"])
        XCTAssertEqual(fit("The Gunslinger", 14, 36).lines, ["The Gunslinger"])
        // A thick spine sets a long title bigger on two lines than it could on one.
        let thick = fit("The Dungeon Anarchist’s Cookbook", 26, 80)
        XCTAssertEqual(thick.lines, ["The Dungeon", "Anarchist's Cookbook"])
        XCTAssertGreaterThan(thick.size, 6)
        for width in [10.0, 14, 19, 33] { XCTAssertGreaterThanOrEqual(fit("The Hitchhiker's Guide to the Galaxy", width, 80).size, WidgetSpines.tightest) }
    }

    /// A book as the widget sets it, on a shelf 100 points tall.
    private func set(_ title: String, _ author: String?, _ genre: String?, thickness: Double, series: String? = nil) -> WidgetSpines.Layout {
        WidgetSpines.layout(title: title, author: author, genre: genre, series: series, thickness: thickness,
                            height: 100 * Spines.height(title: series ?? title), shelf: 100) { text, size, style in Spines.textLength(text, style) * size }
    }

    func testAuthorNeedsAThickSpineAndRoomForTheTitle() {
        XCTAssertEqual(set("It", "Stephen King", "horror", thickness: 38.9).author?.name, "King")
        XCTAssertNil(set("It", "Stephen King", "horror", thickness: 14).author)
        XCTAssertNil(set("It", "Pat Featherstonehaugh", "horror", thickness: 38.9).author)
        // It would fit, but only by making the title much smaller.
        XCTAssertNil(set("Incidents Around the House", "Josh Malerman", "horror", thickness: 30).author)
    }

    func testTheRibbonCoversNoLettering() {
        for genre in ["fantasy", "science-fiction", "classics", "humor", "horror", "poetry"] {
            for (title, thickness) in [("Saltwater Hymns", 14.0), ("The Butcher’s Masquerade", 29), ("It", 38.9)] {
                let layout = WidgetSpines.layout(title: title, author: "Stephen King", genre: genre, series: nil, thickness: thickness, height: 74, shelf: 78,
                                                 head: 7.5) { text, size, style in Spines.textLength(text, style) * size }
                XCTAssertGreaterThanOrEqual(layout.titleBox.y, 7.5, "\(title), \(genre)")
                XCTAssertGreaterThanOrEqual(layout.author?.box.y ?? 7.5, 7.5, "\(title), \(genre)")
                if let author = layout.author, author.box.y < layout.titleBox.y {
                    XCTAssertLessThanOrEqual(author.box.y + author.box.h, layout.titleBox.y + 0.01, "\(title), \(genre)")
                }
                for line in layout.title.lines {
                    XCTAssertLessThanOrEqual(Spines.textLength(line, layout.style) * layout.title.size, layout.titleBox.h + 0.01, "\(title), \(genre)")
                }
            }
        }
    }

    func testALabelsFrameGivesWayToATitleOnTwoLines() {
        func label(_ thickness: Double, _ shelf: Double) -> WidgetSpines.Layout {
            WidgetSpines.layout(title: "To Kill a Mockingbird", author: nil, genre: "classics", series: nil, thickness: thickness, height: shelf * 0.88, shelf: shelf) { text, size, style in
                Spines.textLength(text, style) * size
            }
        }
        XCTAssertEqual(label(14, 78).binding, .label)
        XCTAssertEqual(label(14, 78).title.lines.count, 2)
        XCTAssertFalse(label(14, 78).isFramed)
        XCTAssertEqual(label(14, 103).title.lines.count, 1)
        XCTAssertTrue(label(14, 103).isFramed)
        XCTAssertTrue(label(34, 103).isFramed)
    }

    func testBooksAreBoundAsInTheLibrary() {
        for (title, genre, series) in [("The Gunslinger", "fantasy", "darktower"), ("The Waste Lands", "fantasy", "darktower"), ("1984", "dystopian", nil), ("Piranesi", nil, nil)] as [(String, String?, String?)] {
            let library = Spines.layout(title: title, author: nil, pages: 400, genre: genre, series: series)
            let widget = set(title, nil, genre, thickness: 20, series: series)
            XCTAssertEqual(widget.binding, library.binding, title)
            XCTAssertEqual(widget.style, library.style, title)
        }
    }

    func testTitlesFitTheirPlace() {
        let titles = ["Red Rising", "Carl’s Doomsday Scenario", "The Three-Body Problem", "A Short Stay in Hell", "To Kill a Mockingbird", "Mistborn: The Final Empire"]
        for title in titles {
            for genre in ["fantasy", "science-fiction", "classics", "humor", "horror", "poetry"] {
                for thickness in [12.0, 20, 30] {
                    let layout = set(title, "Stephen King", genre, thickness: thickness)
                    XCTAssertGreaterThanOrEqual(layout.title.size, WidgetSpines.tightest)
                    for line in layout.title.lines {
                        XCTAssertLessThanOrEqual(Spines.textLength(line, layout.style) * layout.title.size, layout.titleBox.h + 0.01, "\(title), \(genre), \(thickness)")
                    }
                }
            }
        }
    }

    func testShelvesKeepTheNewestBooksAndTheOneBeingRead() {
        // Each book takes 20 and a gap of 2: four to a shelf of 88.
        let books = Array(repeating: 20.0, count: 10)
        XCTAssertEqual(WidgetSpines.shelves(books: books, reading: 30, empties: 5, rows: 1, width: 88), [[.book(8), .book(9), .reading]])
        XCTAssertEqual(WidgetSpines.shelves(books: books, reading: nil, empties: 0, rows: 3, width: 88),
                       [[.book(0), .book(1), .book(2), .book(3)], [.book(4), .book(5), .book(6), .book(7)], [.book(8), .book(9)]])
        XCTAssertEqual(WidgetSpines.shelves(books: [20], reading: 30, empties: 9, rows: 1, width: 88), [[.book(0), .reading, .empty, .empty]])
        XCTAssertEqual(WidgetSpines.shelves(books: [], reading: nil, empties: 0, rows: 3, width: 88), [[], [], []])
        XCTAssertEqual(WidgetSpines.shelves(books: books, reading: 30, empties: 5, rows: 2, width: 0).count, 2)
    }

    func testThickBooksLeanLess() {
        XCTAssertEqual(WidgetSpines.lean(thickness: 12), 10)
        XCTAssertLessThan(WidgetSpines.lean(thickness: 38), 6)
    }

    func testReadsSnapshotsFromOlderBuilds() throws {
        let old = ##"{"title":"Dune","tint":"#C8722A"}"##
        let spine = try JSONDecoder().decode(WidgetSnapshot.Spine.self, from: Data(old.utf8))
        XCTAssertNil(spine.palette)
        XCTAssertNil(spine.pages)
        let full = WidgetSnapshot.Spine(title: "Dune", tint: nil, author: "Frank Herbert", pages: 600, genre: "science-fiction",
                                        palette: .init(base: "#c8722a", accent: "#000000", ink: "#000000"))
        XCTAssertEqual(try JSONDecoder().decode(WidgetSnapshot.Spine.self, from: JSONEncoder().encode(full)), full)
    }

    func testTheWidgetExtensionCarriesEveryFace() throws {
        let plugIns = try XCTUnwrap(Bundle.main.builtInPlugInsURL)
        let widgets = try XCTUnwrap(Bundle(url: plugIns.appendingPathComponent("AuroraWidgets.appex")))
        let listed = try XCTUnwrap(widgets.object(forInfoDictionaryKey: "UIAppFonts") as? [String])
        for style in Spines.Style.allCases {
            guard let name = Spines.types[style]?.font else { continue }
            XCTAssertTrue(listed.contains(name + ".ttf"), name)
            XCTAssertNotNil(widgets.url(forResource: name, withExtension: "ttf"), name)
        }
    }
}

/// The Bookshelf widget's shelves: which books, in what order, and how covers fit.
final class WidgetShelvesTests: XCTestCase {
    private typealias Spine = WidgetSnapshot.Spine
    private typealias ID = WidgetSnapshot.ShelfID

    private func book(_ title: String, _ author: String? = nil, finished: String? = nil, series: String? = nil, place: Double? = nil, color: String = "#808080") -> Spine {
        Spine(title: title, tint: nil, author: author, palette: .init(base: color, accent: "#ffffff", ink: "#ffffff"), finishedOn: finished,
              series: series, seriesPlace: place)
    }

    private func snapshot() -> WidgetSnapshot {
        var s = WidgetSnapshot(reading: [], goal: .init(year: 2026, target: 5, finished: 2, paceText: ""), streak: nil, updatedAt: .distantPast)
        s.finished = [book("A"), book("B")]
        s.shelfBooks = [book("Old"), book("New"), book("Mine")]
        s.shelves = [.init(id: ID.read, name: "", count: 90, books: [0, 1]), .init(id: ID.reading, name: "", count: 1, books: []),
                     .init(id: "abc", name: "Cozy fantasy", count: 2, books: [2, 0, 7])]
        return s
    }

    func testTheYearShelfIsAsItWas() {
        let year = snapshot().contents(of: ID.year, year: 2030)
        XCTAssertEqual(year?.title, "2026 shelf")
        XCTAssertEqual(year?.count, "2 of 5")
        XCTAssertEqual(year?.empties, 3)
        XCTAssertEqual(year?.books.map(\.title), ["A", "B"])
        XCTAssertEqual(year?.showsReading, true)
        // A pages goal has no number of books to aim for.
        var pages = snapshot()
        pages.goal = .init(year: 2026, target: 5000, finished: 800, paceText: "", unit: "pages")
        XCTAssertEqual(pages.contents(of: ID.year, year: 2026)?.count, "2 finished")
        XCTAssertEqual(pages.contents(of: ID.year, year: 2026)?.empties, 0)
    }

    func testOtherShelvesTakeTheirBooksFromTheSharedList() {
        let s = snapshot()
        let read = s.contents(of: ID.read, year: 2026)
        XCTAssertEqual(read?.books.map(\.title), ["Old", "New"])
        XCTAssertEqual(read?.count, "90 books", "the whole shelf's count, not only the books kept")
        XCTAssertEqual(read?.keepsLast, true)
        XCTAssertEqual(s.contents(of: ID.reading, year: 2026)?.count, "1 book")
        let own = s.contents(of: "abc", year: 2026)
        XCTAssertEqual(own?.title, "Cozy fantasy")
        XCTAssertEqual(own?.books.map(\.title), ["Mine", "Old"], "a place that isn't there is skipped")
        XCTAssertEqual(own?.keepsLast, false)
        XCTAssertEqual(own?.showsReading, false)
        XCTAssertNil(s.contents(of: "gone", year: 2026))
    }

    func testOrders() {
        let books = [
            book("The Well of Ascension", "Brandon Sanderson", finished: "2026-03-01", series: "mistborn", place: 2, color: "#1030c0"),
            book("Circe", "Madeline Miller", color: "#101010"),
            book("Mistborn", "Brandon Sanderson", finished: "2026-05-01", series: "mistborn", place: 1, color: "#c01020"),
            book("A Memory Called Empire", "Arkady Martine", finished: "2026-01-01", color: "#20a040"),
        ]
        func titles(_ order: WidgetShelfOrder) -> [String] { order.arranged(books).map { books[$0].title } }
        XCTAssertEqual(WidgetShelfOrder.usual.arranged(books), [0, 1, 2, 3])
        XCTAssertEqual(titles(.newest), ["Mistborn", "The Well of Ascension", "A Memory Called Empire", "Circe"])
        XCTAssertEqual(titles(.author), ["A Memory Called Empire", "Circe", "Mistborn", "The Well of Ascension"])
        XCTAssertEqual(titles(.series), ["Mistborn", "The Well of Ascension", "Circe", "A Memory Called Empire"])
        XCTAssertEqual(titles(.title), ["Circe", "A Memory Called Empire", "Mistborn", "The Well of Ascension"])
        XCTAssertEqual(titles(.color), ["Mistborn", "A Memory Called Empire", "The Well of Ascension", "Circe"])
        for order in WidgetShelfOrder.allCases { XCTAssertEqual(order.arranged(books).sorted(), [0, 1, 2, 3]) }
    }

    func testCrimsonsStandWithTheRedsAndGreysGoDarkToLight() {
        let key = WidgetShelfOrder.colorKey
        XCTAssertLessThan(key("#c01028"), key("#c0a010"))
        XCTAssertLessThan(key("#c010a0"), key("#0a0a0a"))
        XCTAssertLessThan(key("#0a0a0a"), key("#f0f0f0"))
    }

    func testAnotherOrderKeepsTheSameBooks() {
        // Four fit on a shelf of 88; the two oldest are left off however the rest are arranged.
        let books = Array(repeating: 20.0, count: 6)
        XCTAssertEqual(WidgetSpines.shelves(books: books, order: [5, 0, 4, 1, 3, 2], reading: nil, empties: 0, rows: 1, width: 88),
                       [[.book(5), .book(4), .book(3), .book(2)]])
        // A shelf in your own order keeps its start.
        XCTAssertEqual(WidgetSpines.shelves(books: books, keepsLast: false, reading: nil, empties: 0, rows: 1, width: 88),
                       [[.book(0), .book(1), .book(2), .book(3)]])
    }

    func testCoversFillTheBoard() {
        for (row, height) in [(332.0, 103.0), (332, 97), (260, 79), (260, 75), (332, 132), (90, 100), (40, 100)] {
            let fit = WidgetCovers.fit(row: row, height: height)
            let shelf = WidgetSpines.shelves(books: Array(repeating: fit.width, count: 30), reading: nil, empties: 0, rows: 1, width: row, gap: fit.gap)[0]
            let used = Double(shelf.count) * fit.width + Double(shelf.count - 1) * fit.gap
            XCTAssertLessThanOrEqual(used, row)
            XCTAssertGreaterThan(used, row - (shelf.count > 1 ? 1 : fit.width), "\(row) x \(height)")
            XCTAssertLessThanOrEqual(fit.width * 1.5, height + 0.01)
            XCTAssertGreaterThanOrEqual(fit.gap, WidgetCovers.gap - 0.02)
        }
        XCTAssertEqual(WidgetCovers.fit(row: 0, height: 0).width, 0)
    }

    func testHeadingsReadOnEveryWall() throws {
        // A theme's colors can be anything, mid tones the hardest.
        let picked = ["#ffffff", "#000000", "#808080", "#ff0000", "#00ff00", "#0000ff", "#5b8def", "#2f5fb3", "#f2c14e", "#d9645a", "#5f7d95", "#6F9A5E", "#2f6f6d"]
        XCTAssertNil(ShelfWall.painted(nil))
        XCTAssertNil(ShelfBoardColors.painted("blue"))
        for colors in try ShelfWall.all + picked.map({ try XCTUnwrap(ShelfWall.painted($0)) }) {
            // As painted, and as iOS lights it.
            XCTAssertEqual(colors.seen.count, 4)
            for wall in colors.seen {
                for ink in [colors.ink, colors.inkMuted] {
                    XCTAssertGreaterThanOrEqual(try XCTUnwrap(SpineColour.RGB(hex: ink)).contrast(with: wall), 4.5, "\(ink) on \(wall.hex)")
                }
                // The count in its capsule, on a glass shelf.
                let pill = colors.pill
                let behind = wall.mixed(with: pill.isBlack ? SpineColour.RGB(0, 0, 0) : SpineColour.RGB(1, 1, 1), pill.opacity)
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(SpineColour.RGB(hex: colors.ink)).contrast(with: behind), 4.5, "\(colors.ink) on the capsule on \(wall.hex)")
            }
        }
    }

    /// The Cover widget's panel on My theme: small words and buttons on any color.
    func testCoverPanelReads() throws {
        for color in ["#547b7f", "#2f5fb3", "#3b3a6b", "#f2a65a", "#6f9a5e", "#f2c14e", "#ffffff", "#00ff00", "#000000"] {
            let panel = try XCTUnwrap(ShelfWall.painted(color))
            let ink = try XCTUnwrap(SpineColour.RGB(hex: panel.ink))
            for wall in panel.seen {
                XCTAssertGreaterThanOrEqual(wall.mixed(with: ink, panel.mutedOpacity).contrast(with: wall), 4.5, "small text on \(color)")
                let button = wall.mixed(with: panel.pill.isBlack ? SpineColour.RGB(0, 0, 0) : SpineColour.RGB(1, 1, 1), panel.pill.opacity)
                XCTAssertGreaterThanOrEqual(ink.contrast(with: button), 4.5, "a button on \(color)")
            }
        }
    }

    /// iOS lights the top of a tile more than its middle, where the Cover's panel starts.
    func testAWallPartwayDownLooksLikeOneFromTheTop() throws {
        let wall = try XCTUnwrap(ShelfWall.painted("#6f4e31")), white = SpineColour.RGB(1, 1, 1)
        XCTAssertEqual(wall.top(startingAt: 0).lowercased(), wall.top.lowercased())
        let full = try XCTUnwrap(SpineColour.RGB(hex: wall.top)).mixed(with: white, ShelfWall.sheen.top)
        for place in [0.4, 0.6, 1] {
            let light = ShelfWall.sheen.top + (ShelfWall.sheen.bottom - ShelfWall.sheen.top) * place
            let lit = try XCTUnwrap(SpineColour.RGB(hex: wall.top(startingAt: place))).mixed(with: white, light)
            XCTAssertEqual(lit.r, full.r, accuracy: 0.006)
            XCTAssertEqual(lit.g, full.g, accuracy: 0.006)
            XCTAssertEqual(lit.b, full.b, accuracy: 0.006)
        }
    }

    func testSnapshotsKeepTheirShelves() throws {
        let s = snapshot()
        let read = try WidgetStore.decoder.decode(WidgetSnapshot.self, from: WidgetStore.encoder.encode(s))
        XCTAssertEqual(read.shelves, s.shelves)
        XCTAssertEqual(read.shelfBooks, s.shelfBooks)
        // An older build's snapshot still has its year, and no other shelf.
        let old = try WidgetStore.decoder.decode(WidgetSnapshot.self, from: Data(#"{"reading":[],"updatedAt":"2026-12-10T10:00:00Z","finished":[{"title":"Dune"}]}"#.utf8))
        XCTAssertEqual(old.contents(of: ID.year, year: 2026)?.books.count, 1)
        XCTAssertNil(old.contents(of: ID.read, year: 2026))
    }
}

final class SpineColourTests: XCTestCase {
    private typealias RGB = SpineColour.RGB

    /// A cover as R, G, B, A bytes: each colour fills its share of 100 pixels.
    private func cover(_ parts: [(hex: String, share: Int)]) -> [UInt8] {
        parts.flatMap { part -> [UInt8] in
            let c = RGB(hex: part.hex)!
            let pixel = [UInt8((c.r * 255).rounded()), UInt8((c.g * 255).rounded()), UInt8((c.b * 255).rounded()), 255]
            return Array(repeating: pixel, count: part.share).flatMap { $0 }
        }
    }

    func testHexAndHueRoundTrip() {
        XCTAssertEqual(RGB(hex: "#1F3A5F")?.hex, "#1F3A5F")
        XCTAssertNil(RGB(hex: "blue"))
        XCTAssertNil(RGB(hex: nil))
        let c = RGB(hex: "#2A9D8F")!
        let (h, s, b) = c.hsb
        XCTAssertEqual(RGB(h: h, s: s, b: b).hex, "#2A9D8F")
        XCTAssertEqual(RGB(hex: "#000000")!.luminance, 0, accuracy: 0.001)
        XCTAssertEqual(RGB(hex: "#FFFFFF")!.luminance, 1, accuracy: 0.001)
    }

    func testACoverIsItsBiggestPatchOfColourNotItsAverage() {
        // Navy with an orange sun and white lettering: the average is a dull grey-brown.
        XCTAssertEqual(SpineColour.dominant(rgba: cover([("#1F3A5F", 60), ("#D2552B", 25), ("#FFFFFF", 15)])), "#1F3A5F")
        // Two different covers with much the same average still come out different.
        let teal = SpineColour.dominant(rgba: cover([("#2A9D8F", 55), ("#B8312F", 45)]))
        let red = SpineColour.dominant(rgba: cover([("#B8312F", 55), ("#2A9D8F", 45)]))
        XCTAssertEqual(teal, "#2A9D8F")
        XCTAssertEqual(red, "#B8312F")
    }

    func testABlackOrWhiteCoverTakesItsPatchOfColour() {
        XCTAssertEqual(SpineColour.dominant(rgba: cover([("#0A0A0A", 85), ("#E3B23C", 15)])), "#E3B23C")
        XCTAssertEqual(SpineColour.dominant(rgba: cover([("#F5F5F5", 88), ("#A3201D", 12)])), "#A3201D")
    }

    func testACoverWithNoColourKeepsItsNeutral() {
        XCTAssertEqual(SpineColour.dominant(rgba: cover([("#0A0A0A", 96), ("#E3B23C", 4)])), "#0A0A0A")
        XCTAssertEqual(SpineColour.dominant(rgba: cover([("#F5F5F5", 70), ("#0A0A0A", 30)])), "#F5F5F5")
        XCTAssertNil(SpineColour.dominant(rgba: []))
        XCTAssertNil(SpineColour.dominant(rgba: [10, 10, 10, 0]), "see-through pixels don't count")
    }

    @MainActor
    func testTheAppReadsACoverImageInTheRightChannelOrder() throws {
        let size = CGSize(width: 60, height: 90)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(red: 0x1F / 255.0, green: 0x3A / 255.0, blue: 0x5F / 255.0, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(red: 0xD2 / 255.0, green: 0x55 / 255.0, blue: 0x2B / 255.0, alpha: 1).setFill()
            context.fill(CGRect(x: 12, y: 12, width: 30, height: 30))
        }
        let colour = try XCTUnwrap(RGB(hex: WidgetSync.spineHex(image)))
        // Navy, not the orange patch, and not navy with red and blue swapped.
        XCTAssertEqual(colour.r, 0x1F / 255.0, accuracy: 0.04)
        XCTAssertEqual(colour.g, 0x3A / 255.0, accuracy: 0.04)
        XCTAssertEqual(colour.b, 0x5F / 255.0, accuracy: 0.04)
    }

    func testShelfToneKeepsTheHueAndLiftsColoursOutOfTheShadow() {
        let ink = RGB(hex: "#1B1B2F")!
        let toned = SpineColour.shelf(ink)
        XCTAssertEqual(toned.hsb.h, ink.hsb.h, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(toned.hsb.b, 0.36 - 0.001)
        XCTAssertEqual(SpineColour.shelf(RGB(hex: "#3C5A8C")!).hex, "#3C5A8C", "a mid-tone colour is left alone")
        XCTAssertGreaterThanOrEqual(SpineColour.shelf(RGB(hex: "#000000")!).hsb.b, 0.26 - 0.001)
        XCTAssertLessThanOrEqual(SpineColour.shelf(RGB(hex: "#FFFFFF")!).hsb.b, 0.84 + 0.001)
    }

    func testLetteringIsATonedSpineColourThatStillReads() {
        for hex in ["#B8312F", "#2E6F9E", "#D9A441", "#1B1B2F", "#7A6A4F", "#5B1A1A", "#8A8F98", "#2A9D8F", "#E9D8A6", "#6E8048", "#000000", "#FFFFFF"] {
            let spine = SpineColour.shelf(RGB(hex: hex)!)
            let ink = SpineColour.lettering(on: spine)
            XCTAssertGreaterThanOrEqual(ink.contrast(with: spine), 3.4, "\(hex) reads")
            XCTAssertLessThan(ink.contrast(with: spine), 4.6, "\(hex) isn't stark")
        }
        // Light lettering on a dark spine, dark on a pale one.
        let navy = RGB(hex: "#1F3A5F")!, creamCover = SpineColour.shelf(RGB(hex: "#E9D8A6")!)
        XCTAssertGreaterThan(SpineColour.lettering(on: navy).luminance, navy.luminance)
        XCTAssertLessThan(SpineColour.lettering(on: creamCover).luminance, creamCover.luminance)
    }
}

final class WidgetCoverTests: XCTestCase {
    func testTheReadersOwnCoverWinsThenTheFilesThenTheBooks() {
        XCTAssertEqual(WidgetSync.coverSource(own: "https://x/pick.jpg", localFile: "abc.jpg", book: "https://x/book.jpg"), "https://x/pick.jpg")
        XCTAssertEqual(WidgetSync.coverSource(own: nil, localFile: "abc.jpg", book: "https://x/book.jpg"), "file:abc.jpg")
        XCTAssertEqual(WidgetSync.coverSource(own: nil, localFile: nil, book: "https://x/book.jpg"), "https://x/book.jpg")
        XCTAssertNil(WidgetSync.coverSource(own: "", localFile: nil, book: nil))
    }

    func testChoosingOtherCoverArtGivesTheWidgetANewFile() {
        let book = UUID()
        let old = WidgetSync.coverKey(bookId: book, source: "https://x/book.jpg")
        XCTAssertEqual(old, WidgetSync.coverKey(bookId: book, source: "https://x/book.jpg"), "the same picture keeps its name")
        XCTAssertNotEqual(old, WidgetSync.coverKey(bookId: book, source: "https://x/pick.jpg"))
        XCTAssertNotEqual(old, WidgetSync.coverKey(bookId: UUID(), source: "https://x/book.jpg"))
        XCTAssertTrue(old.hasPrefix(book.uuidString.lowercased() + "-"))
    }
}

final class DeepLinkTests: XCTestCase {
    func testRoutesWidgetLinks() {
        let id = UUID()
        XCTAssertEqual(DeepLinks.route(for: AuroraLink.book(id)), .book(id))
        XCTAssertEqual(DeepLinks.route(for: AuroraLink.stats), .stats)
        XCTAssertEqual(DeepLinks.route(for: AuroraLink.goals), .goals)
        XCTAssertEqual(DeepLinks.route(for: AuroraLink.home), .home)
        XCTAssertEqual(DeepLinks.route(for: AuroraLink.library), .shelf)
    }

    func testWebLinksOpenInTheApp() {
        let id = UUID()
        XCTAssertEqual(DeepLinks.route(for: URL(string: "https://bookworms.live/join/abcde-12345")!), .join("ABCDE12345"))
        XCTAssertEqual(DeepLinks.route(for: URL(string: "https://bookworms.live/books/\(id.uuidString)")!), .book(id))
        XCTAssertNil(DeepLinks.route(for: URL(string: "https://bookworms.live/settings")!))
        XCTAssertNil(DeepLinks.route(for: URL(string: "https://example.com/join/ABCDE12345")!))
    }

    func testLeavesSignInCallbacksAlone() {
        XCTAssertNil(DeepLinks.route(for: URL(string: "aurora://auth-callback#access_token=x")!))
        XCTAssertNil(DeepLinks.route(for: URL(string: "aurora://book/not-a-uuid")!))
    }
}

final class WidgetLogTests: XCTestCase {
    private func book(percent: Double, format: String = "physical", pages: Int? = 300, seconds: Int? = nil, pageCount: Int? = nil) -> WidgetSnapshot.Book {
        .init(id: UUID(), bookId: UUID(), title: "Book", authors: [], percent: percent, remaining: nil, finishText: nil, coverFile: nil,
              format: format, totalPages: pages, totalSeconds: seconds, pageCount: pageCount)
    }

    private func snapshot(_ books: [WidgetSnapshot.Book], streakDay: String, atRisk: Bool, current: Int = 4) -> WidgetSnapshot {
        WidgetSnapshot(
            reading: books, goal: nil,
            streak: .init(current: current, atRisk: atRisk, day: streakDay),
            updatedAt: .distantPast,
            rings: [
                .init(key: "today", label: "Today", value: 0, target: 20, caption: ""),
                .init(key: "week", label: "This week", value: 2, target: 5, caption: ""),
                .init(key: "streak", label: "Streak", value: current, target: 7, caption: ""),
            ]
        )
    }

    func testTenPagesMovesTheBookAndCountsToday() {
        let b = book(percent: 50) // page 150 of 300
        let today = WidgetSnapshot.Streak.dayFormatter.string(from: Date())
        var s = snapshot([book(percent: 10), b], streakDay: today, atRisk: true)
        let log = WidgetActions.apply(step: .init(kind: .pages, amount: 10), to: b.id, in: &s)
        XCTAssertEqual(log?.page, 160)
        XCTAssertEqual(log?.percent ?? 0, 53.33, accuracy: 0.01)
        XCTAssertEqual(s.reading.first?.id, b.id, "the logged book becomes the current one")
        XCTAssertEqual(s.reading.first?.remaining, "140 pages left")
        XCTAssertEqual(s.streak?.current, 5)
        XCTAssertEqual(s.streak?.atRisk, false)
        XCTAssertEqual(s.ring("today")?.value, 10)
        XCTAssertEqual(s.ring("week")?.value, 3)
        XCTAssertEqual(s.ring("streak")?.value, 5)
    }

    func testSecondPressTheSameDayDoesNotGrowTheStreakAgain() {
        let b = book(percent: 50)
        let today = WidgetSnapshot.Streak.dayFormatter.string(from: Date())
        var s = snapshot([b], streakDay: today, atRisk: true)
        _ = WidgetActions.apply(step: .init(kind: .pages, amount: 10), to: b.id, in: &s)
        _ = WidgetActions.apply(step: .init(kind: .pages, amount: 10), to: b.id, in: &s)
        XCTAssertEqual(s.streak?.current, 5)
        XCTAssertEqual(s.ring("today")?.value, 20)
        XCTAssertEqual(s.ring("week")?.value, 3)
    }

    func testAudiobookAddsFifteenMinutes() {
        let b = book(percent: 50, format: "audiobook", pages: nil, seconds: 36000)
        XCTAssertEqual(WidgetLogStep.step(for: b), .init(kind: .minutes, amount: 15))
        var s = snapshot([b], streakDay: "2026-01-01", atRisk: false)
        let log = WidgetActions.apply(step: .init(kind: .minutes, amount: 15), to: b.id, in: &s)
        XCTAssertEqual(log?.positionSeconds, 18900)
        XCTAssertEqual(s.reading.first?.remaining, "4h 45m left")
        // 15 minutes of a 10-hour book is 2.5% of it; with no page count the book counts as 300 pages.
        XCTAssertEqual(s.ring("today")?.value, 8)
    }

    func testListeningFillsTodayByThePagesHeard() {
        // 15 minutes of a 10-hour, 400-page book: 2.5% of it, so 10 pages, not 15.
        let b = book(percent: 50, format: "audiobook", pages: nil, seconds: 36000, pageCount: 400)
        let today = WidgetSnapshot.Streak.dayFormatter.string(from: Date())
        var s = snapshot([b], streakDay: today, atRisk: true)
        s.days = [.init(date: today, pages: 4, seconds: 0, percent: 0)]
        _ = WidgetActions.apply(step: .init(kind: .minutes, amount: 15), to: b.id, in: &s)
        XCTAssertEqual(s.ring("today")?.value, 10)
        XCTAssertEqual(s.days?.last?.seconds, 900)
        XCTAssertEqual(s.days?.last?.listenedPages, 10)
        XCTAssertEqual(s.days?.last?.effort, 14)
    }

    func testNoLengthFallsBackToPercent() {
        XCTAssertEqual(WidgetLogStep.step(for: book(percent: 20, pages: nil)).kind, .percent)
    }

    func testNeverFinishesABookFromAWidget() {
        let b = book(percent: 98) // page 294 of 300
        var s = snapshot([b], streakDay: "2026-01-01", atRisk: false)
        XCTAssertNil(WidgetActions.next(step: .init(kind: .pages, amount: 10), for: b))
        XCTAssertNil(WidgetActions.apply(step: .init(kind: .pages, amount: 10), to: b.id, in: &s))
        XCTAssertEqual(s.reading.first?.percent, 98)
    }

    func testOldSnapshotsStillDecode() throws {
        let json = #"{"reading":[{"id":"\#(UUID())","bookId":"\#(UUID())","title":"T","authors":[],"percent":5}],"updatedAt":"2026-12-01T00:00:00Z"}"#
        let s = try WidgetStore.decoder.decode(WidgetSnapshot.self, from: Data(json.utf8))
        XCTAssertNil(s.rings)
        XCTAssertNil(s.reading.first?.totalPages)
    }

    func testChosenStepSizes() {
        let b = book(percent: 0)
        XCTAssertEqual(WidgetLogStep.step(for: b, pages: 25).label, "+25 pages")
        var s = snapshot([b], streakDay: "2026-01-01", atRisk: false)
        let log = WidgetActions.apply(step: .init(kind: .pages, amount: 50), to: b.id, in: &s)
        XCTAssertEqual(log?.page, 50)
        XCTAssertEqual(s.lastLog?.text, "Logged 50 pages")
    }

    func testUndoPutsEverythingBack() {
        let first = book(percent: 10)
        let b = book(percent: 50)
        let today = WidgetSnapshot.Streak.dayFormatter.string(from: Date())
        let original = snapshot([first, b], streakDay: today, atRisk: true)
        var s = original
        let log = WidgetActions.apply(step: .init(kind: .pages, amount: 10), to: b.id, in: &s)!
        XCTAssertNotEqual(s.reading, original.reading)
        let undone = WidgetActions.undo(log.id, in: &s)
        XCTAssertNotNil(undone)
        XCTAssertEqual(s.reading, original.reading)
        XCTAssertEqual(s.streak, original.streak)
        XCTAssertEqual(s.rings, original.rings)
        XCTAssertNil(s.lastLog)
        // A second undo of the same log does nothing.
        XCTAssertNil(WidgetActions.undo(log.id, in: &s))
    }

    func testLogTimeIsWholeSecondsAndMatchesUndo() {
        let b = book(percent: 50)
        var s = snapshot([b], streakDay: "2027-01-14", atRisk: false)
        let now = Date(timeIntervalSince1970: 1_800_000_000.75)
        let log = WidgetActions.apply(step: .init(kind: .pages, amount: 10), to: b.id, in: &s, now: now)!
        XCTAssertEqual(log.createdAt.timeIntervalSince1970, 1_800_000_000)
        XCTAssertEqual(s.lastLog?.at, log.createdAt)
        XCTAssertEqual(WidgetServer.timestamp.string(from: log.createdAt), "2027-01-15T08:00:00Z")
    }

    func testWidgetAuthExpiry() {
        let auth = WidgetAuth(url: URL(string: "https://example.invalid")!, key: "k", token: "t", expiresAt: Date().addingTimeInterval(30))
        XCTAssertFalse(auth.isValid())
        XCTAssertTrue(WidgetAuth(url: auth.url, key: "k", token: "t", expiresAt: Date().addingTimeInterval(3600)).isValid())
    }
}

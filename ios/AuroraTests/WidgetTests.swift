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

    func testShorterFormsEndOnAWholeWordAndPossessivesComeLast() {
        XCTAssertEqual(WidgetSnapshot.spineTitles("Tress of the Emerald Sea"), ["Tress of the Emerald Sea", "Tress of the Emerald", "Tress"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("The Way of Kings"), ["The Way of Kings", "The Way"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("The Dungeon Anarchist's Cookbook"),
                       ["The Dungeon Anarchist's Cookbook", "The Dungeon", "The Dungeon Anarchist's"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("Carl's Doomsday Scenario"), ["Carl's Doomsday Scenario", "Carl's Doomsday", "Carl's"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("The Handmaid’s Tale"), ["The Handmaid’s Tale", "The Handmaid’s"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("Dungeon Crawler Carl"), ["Dungeon Crawler Carl", "Dungeon Crawler", "Dungeon"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("Mistborn: The Final Empire"), ["Mistborn"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("The Martian"), ["The Martian"])
        XCTAssertEqual(WidgetSnapshot.spineTitles("Eleanor, Park and Me"), ["Eleanor, Park and Me", "Eleanor, Park", "Eleanor"])
    }

    func testLuminanceTellsPaleCoversFromDarkOnes() {
        XCTAssertEqual(WidgetSnapshot.luminance(hex: "#000000") ?? -1, 0, accuracy: 0.001)
        XCTAssertEqual(WidgetSnapshot.luminance(hex: "#FFFFFF") ?? -1, 1, accuracy: 0.001)
        XCTAssertGreaterThan(WidgetSnapshot.luminance(hex: "#E9D8A6") ?? 0, 0.2, "a cream cover takes dark lettering")
        XCTAssertLessThan(WidgetSnapshot.luminance(hex: "#1F3A5F") ?? 1, 0.2, "a navy cover takes light lettering")
        XCTAssertNil(WidgetSnapshot.luminance(hex: nil))
        XCTAssertNil(WidgetSnapshot.luminance(hex: "blue"))
    }
}

final class DeepLinkTests: XCTestCase {
    func testRoutesWidgetLinks() {
        let id = UUID()
        XCTAssertEqual(DeepLinks.route(for: AuroraLink.book(id)), .book(id))
        XCTAssertEqual(DeepLinks.route(for: AuroraLink.stats), .stats)
        XCTAssertEqual(DeepLinks.route(for: AuroraLink.home), .home)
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
    private func book(percent: Double, format: String = "physical", pages: Int? = 300, seconds: Int? = nil) -> WidgetSnapshot.Book {
        .init(id: UUID(), bookId: UUID(), title: "Book", authors: [], percent: percent, remaining: nil, finishText: nil, coverFile: nil,
              format: format, totalPages: pages, totalSeconds: seconds)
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

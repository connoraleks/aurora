import XCTest
@testable import Aurora

/// Time read, for the reader's own pages an hour (`progress_events.measured`).
final class ReadingMeasureTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_000_000)
    private func after(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    func testAPageCountsTheTimeSinceTheLastTurn() {
        var timer = PageTimer()
        XCTAssertNil(timer.turned(to: 10, at: start, reading: true), "opening the book isn't reading")
        let read = timer.turned(to: 10.3, at: after(60), reading: true)
        XCTAssertEqual(read?.percent ?? 0, 0.3, accuracy: 0.0001)
        XCTAssertEqual(read?.seconds, 60)
        XCTAssertNil(timer.turned(to: 40, at: after(70), reading: false), "a jump")
        XCTAssertNil(timer.turned(to: 39.7, at: after(100), reading: true), "back a page")
        XCTAssertNil(timer.turned(to: 40, at: after(100 + 601), reading: true), "stepped away")
        XCTAssertEqual(timer.turned(to: 40.3, at: after(731), reading: true)?.seconds, 30)
    }

    func testTimeAwayFromTheBookIsLeftOut() {
        var timer = PageTimer()
        timer.start(at: 10, start)
        timer.stop()
        XCTAssertNil(timer.turned(to: 10.3, at: after(300), reading: true))
        timer.stop()
        timer.start(at: 10.3, after(500))
        XCTAssertEqual(timer.turned(to: 10.6, at: after(540), reading: true)?.seconds, 40)
        // The whole book got measured: the page is the same, only its percent is better.
        timer.correct(to: 12)
        XCTAssertEqual(timer.turned(to: 12.5, at: after(580), reading: true)?.percent, 0.5)
    }

    func testANarratorIsTimedAPageAtATimeWithoutPausesAndSkips() {
        var timer = NarratorTimer()
        XCTAssertNil(timer.heard(to: 5000, at: start) { _ in 0 })
        XCTAssertNil(timer.heard(to: 5400, at: after(20)) { _ in 0 }, "not a page yet")
        XCTAssertNil(timer.heard(to: 5300, at: after(21)) { _ in 0 }, "a word or two back is only finding the place")
        let read = timer.heard(to: 5810, at: after(100)) { from in
            XCTAssertEqual(from, self.start)
            return 45
        }
        XCTAssertEqual(read?.characters, 810)
        XCTAssertEqual(read?.seconds, 55)
        XCTAssertNil(timer.heard(to: 12_000, at: after(110)) { _ in 0 }, "skipped ahead")
        XCTAssertEqual(timer.heard(to: 12_900, at: after(150)) { _ in 0 }?.seconds, 40)
        XCTAssertNil(timer.heard(to: 11_000, at: after(160)) { _ in 0 }, "went back")
    }

    func testALogCarriesWhatWasMeasured() throws {
        var stretch = ReadStretch()
        XCTAssertNil(stretch.measured)
        stretch.read(percent: 0.2, seconds: 10, listening: true, speed: 2)
        XCTAssertNil(stretch.measured, "too little to say anything")
        stretch.read(percent: 0.8, seconds: 30, listening: true, speed: 1)
        stretch.read(percent: 0.3, seconds: 25, listening: false)
        XCTAssertEqual(stretch.measured, .init(percent: 1, seconds: 40, speed: 1.25, listening: true))
        // By eye waits for the next log.
        let sent = stretch.taken()
        XCTAssertEqual(sent.measured?.listening, true)
        XCTAssertEqual(stretch.measured, .init(percent: 0.3, seconds: 25, speed: nil, listening: false))
        // And a log that failed goes with it too.
        stretch.add(sent)
        XCTAssertEqual(stretch.measured, .init(percent: 1, seconds: 40, speed: 1.25, listening: true))
        // Small bits add up over several logs.
        var short = ReadStretch()
        short.read(percent: 0.1, seconds: 15, listening: false)
        XCTAssertNil(short.taken().measured)
        short.read(percent: 0.1, seconds: 15, listening: false)
        XCTAssertEqual(short.taken().measured?.seconds, 30)
        XCTAssertNil(short.measured)
    }

    func testWhatGoesToTheDatabase() throws {
        var measure = ReadingMeasure()
        measure.add(percent: 1.23456, seconds: 840.4, speed: nil)
        func json(_ sent: ReadingMeasure.Sent) throws -> NSDictionary { try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(sent)) as? NSDictionary) }
        XCTAssertEqual(try json(measure.sent(listening: false)), ["percent": 1.235, "seconds": 840, "listening": false])
        // An Audible screenshot has only its speed, and one out of range was misread.
        XCTAssertEqual(try json(XCTUnwrap(ReadingMeasure.shown(speed: 2))), ["speed": 2, "listening": true])
        XCTAssertNil(ReadingMeasure.shown(speed: nil))
        XCTAssertNil(ReadingMeasure.shown(speed: 8))
    }

    func testOnlyAPageReadIsTimed() {
        var pace = PaceTracker()
        XCTAssertFalse(pace.record(position: 4, at: start))
        XCTAssertTrue(pace.record(position: 5, at: after(40)))
        XCTAssertFalse(pace.record(position: 6, at: after(42)), "flicked past")
        XCTAssertFalse(pace.record(position: 60, at: after(90)), "jumped")
    }
}

import Foundation

/// Times the pages read by eye: how far each turn went and how long it took since the last one.
struct PageTimer: Equatable {
    private var from: Mark?
    /// Longer than this on one page, and they stepped away.
    static let maxGap: TimeInterval = 10 * 60

    private struct Mark: Equatable {
        var percent: Double
        var time: Date
    }

    /// Counting starts here: the book was opened, or picked up again.
    mutating func start(at percent: Double, _ now: Date) { from = Mark(percent: percent, time: now) }

    /// Put down, or looking somewhere else in the book.
    mutating func stop() { from = nil }

    /// The same page has a better percent now that the whole book is measured.
    mutating func correct(to percent: Double) { from?.percent = percent }

    /// They're on this page now. How far and how long since the last, or nil when it wasn't
    /// `reading` (a jump, a page flipped past, a narrator's turn), went back, or took too long.
    mutating func turned(to percent: Double, at now: Date, reading: Bool) -> (percent: Double, seconds: Double)? {
        let before = from
        start(at: percent, now)
        guard reading, let before else { return nil }
        let (gained, seconds) = (percent - before.percent, now.timeIntervalSince(before.time))
        return gained > 0 && seconds > 0 && seconds <= Self.maxGap ? (gained, seconds) : nil
    }
}

/// Times a narrator, about a page of a phone at a time, whether or not the page is on screen.
struct NarratorTimer: Equatable {
    private var from: Mark?
    static let page = 800

    private struct Mark: Equatable {
        var characters: Int
        var time: Date
    }

    mutating func stop() { from = nil }

    /// The narrator is this many characters into the book. What they read since the last page's
    /// worth, once there is another; nil until then, and for a skip or a long silence. `paused`
    /// says how much of the time since then nobody was talking.
    mutating func heard(to characters: Int, at now: Date, paused: (Date) -> TimeInterval) -> (characters: Int, seconds: Double)? {
        guard let before = from else {
            from = Mark(characters: characters, time: now)
            return nil
        }
        let read = characters - before.characters
        guard abs(read) >= Self.page else { return nil }
        from = Mark(characters: characters, time: now)
        let seconds = now.timeIntervalSince(before.time) - paused(before.time)
        return read > 0 && read <= Self.page * 4 && seconds > 0 && seconds <= PageTimer.maxGap ? (read, seconds) : nil
    }
}

import Foundation

/// Learns how long a "position" takes this reader, so the reader can say how much time is left.
/// A position is a page of a comic, and a letter of a book: a book's pages hold more or less
/// text as the phone turns, folds or the text size changes, so a time per page wouldn't hold.
///
/// Page turns are timed; jumps (table of contents, links) and long pauses are ignored.
/// The estimate is an exponential moving average so it settles quickly but keeps
/// following the reader as they speed up or slow down.
struct PaceTracker: Equatable {
    /// Seconds per position, once measured.
    private(set) var secondsPerPosition: Double?
    private var lastPosition: Int?
    private var lastTime: Date?
    private var samples = 0

    /// Turns of more pages than this are jumps, not reading.
    var maxStep = 3
    /// A pause this long means the reader stepped away.
    var maxGap: TimeInterval = 10 * 60
    /// Faster than this is flipping, not reading.
    var minSecondsPerPage = 5.0
    /// Less of a page than this (the end of a chapter) says little about the pace.
    var minPage = 0.5
    var smoothing = 0.2

    init(secondsPerPosition: Double? = nil) {
        self.secondsPerPosition = secondsPerPosition
    }

    /// Whether the move was a page or a few read, rather than a jump, a flick through or a long break.
    /// `perPage` is how many positions a page holds, about.
    @discardableResult
    mutating func record(position: Int, perPage: Double = 1, at time: Date) -> Bool {
        // The same place laid out again (the phone turned) is still being read.
        guard position != lastPosition else { return false }
        defer {
            lastPosition = position
            lastTime = time
        }
        guard let lastPosition, let lastTime else { return false }
        let step = position - lastPosition
        let elapsed = time.timeIntervalSince(lastTime)
        let pages = Double(step) / max(1, perPage)
        guard step > 0, pages < Double(maxStep + 1), elapsed > 0, elapsed <= maxGap else { return false }
        guard elapsed / max(1, pages) >= minSecondsPerPage else { return false }
        guard pages >= minPage else { return true }
        let sample = elapsed / Double(step)
        if let current = secondsPerPosition {
            // Settle faster on the first few turns.
            let weight = samples < 5 ? 0.5 : smoothing
            secondsPerPosition = current + (sample - current) * weight
        } else {
            secondsPerPosition = sample
        }
        samples += 1
        return true
    }

    func timeLeft(positions: Int) -> TimeInterval? {
        guard let secondsPerPosition, positions > 0 else { return positions == 0 ? 0 : nil }
        return Double(positions) * secondsPerPosition
    }

    /// "12 min", "1h 20m", "less than a minute".
    static func describe(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 1 { return "less than a minute" }
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours)h" : "\(hours)h \(rest)m"
    }
}

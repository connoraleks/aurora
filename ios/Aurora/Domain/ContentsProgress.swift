import Foundation

/// How much of each contents entry has been read, and which one the reader is in.
/// Entries are given by where they start in the book, in canonical characters.
enum ContentsProgress {
    /// The last entry starting at or before `current`, or nil before the first one.
    static func currentEntry(starts: [Int], current: Int) -> Int? {
        var found: Int?
        for (index, start) in starts.enumerated() where start <= current {
            if let previous = found, starts[previous] > start { continue }
            found = index
        }
        return found
    }

    /// 0...1 per entry: an entry runs from its start to the next later start (or the end of
    /// the book). Entries sharing a start, or out of order, are judged by their own start.
    static func fractions(starts: [Int], total: Int, current: Int) -> [Double] {
        starts.enumerated().map { index, start in
            let end = starts[(index + 1)...].first { $0 > start } ?? total
            guard end > start else { return current >= start ? 1 : 0 }
            return min(1, max(0, Double(current - start) / Double(end - start)))
        }
    }
}

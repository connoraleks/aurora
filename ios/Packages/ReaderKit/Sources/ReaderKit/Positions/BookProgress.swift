import Foundation

/// Converts between positions and percent through the whole book, by canonical characters.
public struct BookProgress: Hashable {
    public let chapterLengths: [Int]
    public let total: Int
    private let starts: [Int]

    public init(chapterLengths: [Int]) {
        self.chapterLengths = chapterLengths
        var running = 0
        var starts: [Int] = []
        for length in chapterLengths {
            starts.append(running)
            running += max(0, length)
        }
        self.starts = starts
        total = running
    }

    /// Characters before chapter `index`.
    public func chapterStart(_ index: Int) -> Int {
        guard !starts.isEmpty else { return 0 }
        return starts[min(max(0, index), starts.count - 1)]
    }

    public func characters(at position: Position) -> Int {
        guard chapterLengths.indices.contains(position.index) else { return position.index < 0 ? 0 : total }
        return chapterStart(position.index) + min(max(0, position.offset), chapterLengths[position.index])
    }

    /// 0–100 with two decimals; 100 only at the very end.
    public func percent(at position: Position) -> Double {
        guard total > 0 else { return 0 }
        let chars = characters(at: position)
        var value = (Double(chars) / Double(total) * 100 * 100).rounded() / 100
        if chars < total, value >= 100 { value = 99.99 }
        return value
    }

    public func position(atPercent percent: Double) -> Position {
        guard total > 0, !chapterLengths.isEmpty else { return Position(index: 0, offset: 0) }
        let chars = Int((min(100, max(0, percent)) / 100 * Double(total)).rounded(.down))
        if chars >= total {
            let last = chapterLengths.count - 1
            return Position(index: last, offset: chapterLengths[last])
        }
        var index = 0
        for i in 0 ..< starts.count where starts[i] <= chars && chapterLengths[i] > 0 {
            index = i
        }
        return Position(index: index, offset: chars - starts[index])
    }
}

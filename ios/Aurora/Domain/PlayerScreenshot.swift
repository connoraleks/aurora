import Foundation

/// Reading an audiobook player screenshot (Audible and players laid out like it) from OCR
/// lines, top to bottom. Mirrors src/domain/player-screenshot.ts. Every value is a guess the
/// reader checks before saving.
enum PlayerScreenshot {
    struct Reading: Equatable {
        var chapterTitle: String?
        var chapterIndex: Int?
        var chapterElapsed: Int?
        var chapterLeft: Int?
        var bookLeft: Int?
        var speed: Double?
    }

    private static func clockSeconds(_ text: String) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 || parts.count == 3,
              parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }),
              parts[0].count <= 2, parts.dropFirst().allSatisfy({ $0.count == 2 })
        else { return nil }
        let n = parts.compactMap { Int($0) }
        guard n.count == parts.count, n.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
        return n.count == 2 ? n[0] * 60 + n[1] : n[0] * 3600 + n[1] * 60 + n[2]
    }

    private static let bookLeftPattern = try! NSRegularExpression(
        pattern: #"(?:(\d+)\s*(?:h|hr|hrs|hours?)\b\.?\s*)?(?:(\d+)\s*(?:m|min|mins|minutes?)\b\.?\s*)?left"#,
        options: [.caseInsensitive]
    )
    private static let speedPattern = try! NSRegularExpression(pattern: #"(?:^|\s|\()(\d(?:[.,]\d{1,2})?)\s*[x×]\b"#, options: [.caseInsensitive])
    private static let chapterish = try! NSRegularExpression(
        pattern: #"^(?:chapter|ch\.?|part|book|prologue|epilogue|introduction|preface|interlude|afterword|opening credits|end credits)\b"#,
        options: [.caseInsensitive]
    )

    private static func group(_ match: NSTextCheckingResult, _ i: Int, in s: String) -> String? {
        let r = match.range(at: i)
        guard r.location != NSNotFound, let range = Range(r, in: s) else { return nil }
        return String(s[range])
    }

    private static func looksLikeChapter(_ line: String) -> Bool {
        chapterish.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil
    }

    static func read(_ text: String, chapters: [Chapters.Chapter] = []) -> Reading {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: "—", with: "-").replacingOccurrences(of: "–", with: "-")
                .split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .filter { !$0.isEmpty }

        var reading = Reading()
        var clocks: [(seconds: Int, negative: Bool, line: Int)] = []

        for (i, line) in lines.enumerated() {
            let ns = NSRange(line.startIndex..., in: line)
            if reading.bookLeft == nil {
                for m in bookLeftPattern.matches(in: line, range: ns) {
                    let h = group(m, 1, in: line).flatMap(Int.init)
                    let min = group(m, 2, in: line).flatMap(Int.init)
                    if h != nil || min != nil {
                        reading.bookLeft = (h ?? 0) * 3600 + (min ?? 0) * 60
                        break
                    }
                }
            }
            if reading.speed == nil, let m = speedPattern.firstMatch(in: line, range: ns),
               let v = group(m, 1, in: line).flatMap({ Double($0.replacingOccurrences(of: ",", with: ".")) }), v >= 0.5, v <= 3.5
            {
                reading.speed = v
            }
            for token in line.split(separator: " ").map(String.init) {
                let negative = token.hasPrefix("-") || token.hasPrefix("−")
                let bare = negative ? String(token.dropFirst()) : token
                if let s = clockSeconds(bare) { clocks.append((s, negative, i)) }
            }
        }

        if let neg = clocks.first(where: { $0.negative }) {
            reading.chapterLeft = neg.seconds
            let nearest = clocks.filter { !$0.negative }.min { abs($0.line - neg.line) < abs($1.line - neg.line) }
            if let nearest, abs(nearest.line - neg.line) <= 2 { reading.chapterElapsed = nearest.seconds }
        }

        if !chapters.isEmpty {
            var byKey: [String: Chapters.Chapter] = [:]
            for c in chapters where byKey[Chapters.key(c.title)] == nil { byKey[Chapters.key(c.title)] = c }
            for line in lines {
                let exact = chapters.first { $0.title.lowercased() == line.lowercased() }
                let plausible = looksLikeChapter(line) || (line.count <= 3 && line.allSatisfy(\.isNumber))
                if let hit = exact ?? (plausible ? byKey[Chapters.key(line)] : nil) {
                    reading.chapterIndex = hit.index
                    reading.chapterTitle = hit.title
                    break
                }
            }
        }
        if reading.chapterTitle == nil {
            reading.chapterTitle = lines.first(where: looksLikeChapter).map { String($0.prefix(200)) }
        }
        return reading
    }

    /// Seconds into the audiobook: the book's time left (scaled back by speed) if the runtime
    /// is known, else chapter start plus time into it.
    static func audioPosition(_ r: Reading, chapters: [Chapters.Chapter], totalSeconds: Int?) -> Int? {
        if let left = r.bookLeft, let total = totalSeconds, total > 0 {
            let scaled = Int((Double(left) * (r.speed ?? 1)).rounded())
            if scaled <= total { return total - scaled }
        }
        if let index = r.chapterIndex, chapters.indices.contains(index), let start = chapters[index].audioStart {
            if let elapsed = r.chapterElapsed { return start + elapsed }
            if let left = r.chapterLeft, let end = chapters[index].audioEnd { return max(start, end - left) }
            return start
        }
        return nil
    }
}

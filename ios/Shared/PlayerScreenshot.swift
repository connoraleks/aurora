import Foundation
import CoreGraphics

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

    /// Audible leaves out a part that is zero, and shows seconds when the minutes are: "6h 5s left".
    private static let bookLeftPattern = try! NSRegularExpression(
        pattern: #"(?:(\d+)\s*(?:h|hr|hrs|hours?)\b\.?\s*)?(?:(\d+)\s*(?:m|min|mins|minutes?)\b\.?\s*)?(?:(\d+)\s*(?:s|sec|secs|seconds?)\b\.?\s*)?left"#,
        options: [.caseInsensitive]
    )
    private static let speedPattern = try! NSRegularExpression(pattern: #"(?:^|\s|\()(\d(?:[.,]\d{1,2})?)\s*[x×](?![a-z0-9])"#, options: [.caseInsensitive])
    private static let chapterish = try! NSRegularExpression(
        pattern: #"^(?:\S{1,2}\s+)?[^\p{L}\p{N}]*((?:chapter|ch\.?|part|book|prologue|epilogue|introduction|preface|interlude|afterword|opening credits|end credits)\b.*)$"#,
        options: [.caseInsensitive]
    )

    /// OCR can garble the last digit of "-22:09" ("22:0ął"): the tens give it to within 5s.
    private static let garbledClock = try! NSRegularExpression(pattern: #"^(\d{1,2}):([0-5])\D{1,3}$"#)

    private static let cleanClockLine = try! NSRegularExpression(pattern: #"^[-−–—]?\s*\d{1,2}:\d{2}(?::\d{2})?$"#)
    private static let clockish = try! NSRegularExpression(pattern: #"\d\s*:"#)

    /// A box that looks like a time ("22:0ął") but isn't a clean one is worth reading again up close.
    static func needsCloserLook(_ text: String) -> Bool {
        let t = text.trimmingCharacters(in: .whitespaces)
        let range = NSRange(t.startIndex..., in: t)
        return clockish.firstMatch(in: t, range: range) != nil && cleanClockLine.firstMatch(in: t, range: range) == nil
    }

    /// Boxes worth a second, close-up read: ones that look like a time but don't parse, and
    /// anything else on the row with the book's time left (on the unfolded Duo Vision read
    /// Audible's "- 22:10" as "OLZZ-", with no colon at all).
    static func boxesToReread(_ boxes: [(box: CGRect, text: String)]) -> [Int] {
        let leftRows = boxes.filter { $0.text.range(of: #"\d\s*[hms]\b.*left"#, options: [.regularExpression, .caseInsensitive]) != nil }
            .map(\.box)
        func onLeftRow(_ b: CGRect) -> Bool {
            leftRows.contains { r in
                let overlap = min(b.maxY, r.maxY) - max(b.minY, r.minY)
                return overlap >= 0.5 * min(b.height, r.height)
            }
        }
        return boxes.indices.filter { i in
            let (b, t) = boxes[i]
            if needsCloserLook(t) { return true }
            guard onLeftRow(b), !leftRows.contains(b) else { return false }
            let clean = t.trimmingCharacters(in: .whitespaces)
            return cleanClockLine.firstMatch(in: clean, range: NSRange(clean.startIndex..., in: clean)) == nil
        }
    }

    /// Text boxes (Vision's bottom-left coordinates) as lines: boxes that share a row are joined
    /// left to right with a tab between them, rows run top to bottom. Audible puts elapsed, book
    /// left and chapter left on one row, and Vision's per-box order within a row is arbitrary.
    static func lines(from boxes: [(box: CGRect, text: String)]) -> String {
        var rows: [(band: ClosedRange<CGFloat>, items: [(box: CGRect, text: String)])] = []
        for item in boxes.sorted(by: { $0.box.midY > $1.box.midY }) {
            let lo = item.box.minY, hi = item.box.maxY
            if let i = rows.indices.last {
                let band = rows[i].band
                let overlap = min(hi, band.upperBound) - max(lo, band.lowerBound)
                if overlap >= 0.5 * min(hi - lo, band.upperBound - band.lowerBound) {
                    rows[i].band = min(lo, band.lowerBound)...max(hi, band.upperBound)
                    rows[i].items.append(item)
                    continue
                }
            }
            rows.append((lo...hi, [item]))
        }
        return rows.map { $0.items.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "\t") }
            .joined(separator: "\n")
    }

    private static func group(_ match: NSTextCheckingResult, _ i: Int, in s: String) -> String? {
        let r = match.range(at: i)
        guard r.location != NSNotFound, let range = Range(r, in: s) else { return nil }
        return String(s[range])
    }

    /// The chapter part of a line, without the list icon OCR may read in front of it ("≡: Chapter 52").
    private static func chapterText(_ line: String) -> String? {
        guard let m = chapterish.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) else { return nil }
        return group(m, 1, in: line)
    }

    private static func tidy(_ text: String) -> String {
        text.replacingOccurrences(of: "—", with: "-").replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "−", with: "-")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            // Audible draws the chapter's time left as "- 22:09".
            .replacingOccurrences(of: #"(^|\s)-\s+(?=\d)"#, with: "$1-", options: .regularExpression)
    }

    /// The text is one row per line, with tabs between things that stand apart on the same row
    /// (`lines(from:)`). In Audible's wide layout (an unfolded or sideways phone) the cover's
    /// words share a row with the chapter: `"This novel leaves⇥Chapter XVI`.
    static func read(_ text: String, chapters: [Chapters.Chapter] = []) -> Reading {
        let rows = text.components(separatedBy: .newlines)
            .map { (line: tidy($0), pieces: $0.components(separatedBy: "\t").map(tidy).filter { !$0.isEmpty }) }
            .filter { !$0.line.isEmpty }
        let lines = rows.map(\.line)

        var reading = Reading()
        var clocks: [(seconds: Int, negative: Bool, line: Int)] = []
        var bookLeftLine: Int?

        for (i, line) in lines.enumerated() {
            let ns = NSRange(line.startIndex..., in: line)
            if reading.bookLeft == nil {
                for m in bookLeftPattern.matches(in: line, range: ns) {
                    let h = group(m, 1, in: line).flatMap(Int.init)
                    let min = group(m, 2, in: line).flatMap(Int.init)
                    let s = group(m, 3, in: line).flatMap(Int.init)
                    if h != nil || min != nil || s != nil {
                        reading.bookLeft = (h ?? 0) * 3600 + (min ?? 0) * 60 + (s ?? 0)
                        bookLeftLine = i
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
                if let s = clockSeconds(bare) {
                    clocks.append((s, negative, i))
                } else if negative, let m = garbledClock.firstMatch(in: bare, range: NSRange(bare.startIndex..., in: bare)),
                          let mm = group(m, 1, in: bare).flatMap(Int.init), let tens = group(m, 2, in: bare).flatMap(Int.init)
                {
                    clocks.append((mm * 60 + tens * 10 + 5, true, i))
                }
            }
        }

        if let neg = clocks.first(where: { $0.negative }) {
            reading.chapterLeft = neg.seconds
            let nearest = clocks.filter { !$0.negative }.min { abs($0.line - neg.line) < abs($1.line - neg.line) }
            if let nearest, abs(nearest.line - neg.line) <= 2 { reading.chapterElapsed = nearest.seconds }
        }
        // No readable minus sign: the times share a row with the book's time left, elapsed first.
        if reading.chapterElapsed == nil, let row = bookLeftLine {
            let plain = clocks.filter { $0.line == row && !$0.negative }
            if let first = plain.first { reading.chapterElapsed = first.seconds }
            if reading.chapterLeft == nil, plain.count >= 2 { reading.chapterLeft = plain.last!.seconds }
        }

        if !chapters.isEmpty {
            var byKey: [String: Chapters.Chapter] = [:]
            for c in chapters where byKey[Chapters.key(c.title)] == nil { byKey[Chapters.key(c.title)] = c }
            func titled(_ name: String) -> Chapters.Chapter? { chapters.first { $0.title.lowercased() == name.lowercased() } }
            func known(_ piece: String, whole: Bool) -> Chapters.Chapter? {
                // A bare number ("50") is usually the status bar's battery or a time, never trusted.
                if piece.allSatisfy({ $0.isNumber || $0 == ":" || $0 == "%" }) { return nil }
                // Part of a row has to hold a word: a lone "II" there is the pause button, not a chapter.
                let named = whole || piece.range(of: #"\p{L}{4}"#, options: .regularExpression) != nil
                let exact = named ? titled(piece) ?? titled(Chapters.name(piece)) : nil
                return exact ?? chapterText(piece).flatMap { byKey[Chapters.key($0)] }
            }
            for row in rows {
                if let hit = known(row.line, whole: true) ?? row.pieces.lazy.compactMap({ known($0, whole: false) }).first {
                    reading.chapterIndex = hit.index
                    reading.chapterTitle = hit.title
                    break
                }
            }
        }
        if reading.chapterTitle == nil {
            reading.chapterTitle = rows.lazy
                .compactMap { $0.pieces.lazy.compactMap(chapterText).first ?? chapterText($0.line) }
                .first.map { String($0.prefix(200)) }
        }
        return reading
    }

    /// The numbered chapters the screen names, as `Chapters.key` gives them ("ch:2"). Words on the
    /// cover can be among them ("Book II of the Red Rising Trilogy" is not: it has no chapter number).
    static func chapterKeys(_ text: String) -> Set<String> {
        Set(text.components(separatedBy: CharacterSet(charactersIn: "\n\t"))
            .compactMap { chapterText(tidy($0)) }.map(Chapters.key).filter { $0.hasPrefix("ch:") })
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

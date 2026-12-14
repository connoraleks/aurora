import Foundation

/// The Cover widget's words for where a reader is: the chapter they're in, how much of it is
/// left, and a fallback line for books with no chapter list. Worked out from the book's percent
/// when the widget draws, so a + tap on the widget moves the chapter line along with it.
extension WidgetSnapshot.Book {
    /// The chapter the reader is in, by percent.
    var currentChapter: WidgetSnapshot.ChapterMark? {
        guard let chapters, !chapters.isEmpty else { return nil }
        var found = chapters[0]
        for chapter in chapters {
            if chapter.start <= percent { found = chapter } else { break }
        }
        return found
    }

    /// "The Glass Road", "Chapter 7" ("7" alone reads as a page number, so it gets the word).
    var chapterTitle: String? {
        guard let title = currentChapter?.title.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
        return title.allSatisfy(\.isNumber) ? "Chapter \(title)" : title
    }

    /// "12 min left in chapter" for listening, "9 pages left in chapter" for reading. Nil when
    /// the book's length isn't known (there's nothing honest to say).
    var chapterLeft: String? {
        guard let chapter = currentChapter, chapter.end > chapter.start else { return nil }
        let share = min(1, max(0, (percent - chapter.start) / (chapter.end - chapter.start)))
        if isAudio {
            let seconds: Double?
            if let start = chapter.audioStart, let end = chapter.audioEnd, end > start {
                seconds = Double(end - start) * (1 - share)
            } else if let total = totalSeconds, total > 0 {
                seconds = (chapter.end - percent) / 100 * Double(total)
            } else {
                seconds = nil
            }
            guard let seconds else { return nil }
            return "\(Self.minutesText(seconds)) left in chapter"
        }
        guard let pages = totalPages ?? pageCount, pages > 0 else { return nil }
        let left = max(1, Int(((chapter.end - percent) / 100 * Double(pages)).rounded(.up)))
        return left == 1 ? "1 page left in chapter" : "\(left) pages left in chapter"
    }

    /// Where the reader is, in one line: "The Glass Road · 12 min left in chapter"; without a
    /// chapter list, "Page 156 of 380" or "6h 20m of 10h" (an audiobook); else nil.
    var placeLine: String? {
        if let title = chapterTitle {
            return [title, chapterLeft].compactMap { $0 }.joined(separator: " · ")
        }
        if isAudio, let total = totalSeconds, total > 0, let current = currentSeconds {
            return "\(WidgetSnapshot.duration(current)) of \(WidgetSnapshot.duration(total))"
        }
        if let page = currentPage, let total = totalPages, total > 0 {
            return "Page \(max(1, page)) of \(total)"
        }
        return nil
    }

    /// Time or pages left in the book. "28% to go" is left out: beside "Continue · 73%" it only
    /// repeats the percent, and the two round apart (72.5% read is 73% read and 28% to go).
    var leftInBook: String? {
        guard let remaining, !remaining.contains("%") else { return nil }
        return remaining
    }

    /// The small line above the title: the series ("Book 2 · The Ashfall Cycle"), else the author.
    var overline: String? {
        if let series, !series.isEmpty { return series }
        return authorLine.isEmpty ? nil : authorLine
    }

    /// "12 min", "1 hr 5 min" (at least a minute).
    static func minutesText(_ seconds: Double) -> String {
        let minutes = max(1, Int((seconds / 60).rounded()))
        if minutes < 60 { return "\(minutes) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) hr" : "\(minutes / 60) hr \(rest) min"
    }

    /// "Book 2 · The Ashfall Cycle", "Book 2.5 · …", or the series alone.
    static func seriesLine(name: String, position: Double?) -> String {
        guard let position, position > 0 else { return name }
        let number = position.rounded() == position ? String(Int(position)) : String(position)
        return "Book \(number) · \(name)"
    }
}

extension WidgetSnapshot {
    /// "M", "T", … for a "YYYY-MM-DD" day (the Cover widget's week dots).
    static func dayLetter(_ day: String) -> String {
        guard let date = Streak.dayFormatter.date(from: day) else { return "" }
        let weekday = Calendar(identifier: .gregorian).component(.weekday, from: date)
        return ["S", "M", "T", "W", "T", "F", "S"][(weekday - 1) % 7]
    }
}

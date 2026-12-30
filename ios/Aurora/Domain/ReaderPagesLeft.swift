import Foundation

/// What is left, for the line under the book reader's scrubber: the chapter in pages, since a
/// page can take any amount of time and turning one takes exactly one off, and the whole book
/// in time, since the page number above already says how many pages it has.
enum ReaderPagesLeft {
    /// Pages after the last one showing that still have some of this chapter on them.
    /// `nextChapterStart` is where the next chapter starts when the same file holds it, and
    /// `page` finds the page of a place in the file. Without them the chapter ends with its file.
    static func inChapter(lastShown: Int, pageCount: Int, nextChapterStart: Int? = nil, page: ((Int) -> Int)? = nil) -> Int {
        var lastPage = pageCount - 1
        if let nextChapterStart, nextChapterStart > 0, let page {
            // The page with this chapter's last letter: the next one may start halfway down it.
            lastPage = min(lastPage, page(nextChapterStart - 1))
        }
        return max(0, lastPage - lastShown)
    }

    /// "3 pages left in chapter · 56 min left in book".
    static func line(chapterPages: Int?, bookTime: TimeInterval?) -> String? {
        var parts: [String] = []
        switch chapterPages {
        case nil: break
        case 0?: parts.append("Last page in chapter")
        case 1?: parts.append("1 page left in chapter")
        case let pages?: parts.append("\(pages) pages left in chapter")
        }
        if let bookTime, bookTime > 0 { parts.append("\(PaceTracker.describe(bookTime)) left in book") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// "8 pages left in chapter" or "12 min left in chapter", as the file on this phone was left.
    /// Nil when it isn't known, or when progress logged another way moved the place since.
    static func inChapter(of book: LocalBook) -> String? {
        guard book.chapter != nil, book.pendingShelfPercent == nil else { return nil }
        if let time = book.chapterSecondsLeft { return "\(PaceTracker.describe(time)) left in chapter" }
        return line(chapterPages: book.chapterPagesLeft, bookTime: nil)
    }
}

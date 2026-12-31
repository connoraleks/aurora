import Foundation

/// From the text of an Audible player screenshot to a place in one of the books you're reading,
/// for a screenshot shared to Book Worms (AudibleShare) and the "Log Audible Screenshot" Shortcuts
/// action (LogAudibleScreenshotIntent). The place is
/// worked out the same way the log sheet's "Fill in from a screenshot" does it: the book's time
/// left when the audiobook's length is known, else the chapter and the time into it. Pages for
/// rings and streaks come from that place later, as for any other log.
enum AudibleLog {
    /// A book on the shelf marked reading, with what's known about its audiobook.
    struct Book: Equatable {
        var id: UUID
        var percent: Double
        /// The listener's own audiobook length, remembered from earlier logs.
        var totalSeconds: Int?
        var isAudiobook: Bool
        /// The book's chapters, already merged (`Chapters.merge`). Never lists to merge again: a
        /// chapter's audio end can't be worked out once the ones that didn't match are gone.
        var chapters: [Chapters.Chapter]
        /// The length of the narration the chapters' audio times come from.
        var audioSeconds: Int?
    }

    struct Place: Equatable {
        var percent: Double
        var positionSeconds: Int?
        var totalSeconds: Int?
        var chapter: String?
        /// How it was placed, in the words the log sheet uses for its modes.
        var byChapter: Bool
        /// How fast it was playing, when the screen said. It's saved with the log, for the
        /// listener's own pages an hour.
        var speed: Double? = nil
    }

    /// Whether the text looks like an audiobook player at all. Anything else (a screenshot of a
    /// message, a web page) is skipped without a word.
    static func isPlayer(_ r: PlayerScreenshot.Reading) -> Bool {
        if r.bookLeft != nil { return r.chapterElapsed != nil || r.chapterLeft != nil || r.chapterTitle != nil }
        return r.chapterTitle != nil && (r.chapterElapsed != nil || r.chapterLeft != nil)
    }

    /// Where the screenshot puts you in this book, or nil when it can't be placed (no length and
    /// no chapter list that names the chapter on screen).
    static func place(text: String, in book: Book) -> (reading: PlayerScreenshot.Reading, place: Place?) {
        let chapters = book.chapters
        let r = PlayerScreenshot.read(text, chapters: chapters)
        let total = book.totalSeconds ?? book.audioSeconds

        if let left = r.bookLeft, let total, total > 0 {
            let value = Int((Double(left) * (r.speed ?? 1)).rounded())
            if value <= total {
                let position = total - value
                let p = Chapters.sameAudioEdition(book: book.audioSeconds, listener: total)
                    ? Chapters.percent(fromAudio: position, total: total, chapters: chapters)
                    : Chapters.clamp(Double(position) / Double(total) * 100)
                return (r, Place(percent: p, positionSeconds: position, totalSeconds: total,
                                 chapter: Chapters.chapter(at: p, in: chapters)?.title, byChapter: false, speed: r.speed))
            }
        }
        if let index = r.chapterIndex, chapters.indices.contains(index) {
            let c = chapters[index]
            var p = c.startPercent
            let fallback = r.chapterElapsed.flatMap { e in r.chapterLeft.map { e + $0 } }
            if let e = r.chapterElapsed {
                p = Chapters.percent(in: c, time: .elapsed(e), fallbackLength: fallback)
            } else if let l = r.chapterLeft {
                p = Chapters.percent(in: c, time: .left(l), fallbackLength: fallback)
            }
            var position: Int?
            if c.audioStart != nil, let audioTotal = book.audioSeconds {
                position = Chapters.audio(fromPercent: p, total: audioTotal, chapters: chapters)
            }
            return (r, Place(percent: p, positionSeconds: position, totalSeconds: position != nil ? book.audioSeconds : nil,
                             chapter: c.title, byChapter: true, speed: r.speed))
        }
        return (r, nil)
    }

    enum Outcome: Equatable {
        /// Not an audiobook player: say nothing.
        case notPlayer
        /// A player, but none of the books you're reading could be placed from it.
        case cantPlace(chapter: String?)
        /// More than one book fits equally well.
        case unsure([UUID])
        /// Already logged there (within a tenth of a percent).
        case alreadyThere(UUID, Place)
        /// Earlier than your last log, with other books that could have been meant: not saved,
        /// so a stray screenshot can't move the wrong book back.
        case wentBack(UUID, Place)
        case log(UUID, Place)
    }

    /// Which book the screenshot belongs to, and what to do with it. Books whose chapter list
    /// names the chapter on screen come first, then audiobooks, then the one the place is a
    /// small step forward from.
    static func decide(text: String, books: [Book]) -> Outcome {
        var anyPlayer = false
        var chapterSeen: String?
        var fits: [(book: Book, place: Place, named: Bool)] = []
        for book in books {
            let (r, found) = Self.place(text: text, in: book)
            if isPlayer(r) { anyPlayer = true }
            chapterSeen = chapterSeen ?? r.chapterTitle
            if let found, isPlayer(r) || r.chapterIndex != nil {
                fits.append((book, found, r.chapterIndex != nil))
            }
        }
        guard anyPlayer || !fits.isEmpty else { return .notPlayer }
        guard !fits.isEmpty else { return .cantPlace(chapter: chapterSeen) }

        func step(_ f: (book: Book, place: Place, named: Bool)) -> Double { f.place.percent - f.book.percent }
        func forward(_ f: (book: Book, place: Place, named: Bool)) -> Bool { step(f) >= -1 && step(f) <= 25 }
        let ranked = fits.sorted { a, b in
            if a.named != b.named { return a.named }
            if a.book.isAudiobook != b.book.isAudiobook { return a.book.isAudiobook }
            if forward(a) != forward(b) { return forward(a) }
            return abs(step(a)) < abs(step(b))
        }
        let best = ranked[0]
        if ranked.count > 1 {
            let next = ranked[1]
            if next.named == best.named, next.book.isAudiobook == best.book.isAudiobook,
               forward(next) == forward(best), abs(abs(step(next)) - abs(step(best))) < 2
            {
                return .unsure(ranked.prefix { $0.named == best.named && $0.book.isAudiobook == best.book.isAudiobook }.map(\.book.id))
            }
        }
        let delta = step(best)
        if abs(delta) < 0.1 { return .alreadyThere(best.book.id, best.place) }
        if delta < -1 && fits.count > 1 { return .wentBack(best.book.id, best.place) }
        return .log(best.book.id, best.place)
    }

    /// The line the notification shows, like "Chapter 52 · 75%". Percent rounds down, as everywhere.
    static func summary(_ place: Place) -> String {
        let percent = Percent.text(place.percent)
        guard let chapter = place.chapter, !chapter.isEmpty else { return percent }
        return "\(chapter) · \(percent)"
    }
}

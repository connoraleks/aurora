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
        var title: String
        var authors: [String]
        /// "Book 6 · Dungeon Crawler Carl", or the series' name.
        var series: String? = nil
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

    struct Place: Codable, Equatable {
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

    /// A book the screenshot may belong to, and where it would put you in it.
    struct Choice: Codable, Equatable {
        var id: UUID
        var place: Place
    }

    enum Outcome: Equatable {
        /// Not an audiobook player: say nothing.
        case notPlayer
        /// A player, but none of the books you're reading could be placed from it.
        case cantPlace(chapter: String?)
        /// Not sure which book it is: ask, likeliest first.
        case which([Choice])
        /// Already logged there (within a tenth of a percent).
        case alreadyThere(UUID, Place)
        /// Earlier than your last log: ask before moving back, which may be a stray screenshot or
        /// a chapter you want to hear again.
        case wentBack(UUID, Place)
        case log(UUID, Place)
    }

    /// Which book the screenshot belongs to, and what to do with it (Connor, 2027-01-02: save when
    /// sure, with an Undo; ask when not). Sure means its numbers fit exactly one book you're
    /// reading, or else it names exactly one. A chapter's name never decides: most audiobooks
    /// have a "Chapter 2".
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

        let byNumbers = fits.filter { numbers(text, in: $0.book) == .fit }
        if byNumbers.count == 1 { return settle(byNumbers[0].place, in: byNumbers[0].book) }
        let byTitle = (byNumbers.isEmpty ? fits : byNumbers).filter {
            TitleOnScreen.names(title: $0.book.title, authors: $0.book.authors, series: $0.book.series, in: text)
        }
        if byTitle.count == 1 { return settle(byTitle[0].place, in: byTitle[0].book) }
        // The only book you're reading, with nothing on the screen that says it's another.
        if books.count == 1, let only = fits.first, only.book.isAudiobook, numbers(text, in: only.book) == .unknown {
            return settle(only.place, in: only.book)
        }

        func step(_ f: (book: Book, place: Place, named: Bool)) -> Double { f.place.percent - f.book.percent }
        func forward(_ f: (book: Book, place: Place, named: Bool)) -> Bool { step(f) >= -1 && step(f) <= 25 }
        func likely(_ f: (book: Book, place: Place, named: Bool)) -> Bool {
            byNumbers.contains { $0.book.id == f.book.id } || byTitle.contains { $0.book.id == f.book.id }
        }
        let ranked = fits.sorted { a, b in
            if likely(a) != likely(b) { return likely(a) }
            if a.named != b.named { return a.named }
            if a.book.isAudiobook != b.book.isAudiobook { return a.book.isAudiobook }
            if forward(a) != forward(b) { return forward(a) }
            return abs(step(a)) < abs(step(b))
        }
        return .which(ranked.map { Choice(id: $0.book.id, place: $0.place) })
    }

    /// What to do with a place once its book is known, found or picked from "Which book?".
    static func settle(_ place: Place, in book: Book) -> Outcome {
        let step = place.percent - book.percent
        if abs(step) < 0.1 { return .alreadyThere(book.id, place) }
        return step < -1 ? .wentBack(book.id, place) : .log(book.id, place)
    }

    // MARK: - The numbers

    enum Numbers: Equatable { case fit, dontFit, unknown }

    /// Whether the screen's times belong to this book. Time played plus time left is the chapter's
    /// length, and the book's time left says how far from the end the chapter is. Together with
    /// the chapter's number that is as good as a fingerprint: over 787 audiobooks (2027-01-02), a
    /// chapter fits another given book about once in 10,000. `unknown` when the screen doesn't
    /// show all three times or the book's chapters have none.
    static func numbers(_ text: String, in book: Book) -> Numbers {
        let r = PlayerScreenshot.read(text, chapters: book.chapters)
        guard let played = r.chapterElapsed, let left = r.chapterLeft, let bookLeft = r.bookLeft,
              let total = book.audioSeconds, book.chapters.contains(where: { $0.audioStart != nil && $0.audioEnd != nil })
        else { return .unknown }
        let keys = PlayerScreenshot.chapterKeys(text)
        let speed = r.speed ?? 1
        let fits = book.chapters.contains { c in
            guard let start = c.audioStart, let end = c.audioEnd else { return false }
            // The name is left out of it when the screen shows none we can read, or one in words.
            guard keys.isEmpty || keys.contains(Chapters.key(c.title)) else { return false }
            return abs(end - start - played - left) <= 3
                // Shown to the minute, and divided by the speed (the chapter's own times aren't).
                && abs(Double(total - start - played) - Double(bookLeft) * speed) <= 120 * max(1, speed)
        }
        if fits { return .fit }
        // When the ebook's list names chapters otherwise than the audiobook, some have no times,
        // and the chapter on screen may be one of those.
        let knowsIt = book.chapters.contains { $0.audioStart != nil && keys.contains(Chapters.key($0.title)) }
        return knowsIt || book.chapters.allSatisfy({ $0.audioStart != nil }) ? .dontFit : .unknown
    }

    /// The line the notification shows, like "Chapter 52 · 75%". Percent rounds down, as everywhere.
    static func summary(_ place: Place) -> String {
        let percent = Percent.text(place.percent)
        guard let chapter = place.chapter, !chapter.isEmpty else { return percent }
        return "\(chapter) · \(percent)"
    }
}

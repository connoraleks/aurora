import Foundation

/// Sharing a screenshot of Audible's player to Book Worms (the share extension, AuroraShare):
/// which book it belongs to and where, worked out from the widget snapshot the app keeps in the
/// App Group (the books you're reading, with their chapters), so it needs no network until the
/// save. The save itself is a widget-style log (`WidgetLog`) that `WidgetActions.flush` sends.
/// Placing follows `AudibleLog`, the same rules the "Log Audible Screenshot" Shortcuts action uses.
enum AudibleShare {
    /// What the share sheet shows when it's done.
    struct Result: Equatable {
        enum Kind: Equatable {
            /// Saved, or waiting on this phone for the app (see `waiting`).
            case saved
            /// Nothing new: you're already there, kept your place, or took a log back.
            case alreadyThere
            /// Not saved: the message says why.
            case problem
        }

        var kind: Kind
        var title: String
        var message: String
        /// The shelf entry the screenshot was placed in, for its cover.
        var entryId: UUID?
    }

    /// What to do with the screenshot's text: a log to save, a question, or a result to show
    /// straight away.
    enum Plan: Equatable {
        case show(Result)
        /// "Which book?", likeliest first.
        case which([AudibleLog.Choice])
        /// Earlier than your place: "Move back" or keep it.
        case earlier(entryId: UUID, place: AudibleLog.Place)
        case log(entryId: UUID, place: AudibleLog.Place)
    }

    static func plan(text: String, snapshot: WidgetSnapshot?) -> Plan {
        guard AudibleLog.isPlayer(PlayerScreenshot.read(text)) else {
            return .show(.init(kind: .problem, title: "That isn't Audible's player",
                               message: "Share a screenshot of the player, the screen with the chapter and time left."))
        }
        guard let snapshot else {
            return .show(.init(kind: .problem, title: "Open Book Worms first",
                               message: "Sign in and open Book Worms once, so it knows which books you're reading."))
        }
        guard !snapshot.reading.isEmpty else {
            return .show(.init(kind: .problem, title: "Nothing to log it to",
                               message: "Mark the audiobook as reading in Book Worms first."))
        }
        let books = snapshot.reading.map(AudibleLog.Book.init(snapshot:))
        return plan(AudibleLog.decide(text: text, books: books), snapshot: snapshot)
    }

    /// The same for a book tapped under "Which book?".
    static func picked(_ choice: AudibleLog.Choice, snapshot: WidgetSnapshot) -> Plan {
        guard let book = snapshot.reading.first(where: { $0.id == choice.id }) else { return .show(gone) }
        return plan(AudibleLog.settle(choice.place, in: AudibleLog.Book(snapshot: book)), snapshot: snapshot)
    }

    private static func plan(_ outcome: AudibleLog.Outcome, snapshot: WidgetSnapshot) -> Plan {
        switch outcome {
        case .notPlayer:
            return .show(.init(kind: .problem, title: "That isn't Audible's player",
                               message: "Share a screenshot of the player, the screen with the chapter and time left."))
        case .cantPlace(let chapter):
            let found = chapter.map { "Found \"\($0)\", but " } ?? "Found Audible's player, but "
            return .show(.init(kind: .problem, title: "Couldn't place that screenshot",
                               message: found + "not where it is in your book. Log the audiobook once in Book Worms with its length, then try again."))
        case .which(let choices):
            return .which(choices)
        case .alreadyThere(let id, let place):
            return .show(.init(kind: .alreadyThere, title: snapshot.reading.first { $0.id == id }?.title ?? "Book Worms",
                               message: "Already saved at \(AudibleLog.summary(place)).", entryId: id))
        case .wentBack(let id, let place):
            return .earlier(entryId: id, place: place)
        case .log(let id, let place):
            return .log(entryId: id, place: place)
        }
    }

    // MARK: - Words

    static let gone = Result(kind: .problem, title: "Couldn't save your place", message: "Open Book Worms and try again.")

    /// "This is Chapter 2 · 15%. You're at 33%."
    static func earlier(_ place: AudibleLog.Place, at percent: Double) -> String {
        "This is \(AudibleLog.summary(place)). You're at \(Percent.text(percent))."
    }

    static let whichBook = "Which book?"
    static let noneOfThese = "None of these"
    static let undo = "Undo"
    static let moveBack = "Move back"

    static func keep(_ percent: Double) -> String { "Keep \(Percent.text(percent))" }

    static func kept(title: String, percent: Double, entryId: UUID) -> Result {
        .init(kind: .alreadyThere, title: title, message: "Kept your place at \(Percent.text(percent)).", entryId: entryId)
    }

    static func undone(title: String, percent: Double, entryId: UUID) -> Result {
        .init(kind: .alreadyThere, title: title, message: "Undone. You're at \(Percent.text(percent)).", entryId: entryId)
    }

    /// The result once the log was handed to `WidgetActions.flush`: saved, or still waiting on
    /// this phone (offline, or Book Worms' sign-in couldn't be reached).
    static func saved(_ place: AudibleLog.Place, title: String, entryId: UUID, waiting: Bool) -> Result {
        let summary = AudibleLog.summary(place)
        return .init(kind: .saved, title: title,
                     message: waiting
                         ? "Saved on this phone: \(summary). It reaches your account next time you're online and open Book Worms."
                         : "Saved your place: \(summary)",
                     entryId: entryId)
    }

    /// Moves the book in the snapshot to the screenshot's place (so widgets show it at once) and
    /// returns the log to save, remembering what it replaced so it can be undone. Nil when the book isn't in the snapshot.
    static func apply(_ place: AudibleLog.Place, to entryId: UUID, in snapshot: inout WidgetSnapshot,
                      now: Date = Date(), calendar: Calendar = .current) -> WidgetLog? {
        // Whole seconds: the log is found on the server again by its book and this time.
        let now = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        guard let index = snapshot.reading.firstIndex(where: { $0.id == entryId }) else { return nil }
        let before = snapshot.reading[index]
        let logId = UUID()
        let undo = WidgetSnapshot.LastLog(
            logId: logId, entryId: entryId, text: "Logged \(Percent.text(place.percent))", at: now, eventId: nil,
            before: before, beforeIndex: index, beforeStreak: snapshot.streak, beforeRings: snapshot.rings,
            beforeDays: snapshot.days
        )
        var book = before
        book.percent = place.percent
        book.remaining = nil
        book.finishText = nil
        snapshot.reading.remove(at: index)
        // The book you just logged becomes the current one, as after a widget tap.
        snapshot.reading.insert(book, at: 0)
        let moved = place.percent - before.percent
        if moved > 0 {
            // Listening counts as the share of the book heard times its page count.
            let listened = before.pages(forPercent: moved)
            let total = place.totalSeconds ?? before.totalSeconds ?? 0
            let minutes = total > 0 ? Int((moved / 100 * Double(total) / 60).rounded()) : 0
            WidgetActions.markReadToday(&snapshot, effort: listened, minutes: minutes, now: now, calendar: calendar)
            if total > 0 {
                WidgetActions.addToToday(&snapshot, step: .init(kind: .minutes, amount: minutes), listenedPages: listened, now: now)
            } else {
                WidgetActions.addToToday(&snapshot, step: .init(kind: .percent, amount: 0), listenedPages: listened, now: now)
            }
        }
        snapshot.updatedAt = now
        snapshot.lastLog = undo
        return WidgetLog(id: logId, shelfEntryId: entryId, format: "audiobook", percent: place.percent, page: nil,
                         positionSeconds: place.positionSeconds, createdAt: now, chapterLabel: place.chapter, speed: place.speed)
    }
}

extension AudibleLog.Book {
    /// A book from the widget snapshot. Its marks are the merged chapters, audio ends included, so
    /// they are taken as they are. Merging them again would stretch the last chapter that has an
    /// audio time to the end of the book (Stoner's Dedication, which put every screenshot at 2%).
    init(snapshot book: WidgetSnapshot.Book) {
        self.init(id: book.id, title: book.title, authors: book.authors, series: book.series, percent: book.percent, totalSeconds: book.totalSeconds, isAudiobook: book.isAudio,
                  chapters: (book.chapters ?? []).enumerated().map { i, mark in
                      Chapters.Chapter(index: i, title: mark.title, startPercent: mark.start, endPercent: mark.end,
                                       audioStart: mark.audioStart, audioEnd: mark.audioEnd)
                  },
                  audioSeconds: book.audioSeconds)
    }
}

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
            /// Nothing new: you're already there.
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

    /// What to do with the screenshot's text: a log to save, or a result to show straight away.
    enum Plan: Equatable {
        case show(Result)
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
        func title(_ id: UUID) -> String { snapshot.reading.first { $0.id == id }?.title ?? "Book Worms" }
        switch AudibleLog.decide(text: text, books: books) {
        case .notPlayer:
            return .show(.init(kind: .problem, title: "That isn't Audible's player",
                               message: "Share a screenshot of the player, the screen with the chapter and time left."))
        case .cantPlace(let chapter):
            let found = chapter.map { "Found \"\($0)\", but " } ?? "Found Audible's player, but "
            return .show(.init(kind: .problem, title: "Couldn't place that screenshot",
                               message: found + "not where it is in your book. Log the audiobook once in Book Worms with its length, then try again."))
        case .unsure:
            return .show(.init(kind: .problem, title: "Which book was that?",
                               message: "That screenshot fits more than one book you're reading. Log it from the book in Book Worms."))
        case .alreadyThere(let id, let place):
            return .show(.init(kind: .alreadyThere, title: title(id),
                               message: "Already saved at \(AudibleLog.summary(place)).", entryId: id))
        case .wentBack(let id, let place):
            return .show(.init(kind: .problem, title: title(id),
                               message: "That's earlier than your last log (\(AudibleLog.summary(place))). Open the book in Book Worms to move back.",
                               entryId: id))
        case .log(let id, let place):
            return .log(entryId: id, place: place)
        }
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
    /// returns the log to save. Nil when the book isn't in the snapshot.
    static func apply(_ place: AudibleLog.Place, to entryId: UUID, in snapshot: inout WidgetSnapshot,
                      now: Date = Date(), calendar: Calendar = .current) -> WidgetLog? {
        // Whole seconds: the log is found on the server again by its book and this time.
        let now = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        guard let index = snapshot.reading.firstIndex(where: { $0.id == entryId }) else { return nil }
        let before = snapshot.reading[index]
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
        return WidgetLog(id: UUID(), shelfEntryId: entryId, format: "audiobook", percent: place.percent, page: nil,
                         positionSeconds: place.positionSeconds, createdAt: now, chapterLabel: place.chapter, speed: place.speed)
    }
}

extension AudibleLog.Book {
    /// A book from the widget snapshot, with its chapter list rebuilt from the snapshot's marks.
    init(snapshot book: WidgetSnapshot.Book) {
        self.init(id: book.id, percent: book.percent, totalSeconds: book.totalSeconds, isAudiobook: book.isAudio,
                  lists: Chapters.Lists(marks: book.chapters ?? [], audioSeconds: book.audioSeconds))
    }
}

extension Chapters.Lists {
    /// The lists a snapshot's chapter marks were merged from: every mark as a text chapter, and
    /// the ones with audio times as audio chapters. `Chapters.merge` gives the marks back.
    init(marks: [WidgetSnapshot.ChapterMark], audioSeconds: Int?) {
        self.init(
            text: marks.map { .init(title: $0.title, startPercent: $0.start) },
            audio: audioSeconds == nil ? [] : marks.compactMap { m in m.audioStart.map { .init(title: m.title, startSeconds: $0) } },
            audioSeconds: audioSeconds
        )
    }
}

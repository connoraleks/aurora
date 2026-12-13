import Foundation

/// What the app hands its widgets: a small, self-contained picture of the reader's shelf and
/// stats, written to the shared App Group after every sync. The widgets only read this file,
/// so they never sign in or touch the network. Compiled into both the app and the widget extension.
struct WidgetSnapshot: Codable, Equatable {
    struct Book: Codable, Equatable, Identifiable {
        /// The Aurora shelf entry id.
        let id: UUID
        let bookId: UUID
        let title: String
        let authors: [String]
        /// 0–100.
        var percent: Double
        /// "4h 30m left", "120 pages left" (from the stats API).
        var remaining: String?
        /// "Done by Saturday at your pace".
        var finishText: String?
        /// File name inside the App Group's covers folder.
        let coverFile: String?
        /// "physical", "ebook", "audiobook" or "comic" (nil in snapshots from older builds).
        var format: String? = nil
        /// The reader's copy: pages, or audiobook length in seconds (for the widget's log buttons).
        var totalPages: Int? = nil
        var totalSeconds: Int? = nil
        /// The cover's average colour, "#RRGGBB" (for spines and glows).
        var tint: String? = nil

        var authorLine: String { authors.joined(separator: ", ") }

        /// The page the reader is on, from their percent and the copy's length.
        var currentPage: Int? { totalPages.map { Int((percent / 100 * Double($0)).rounded()) } }
        var currentSeconds: Int? { totalSeconds.map { Int((percent / 100 * Double($0)).rounded()) } }
        var isAudio: Bool { format == "audiobook" }
    }

    /// One of the three daily rings ("today" in pages, "week" in days, "streak" in days).
    struct Ring: Codable, Equatable {
        let key: String
        let label: String
        var value: Int
        let target: Int
        let caption: String

        var fraction: Double { target > 0 ? min(1, max(0, Double(value) / Double(target))) : 0 }
        var closed: Bool { value >= target }
    }

    /// The last log made from a widget, so the widget can say "Logged 10 pages · Undo" and put
    /// things back.
    struct LastLog: Codable, Equatable {
        let logId: UUID
        let entryId: UUID
        /// "Logged 10 pages".
        let text: String
        let at: Date
        /// The saved `progress_events` row, once it reached the server.
        var eventId: Int?
        let before: Book
        let beforeIndex: Int
        let beforeStreak: Streak?
        let beforeRings: [Ring]?
    }

    /// A book finished this year, for the bookshelf.
    struct Spine: Codable, Equatable {
        let title: String
        /// "#RRGGBB".
        let tint: String?
    }

    struct Goal: Codable, Equatable {
        let year: Int
        let target: Int
        let finished: Int
        /// "2 books ahead of schedule".
        let paceText: String
    }

    struct Streak: Codable, Equatable {
        /// Current streak as of `day`.
        let current: Int
        /// True when `current` doesn't count `day` yet (nothing logged that day).
        let atRisk: Bool
        /// The reader's YYYY-MM-DD when the stats were computed.
        let day: String

        /// The streak as it stands on `date`: it survives into the next day (at risk), and
        /// breaks once a whole day passes with nothing logged.
        func value(on date: Date, calendar: Calendar = .current) -> (current: Int, atRisk: Bool) {
            guard let then = Streak.dayFormatter.date(from: day) else { return (current, atRisk) }
            let start = calendar.startOfDay(for: then)
            let now = calendar.startOfDay(for: date)
            let days = calendar.dateComponents([.day], from: start, to: now).day ?? 0
            switch days {
            case ...0: return (current, atRisk)
            case 1: return atRisk ? (0, false) : (current, current > 0)
            default: return (0, false)
            }
        }

        static let dayFormatter: DateFormatter = {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.calendar = Calendar(identifier: .gregorian)
            f.timeZone = .current
            f.dateFormat = "yyyy-MM-dd"
            return f
        }()
    }

    /// Books being read, the most recently opened first.
    var reading: [Book]
    var goal: Goal?
    var streak: Streak?
    var updatedAt: Date
    /// Today, this week and streak, as on the Stats page (nil in snapshots from older builds).
    var rings: [Ring]? = nil
    /// Books finished this year, oldest first.
    var finished: [Spine]? = nil
    var lastLog: LastLog? = nil

    static let empty = WidgetSnapshot(reading: [], goal: nil, streak: nil, updatedAt: .distantPast)

    func ring(_ key: String) -> Ring? { rings?.first { $0.key == key } }

    func book(id: UUID?) -> Book? {
        guard let id else { return reading.first }
        return reading.first { $0.id == id } ?? reading.first
    }
}

/// Links the widgets open. The app routes them in `DeepLinks`.
enum AuroraLink {
    static func book(_ bookId: UUID) -> URL { URL(string: "aurora://book/\(bookId.uuidString.lowercased())")! }
    static let stats = URL(string: "aurora://stats")!
    static let home = URL(string: "aurora://home")!
}

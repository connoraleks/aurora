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
        let percent: Double
        /// "4h 30m left", "120 pages left" (from the stats API).
        let remaining: String?
        /// "Done by Saturday at your pace".
        let finishText: String?
        /// File name inside the App Group's covers folder.
        let coverFile: String?

        var authorLine: String { authors.joined(separator: ", ") }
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

    static let empty = WidgetSnapshot(reading: [], goal: nil, streak: nil, updatedAt: .distantPast)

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

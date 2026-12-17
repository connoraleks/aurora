import Foundation

/// The monthly wrap: a month of reading as a picture to share, where the reader picks which
/// numbers go on it. The website works out each month's numbers and draws the picture
/// (GET /api/v1/month-wrap, then POST /api/v1/share-card with kind "month"), so the app only
/// holds the choices and their rules. Mirrors src/domain/month-wrap.ts.
enum MonthWrap {
    /// The numbers a wrap can show, in the order they are offered and drawn.
    enum Stat: String, CaseIterable, Identifiable {
        case books
        case pages
        case hours
        case days
        case streak
        case bestDay = "best_day"
        case topRated = "top_rated"

        var id: String { rawValue }

        var name: String {
            switch self {
            case .books: "Books finished"
            case .pages: "Pages read"
            case .hours: "Time listened"
            case .days: "Days read"
            case .streak: "Longest streak"
            case .bestDay: "Biggest day"
            case .topRated: "Top rated book"
            }
        }
    }

    /// How many numbers a picture holds.
    static let max = 4
    /// Days into a new month that the picker still opens on the month before.
    static let firstWeek = 7

    /// One number a month has, with what it would say: "4 books finished".
    struct Line: Identifiable, Equatable {
        let stat: Stat
        let text: String
        var id: String { stat.rawValue }
    }

    /// One month in the list a reader picks from. Newest first, empty months left out.
    struct Month: Decodable, Identifiable, Equatable {
        /// YYYY-MM
        let month: String
        /// "November 2026"
        let title: String
        let stats: [Line]
        /// True when the month has covers to show.
        let hasCovers: Bool

        var id: String { month }
        var available: [Stat] { stats.map(\.stat) }

        init(month: String, title: String, stats: [Line], hasCovers: Bool) {
            self.month = month
            self.title = title
            self.stats = stats
            self.hasCovers = hasCovers
        }

        private enum CodingKeys: String, CodingKey { case month, title, stats, hasCovers }
        private struct RawLine: Decodable {
            let stat: String
            let text: String
        }

        /// A number this version doesn't know (added on the website later) is left out, not an error.
        init(from decoder: Decoder) throws {
            let box = try decoder.container(keyedBy: CodingKeys.self)
            month = try box.decode(String.self, forKey: .month)
            title = try box.decode(String.self, forKey: .title)
            hasCovers = (try? box.decode(Bool.self, forKey: .hasCovers)) ?? false
            stats = try box.decode([RawLine].self, forKey: .stats).compactMap { raw in
                Stat(rawValue: raw.stat).map { Line(stat: $0, text: raw.text) }
            }
        }
    }

    /// The month before the one `today` (YYYY-MM-DD) is in, as YYYY-MM.
    static func monthBefore(_ today: String) -> String? {
        let parts = today.split(separator: "-").compactMap { Int($0) }
        guard parts.count >= 2, (1...12).contains(parts[1]) else { return nil }
        let (year, month) = parts[1] == 1 ? (parts[0] - 1, 12) : (parts[0], parts[1] - 1)
        return String(format: "%04d-%02d", year, month)
    }

    /// The month a reader most likely wants: in a month's first week, the month just ended
    /// (when it has anything); otherwise the newest month with anything in it.
    static func defaultMonth(_ months: [String], today: String) -> String? {
        let day = Int(today.split(separator: "-").last ?? "") ?? 31
        if day <= firstWeek, let last = monthBefore(today), months.contains(last) { return last }
        return months.first
    }

    /// The numbers a month's picture starts with: the first few it has.
    static func defaultPicks(_ available: [Stat]) -> [Stat] {
        Array(available.prefix(max))
    }

    /// Ticking a number on or off. A full picture takes no more, and the last number can't be
    /// taken off. Kept in the usual order.
    static func toggle(_ picked: [Stat], _ stat: Stat) -> [Stat] {
        if picked.contains(stat) { return picked.count > 1 ? picked.filter { $0 != stat } : picked }
        if picked.count >= max { return picked }
        return Stat.allCases.filter { $0 == stat || picked.contains($0) }
    }

    /// Whether a number's switch can be changed right now.
    static func canToggle(_ picked: [Stat], _ stat: Stat) -> Bool {
        picked.contains(stat) ? picked.count > 1 : picked.count < max
    }

    /// Today as YYYY-MM-DD in the device's time zone, the zone the website is asked to count days in.
    static func today(_ now: Date = Date(), calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 1, parts.day ?? 1)
    }
}

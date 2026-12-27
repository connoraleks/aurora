import Foundation

/// Calendar days ("2026-12-24") and the words for them. The website's is `src/domain/days.ts`.
enum DateFormatting {
    /// YYYY-MM-DD, parsed as midnight UTC. Format the result in UTC (`text(day:_:)`, `monthDay`),
    /// never in the device zone, or the day shifts back one west of Greenwich.
    static let day: DateFormatter = keyFormatter(TimeZone(identifier: "UTC")!)

    /// YYYY-MM-DD in the phone's own zone: what a date picker shows, and what today is.
    static let localDay: DateFormatter = keyFormatter(.autoupdatingCurrent)

    /// Today as YYYY-MM-DD in the phone's own zone.
    static func today(_ now: Date = Date()) -> String { localDay.string(from: now) }

    private static func keyFormatter(_ zone: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = zone
        f.dateFormat = "yyyy-MM-dd"
        return f
    }

    /// A moment in a zone, in US English: `text(start, "EEE, MMM d, h:mm a")`.
    static func text(_ date: Date, _ format: String, zone: TimeZone = .current) -> String {
        let key = "\(format)|\(zone.identifier)" as NSString
        if let kept = formatters.object(forKey: key) { return kept.string(from: date) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.timeZone = zone
        f.dateFormat = format
        formatters.setObject(f, forKey: key)
        return f.string(from: date)
    }

    /// Making one takes long enough to show in a list.
    private static let formatters = NSCache<NSString, DateFormatter>()

    /// A YYYY-MM-DD day in US English, or nil when it isn't one: `text(day: finishBy, "MMMM d")`.
    static func text(day: String, _ format: String) -> String? {
        DateFormatting.day.date(from: String(day.prefix(10))).map { text($0, format, zone: .gmt) }
    }

    /// "Jan 14" for a YYYY-MM-DD day.
    static func monthDay(_ day: String) -> String? { text(day: day, "MMM d") }

    /// "Thursday", for the streak line and VoiceOver.
    static func weekdayName(_ day: String) -> String { text(day: day, "EEEE") ?? day }

    /// "T"
    static func weekdayLetter(_ day: String) -> String { text(day: day, "EEEEE") ?? "" }

    /// "40 pages · 1h 5m listened", mirroring `describeAmount`.
    static func amount(pages: Int, seconds: Int) -> String {
        var parts: [String] = []
        if pages > 0 { parts.append(Words.counted(pages, "page")) }
        if seconds > 0 { parts.append("\(hours(seconds)) listened") }
        return parts.isEmpty ? "Nothing logged" : parts.joined(separator: " · ")
    }

    /// "12h", "3h 20m", "45m", mirroring `formatHours`.
    static func hours(_ seconds: Int) -> String {
        let m = Int((Double(seconds) / 60).rounded())
        if m < 60 { return "\(m)m" }
        let h = m / 60
        let rest = m % 60
        return h >= 10 || rest == 0 ? "\(h)h" : "\(h)h \(rest)m"
    }
}

/// Postgres timestamps ("2026-12-10T02:44:05.123456+00:00") to dates and back.
enum Timestamp {
    private static let withFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let plain: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Reads a time whatever its fraction of a second (none, ".5", ".123456"), to the millisecond.
    static func date(_ string: String) -> Date? {
        guard let dot = string.firstIndex(of: ".") else { return plain.date(from: string) }
        let afterDot = string.index(after: dot)
        let zone = string[afterDot...].firstIndex { !$0.isNumber } ?? string.endIndex
        let digits = string[afterDot ..< zone]
        let millis = String((digits + "000").prefix(3))
        return withFraction.date(from: String(string[..<dot]) + "." + millis + String(string[zone...]))
    }

    static func string(_ date: Date) -> String { withFraction.string(from: date) }

    /// "Dec 9"
    static func short(_ string: String) -> String {
        guard let d = date(string) else { return "" }
        return d.formatted(.dateTime.month(.abbreviated).day())
    }

    /// "Dec 9, 7:30 PM"
    static func dayTime(_ string: String) -> String {
        guard let d = date(string) else { return "" }
        return d.formatted(.dateTime.month(.abbreviated).day().hour().minute())
    }
}

import Foundation

/// Comics: kinds and issue-number labels. Mirrors src/domain/comics.ts.
enum ComicKind: String, Codable, CaseIterable, Identifiable, Hashable {
    case issue
    case collected
    case graphicNovel = "graphic_novel"
    case manga

    var id: String { rawValue }

    var label: String {
        switch self {
        case .issue: "Single issue"
        case .collected: "Collected edition"
        case .graphicNovel: "Graphic novel"
        case .manga: "Manga volume"
        }
    }

    /// "#12", "Vol. 3", "TPB" or "GN": the small label on a comic's cover.
    func coverLabel(number: String?) -> String {
        let n = number?.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        switch self {
        case .issue: return n.map { "#\($0)" } ?? "Issue"
        case .collected: return n.map { "Vol. \($0)" } ?? "TPB"
        case .manga: return n.map { "Vol. \($0)" } ?? "Manga"
        case .graphicNovel: return "GN"
        }
    }
}

enum Comics {
    /// Where an issue sorts in its series: "12" → 12, "1.5" → 1.5, "Annual 1" → nil.
    static func position(_ number: String?) -> Double? {
        guard let number else { return nil }
        let trimmed = number.trimmingCharacters(in: .whitespaces)
        let digits = trimmed.hasPrefix("#") ? String(trimmed.dropFirst()) : trimmed
        guard let match = digits.firstMatch(of: /^(\d{1,4}(?:\.\d{1,2})?)/) else { return nil }
        return Double(match.1)
    }
}

/// A Metron series as comic search shows it.
struct ComicSeries: Codable, Hashable, Identifiable {
    let metronSeriesId: String
    let name: String
    let publisher: String?
    let yearBegan: Int?
    let yearEnd: Int?
    let issueCount: Int?
    let kind: ComicKind
    let seriesType: String?

    var id: String { metronSeriesId }

    var facts: String {
        var parts: [String] = []
        if let publisher { parts.append(publisher) }
        if let yearBegan { parts.append(yearEnd.map { "\(yearBegan)–\($0)" } ?? "\(yearBegan)–") }
        if let issueCount { parts.append("\(issueCount) \(kind == .issue ? "issue" : "volume")\(issueCount == 1 ? "" : "s")") }
        if let seriesType { parts.append(seriesType) }
        return parts.joined(separator: " · ")
    }

    /// "issues" or "volumes", for the whole-series card.
    var unitPlural: String { kind == .issue ? "issues" : "volumes" }
}

/// A trade's single issues, and how many of them the reader has read (CollectsProgress on
/// the website).
struct CollectsProgress: Codable, Hashable {
    let label: String
    let total: Int
    let read: Int
    /// The trade's issue at the Grand Comics Database when the list came from there (for the
    /// credit link). Nil for lists from Metron.
    var gcdId: String? = nil

    /// The Grand Comics Database's page for the trade. Mirrors gcdIssueUrl in src/domain/gcd.ts.
    var gcdURL: URL? {
        guard let gcdId, !gcdId.isEmpty, gcdId.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return URL(string: "https://www.comics.org/issue/\(gcdId)/")
    }

    /// "You've read all 5 of these as single issues." Nil when none are read. Mirrors
    /// collectsReadLine in src/domain/comics.ts.
    var readLine: String? {
        guard read > 0, total > 0 else { return nil }
        if read >= total { return total == 1 ? "You've read this one as a single issue." : "You've read all \(total) of these as single issues." }
        return "You've read \(read) of these \(total) as single issues."
    }

    /// Said right after adding a trade whose issues were already read, so it isn't logged
    /// twice without noticing. Nil when none were.
    var addedNotice: String? {
        guard read > 0, total > 0 else { return nil }
        if read >= total { return "Added. You'd already read all \(total) issues it collects." }
        return "Added. You'd already read \(read) of the \(total) issues it collects."
    }
}

enum ComicTrades {
    /// "Your World War Hulk HC already has 5 of these." from a series page's issues and the
    /// trades on the shelf that collect them (Metron id → trade title). Mirrors tradeNote on
    /// the website.
    static func note(issues: [ComicIssue], inTrades: [String: String]) -> String? {
        let covered = issues.filter { inTrades[$0.metronId] != nil }
        guard !covered.isEmpty else { return nil }
        let titles = Set(covered.compactMap { inTrades[$0.metronId] })
        if titles.count > 1 { return "Trades in your library already have \(covered.count) of these." }
        return "Your \(titles.first ?? "trade") already has \(covered.count) of these."
    }
}

/// What adding a whole series does: mark its issues read, or put them on Want to read.
/// Mirrors SERIES_ADD_STATUSES in src/domain/comics.ts.
enum SeriesAddStatus: String {
    case finished
    case wantToRead = "want_to_read"

    /// The sentence a reader sees after adding a series (seriesAddedMessage on the website).
    func message(added: Int, kind: ComicKind) -> String {
        let noun = kind == .issue ? (added == 1 ? "issue" : "issues") : (added == 1 ? "volume" : "volumes")
        if added == 0 {
            return self == .finished ? "You'd already read all of these." : "These are all in your library already."
        }
        return self == .finished ? "Marked \(added) \(noun) read." : "Added \(added) \(noun) to Want to read."
    }
}

/// One issue (or collected volume) from Metron, ready to add like a book.
struct ComicIssue: Codable, Hashable, Identifiable {
    let metronId: String
    let metronSeriesId: String
    let seriesName: String
    let number: String
    let position: Double?
    let title: String
    let coverUrl: String?
    let publishedYear: Int?
    let storeDate: String?
    let kind: ComicKind

    var id: String { metronId }
}

/// A comic file name read into parts: "Absolute Martian Manhunter v02 - The Agency (2026)
/// (digital) (Son of Ultron-Empire).cbz" → series, volume 2, "The Agency", 2026. Drops the
/// extension, underscores and the bracketed release tags scanners add.
/// Mirrors parseComicName in src/domain/comics.ts.
struct ComicName: Equatable {
    var series: String
    /// Issue number ("12"), without leading zeros.
    var number: String?
    /// Volume of a collected edition ("v02" → 2).
    var volume: Int?
    /// The part after " - ": a story or volume title.
    var subtitle: String?
    var year: Int?

    init(series: String, number: String? = nil, volume: Int? = nil, subtitle: String? = nil, year: Int? = nil) {
        self.series = series
        self.number = number
        self.volume = volume
        self.subtitle = subtitle
        self.year = year
    }

    init(parsing raw: String) {
        var text = raw.replacing(/\.(?i:cbz|cbr|cb7|pdf|zip|rar|epub)$/, with: "")
            .replacingOccurrences(of: "_", with: " ")
        var year: Int?
        // Bracketed tags: keep a year, drop the rest.
        for match in text.matches(of: /[(\[{]([^)\]}]*)[)\]}]/) {
            let inner = match.1.trimmingCharacters(in: .whitespaces)
            if year == nil, inner.wholeMatch(of: /(19|20)\d{2}/) != nil { year = Int(inner) }
        }
        text = text.replacing(/[(\[{][^)\]}]*[)\]}]/, with: " ")
        text = text.replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces)

        var subtitle: String?
        if let dash = text.range(of: " - ") {
            let after = text[dash.upperBound...].trimmingCharacters(in: .whitespaces)
            text = String(text[..<dash.lowerBound]).trimmingCharacters(in: .whitespaces)
            if !after.isEmpty, after.wholeMatch(of: /#?\d+/) == nil { subtitle = after }
        }

        if let vol = text.wholeMatch(of: /(.*?)\s+(?i:v(?:ol(?:ume)?)?)\.?\s*(\d{1,3})(?:\s+#?\s*(\d{1,4}(?:\.\d{1,2})?))?/),
           vol.1.count >= 2
        {
            let issue = vol.3.map { Self.stripZeros(String($0)) }
            self.init(series: String(vol.1), number: issue, volume: issue == nil ? Int(vol.2) : nil, subtitle: subtitle, year: year)
            return
        }
        if let issue = text.wholeMatch(of: /(.*?)\s*#?\s*(\d{1,4}(?:\.\d{1,2})?)/), issue.1.count >= 2 {
            let series = String(issue.1).replacing(/[#\s]+$/, with: "")
            self.init(series: series, number: Self.stripZeros(String(issue.2)), subtitle: subtitle, year: year)
            return
        }
        self.init(series: text, subtitle: subtitle, year: year)
    }

    /// "Saga #12", "Absolute Martian Manhunter Vol. 2: The Agency", or the series.
    var title: String {
        if let number { return "\(series) #\(number)" }
        let base = volume.map { "\(series) Vol. \($0)" } ?? series
        return subtitle.map { "\(base): \($0)" } ?? base
    }

    /// What to search the comic database for: the series and its issue (or volume) number.
    var searchQuery: String {
        if let number { return "\(series) \(number)" }
        if let volume { return "\(series) \(volume)" }
        return series
    }

    /// Whether a file's title still looks like a raw file name ("(digital)", underscores).
    static func looksRaw(_ title: String) -> Bool {
        title.contains("(") || title.contains("[") || title.contains("_")
    }

    private static func stripZeros(_ n: String) -> String {
        n.replacing(/^0+(?=\d)/, with: "")
    }
}

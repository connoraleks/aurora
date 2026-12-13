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
        if let issueCount { parts.append("\(issueCount) \(kind == .issue ? "issues" : "volumes")") }
        if let seriesType { parts.append(seriesType) }
        return parts.joined(separator: " · ")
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

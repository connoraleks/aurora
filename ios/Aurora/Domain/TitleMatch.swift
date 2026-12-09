import Foundation

/// Loose title comparison, for suggesting which shelf book an imported EPUB is.
enum TitleMatch {
    /// Lowercased, accents and punctuation removed, a leading article dropped,
    /// and anything after a colon (the subtitle) ignored.
    static func normalize(_ title: String) -> String {
        var text = title.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .init(identifier: "en_US"))
        if let colon = text.firstIndex(of: ":") {
            text = String(text[..<colon])
        }
        let kept = text.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : " " }
        var words = String(kept).split(separator: " ").map(String.init)
        if let first = words.first, ["the", "a", "an"].contains(first), words.count > 1 {
            words.removeFirst()
        }
        return words.joined(separator: " ")
    }

    static func matches(_ lhs: String, _ rhs: String) -> Bool {
        let a = normalize(lhs)
        return !a.isEmpty && a == normalize(rhs)
    }
}

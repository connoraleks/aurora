import Foundation

/// The small wording that turns up all over the app: numbers with their commas, "3 books", a
/// first name, "Ana, Leo and 2 more". The website's is `src/domain/words.ts`, with the same names.
enum Words {
    /// "1,234", the same for every reader: the app is in US English.
    static func formatCount(_ n: Int) -> String { n.formatted(.number.locale(Locale(identifier: "en_US"))) }

    /// "1 book", "1,234 books", "2 finishes".
    static func counted(_ n: Int, _ one: String, _ many: String? = nil) -> String {
        "\(formatCount(n)) \(n == 1 ? one : (many ?? one + "s"))"
    }

    /// "Ana" for "Ana de la Cruz".
    static func firstName(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? name
    }

    /// "Ana's", and "The Night Owls'" for a name that ends in s.
    static func possessive(_ name: String) -> String { name + (name.hasSuffix("s") ? "'" : "'s") }

    /// "Piranesi", "Piranesi and Circe", "Piranesi, Circe and Emma": all of them.
    static func listed(_ items: [String], _ word: String = "and") -> String {
        guard let last = items.last, items.count > 1 else { return items.first ?? "" }
        return "\(items.dropLast().joined(separator: ", ")) \(word) \(last)"
    }

    /// "Ana, Leo and 3 more": up to three are all named, a longer list only by its first two.
    static func listedShort(_ items: [String], rest: String = "more") -> String {
        items.count <= 3 ? listed(items) : "\(items[0]), \(items[1]) and \(items.count - 2) \(rest)"
    }
}

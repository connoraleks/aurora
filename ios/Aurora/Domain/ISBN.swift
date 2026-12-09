import Foundation

/// Turns an EPUB's `dc:identifier` (or any ISBN text) into an ISBN-13, the form
/// Aurora's `books.isbn13` column stores. Returns nil for UUIDs and other ids.
enum ISBN {
    static func isbn13(from identifier: String?) -> String? {
        guard var text = identifier?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else {
            return nil
        }
        let lower = text.lowercased()
        for prefix in ["urn:isbn:", "isbn:", "isbn"] where lower.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
            break
        }
        // Only hyphens and spaces may separate digits; anything else (a UUID, a URL) is not an ISBN.
        let allowed = CharacterSet(charactersIn: "0123456789Xx- ")
        guard text.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return nil }
        let compact = text.filter { $0 != "-" && $0 != " " }.uppercased()

        switch compact.count {
        case 13:
            guard compact.allSatisfy(\.isNumber),
                  compact.hasPrefix("978") || compact.hasPrefix("979"),
                  checkDigit13(String(compact.prefix(12))) == compact.last
            else { return nil }
            return compact
        case 10:
            guard compact.prefix(9).allSatisfy(\.isNumber), isValid10(compact) else { return nil }
            let body = "978" + compact.prefix(9)
            guard let check = checkDigit13(body) else { return nil }
            return body + String(check)
        default:
            return nil
        }
    }

    private static func checkDigit13(_ twelve: String) -> Character? {
        let digits = twelve.compactMap(\.wholeNumberValue)
        guard digits.count == 12 else { return nil }
        let sum = digits.enumerated().reduce(0) { $0 + $1.element * ($1.offset.isMultiple(of: 2) ? 1 : 3) }
        return Character(String((10 - sum % 10) % 10))
    }

    private static func isValid10(_ ten: String) -> Bool {
        var sum = 0
        for (index, char) in ten.enumerated() {
            let value: Int
            if char == "X", index == 9 {
                value = 10
            } else if let digit = char.wholeNumberValue {
                value = digit
            } else {
                return false
            }
            sum += value * (10 - index)
        }
        return sum % 11 == 0
    }
}

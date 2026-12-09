import Foundation

public struct CSSDeclaration: Hashable {
    public let property: String
    public let value: String
    public let important: Bool

    public init(property: String, value: String, important: Bool = false) {
        self.property = property
        self.value = value
        self.important = important
    }
}

public struct CSSRule {
    public let selector: CSSSelector
    public let declarations: [CSSDeclaration]
    /// Source order across the chapter's stylesheets; later wins at equal specificity.
    public let order: Int
    public var specificity: Int { selector.specificity }
}

public struct CSSFontFace: Hashable {
    public let family: String
    /// Zip paths of the font files, best first.
    public let sources: [String]
    public let weight: Int
    public let italic: Bool
}

public struct CSSStylesheet {
    public let rules: [CSSRule]
    public let fontFaces: [CSSFontFace]

    public static func parse(_ text: String, basePath: String, firstOrder: Int = 0) -> CSSStylesheet {
        var rules: [CSSRule] = []
        var faces: [CSSFontFace] = []
        var order = firstOrder
        collect(stripComments(text), basePath: basePath, rules: &rules, faces: &faces, order: &order)
        return CSSStylesheet(rules: rules, fontFaces: faces)
    }

    private static func collect(_ text: String, basePath: String, rules: inout [CSSRule], faces: inout [CSSFontFace], order: inout Int) {
        for (prelude, body) in statements(text) {
            let head = prelude.trimmingCharacters(in: .whitespacesAndNewlines)
            if head.hasPrefix("@") {
                let name = head.dropFirst().prefix { $0.isLetter || $0 == "-" }.lowercased()
                guard let body else { continue } // @import, @charset, @namespace
                switch name {
                case "media":
                    let query = head.dropFirst("@media".count).lowercased().trimmingCharacters(in: .whitespaces)
                    if query.isEmpty || query.contains("screen") || query.contains("all") {
                        collect(body, basePath: basePath, rules: &rules, faces: &faces, order: &order)
                    }
                case "supports":
                    collect(body, basePath: basePath, rules: &rules, faces: &faces, order: &order)
                case "font-face":
                    if let face = fontFace(parseDeclarations(body), basePath: basePath) { faces.append(face) }
                default:
                    continue
                }
                continue
            }
            guard let body, !head.isEmpty else { continue }
            let declarations = parseDeclarations(body)
            guard !declarations.isEmpty else { continue }
            for part in splitTopLevel(head, separator: ",") {
                guard let selector = CSSSelector.parse(part) else { continue }
                rules.append(CSSRule(selector: selector, declarations: declarations, order: order))
            }
            order += 1
        }
    }

    // MARK: - Declarations

    /// Parses `a: b; c: d !important`, expanding the shorthands the resolver understands.
    public static func parseDeclarations(_ block: String) -> [CSSDeclaration] {
        var result: [CSSDeclaration] = []
        for item in splitTopLevel(block, separator: ";") {
            guard let colon = item.firstIndex(of: ":") else { continue }
            let property = item[..<colon].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            var value = item[item.index(after: colon)...].trimmingCharacters(in: .whitespacesAndNewlines)
            var important = false
            if let range = value.range(of: "!\\s*important\\s*$", options: [.regularExpression, .caseInsensitive]) {
                important = true
                value = value[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
            }
            guard !property.isEmpty, !value.isEmpty else { continue }
            result += expand(property: property, value: value).map { CSSDeclaration(property: $0.0, value: $0.1, important: important) }
        }
        return result
    }

    static func expand(property: String, value: String) -> [(String, String)] {
        switch property {
        case "margin", "padding":
            let parts = value.split(whereSeparator: \.isWhitespace).map(String.init)
            guard (1 ... 4).contains(parts.count) else { return [] }
            let top = parts[0]
            let right = parts.count > 1 ? parts[1] : top
            let bottom = parts.count > 2 ? parts[2] : top
            let left = parts.count > 3 ? parts[3] : right
            return [("\(property)-top", top), ("\(property)-right", right), ("\(property)-bottom", bottom), ("\(property)-left", left)]
        case "font":
            return expandFont(value)
        case "background":
            for token in value.split(whereSeparator: \.isWhitespace) where CSSColor.parse(String(token)) != nil {
                return [("background-color", String(token))]
            }
            return []
        case "list-style":
            let keywords: Set<String> = ["none", "disc", "circle", "square", "decimal", "lower-alpha", "upper-alpha", "lower-latin", "upper-latin", "lower-roman", "upper-roman"]
            if let type = value.lowercased().split(whereSeparator: \.isWhitespace).first(where: { keywords.contains(String($0)) }) {
                return [("list-style-type", String(type))]
            }
            return []
        case "text-decoration-line":
            return [("text-decoration", value)]
        case "page-break-before": return [("break-before", value)]
        case "page-break-after": return [("break-after", value)]
        default:
            if property.hasPrefix("border") || property.hasPrefix("-webkit-") || property.hasPrefix("-epub-") && property != "-epub-hyphens" {
                return []
            }
            return [(property, value)]
        }
    }

    private static func expandFont(_ value: String) -> [(String, String)] {
        let styles: Set<String> = ["italic", "oblique"]
        let weights: Set<String> = ["bold", "bolder", "lighter", "100", "200", "300", "400", "500", "600", "700", "800", "900"]
        var result: [(String, String)] = []
        let tokens = value.split(whereSeparator: \.isWhitespace)
        for token in tokens {
            let t = token.lowercased()
            if t == "normal" { continue }
            if styles.contains(t) { result.append(("font-style", t)); continue }
            if t == "small-caps" { result.append(("font-variant", t)); continue }
            if weights.contains(t) { result.append(("font-weight", t)); continue }
            // This token is the size, optionally "/line-height"; the rest is the family list.
            let sizeParts = t.split(separator: "/", maxSplits: 1).map(String.init)
            result.append(("font-size", sizeParts[0]))
            if sizeParts.count > 1 { result.append(("line-height", sizeParts[1])) }
            let family = value[token.endIndex...].trimmingCharacters(in: .whitespaces)
            if !family.isEmpty { result.append(("font-family", family)) }
            return result
        }
        return [] // system font keywords and other forms aren't supported
    }

    private static func fontFace(_ declarations: [CSSDeclaration], basePath: String) -> CSSFontFace? {
        var family: String?
        var sources: [String] = []
        var weight = 400
        var italic = false
        for d in declarations {
            switch d.property {
            case "font-family":
                family = unquote(d.value.split(separator: ",").first.map(String.init) ?? d.value)
            case "src":
                sources = urls(in: d.value).map { ZipContainer.resolve(href: $0, relativeTo: basePath) }
            case "font-weight":
                weight = StyleResolver.fontWeight(d.value, parent: 400)
            case "font-style":
                italic = ["italic", "oblique"].contains(d.value.lowercased())
            default:
                break
            }
        }
        guard let family, !family.isEmpty, !sources.isEmpty else { return nil }
        return CSSFontFace(family: family, sources: sources, weight: weight, italic: italic)
    }

    static func urls(in value: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: "url\\(\\s*(['\"]?)([^'\")]+)\\1\\s*\\)", options: .caseInsensitive) else { return [] }
        let ns = value as NSString
        return regex.matches(in: value, range: NSRange(location: 0, length: ns.length)).map {
            ns.substring(with: $0.range(at: 2)).trimmingCharacters(in: .whitespaces)
        }.filter { !$0.hasPrefix("data:") }
    }

    static func unquote(_ s: String) -> String {
        var t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.count >= 2, let first = t.first, first == "\"" || first == "'", t.last == first {
            t = String(t.dropFirst().dropLast())
        }
        return t
    }

    // MARK: - Tokenising

    static func stripComments(_ text: String) -> String {
        text.replacingOccurrences(of: "/\\*[\\s\\S]*?\\*/", with: " ", options: .regularExpression)
    }

    /// Top-level statements: a prelude followed by a `{ block }`, or a prelude ending in `;`.
    static func statements(_ text: String) -> [(String, String?)] {
        var result: [(String, String?)] = []
        let chars = Array(text)
        var prelude = ""
        var i = 0
        var quote: Character?
        while i < chars.count {
            let c = chars[i]
            if let q = quote {
                prelude.append(c)
                if c == "\\", i + 1 < chars.count {
                    prelude.append(chars[i + 1])
                    i += 2
                    continue
                }
                if c == q { quote = nil }
                i += 1
                continue
            }
            if c == "\"" || c == "'" {
                quote = c
                prelude.append(c)
            } else if c == ";" {
                result.append((prelude, nil))
                prelude = ""
            } else if c == "{" {
                // Find the matching brace.
                var depth = 1
                var j = i + 1
                var innerQuote: Character?
                var body = ""
                while j < chars.count {
                    let d = chars[j]
                    if let q = innerQuote {
                        if d == q { innerQuote = nil }
                    } else if d == "\"" || d == "'" {
                        innerQuote = d
                    } else if d == "{" {
                        depth += 1
                    } else if d == "}" {
                        depth -= 1
                        if depth == 0 { break }
                    }
                    body.append(d)
                    j += 1
                }
                result.append((prelude, body))
                prelude = ""
                i = j + 1
                continue
            } else if c == "}" {
                prelude = "" // stray closing brace
            } else {
                prelude.append(c)
            }
            i += 1
        }
        return result
    }

    /// Splits on `separator` outside quotes and parentheses.
    static func splitTopLevel(_ text: String, separator: Character) -> [String] {
        var parts: [String] = []
        var current = ""
        var depth = 0
        var quote: Character?
        for c in text {
            if let q = quote {
                current.append(c)
                if c == q { quote = nil }
                continue
            }
            switch c {
            case "\"", "'":
                quote = c
                current.append(c)
            case "(":
                depth += 1
                current.append(c)
            case ")":
                depth = max(0, depth - 1)
                current.append(c)
            case separator where depth == 0:
                parts.append(current)
                current = ""
            default:
                current.append(c)
            }
        }
        parts.append(current)
        return parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

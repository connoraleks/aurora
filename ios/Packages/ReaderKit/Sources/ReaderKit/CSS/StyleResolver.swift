import Foundation

/// Computes each element's style: user-agent defaults, then the book's rules by
/// importance, specificity and order, then `style` attributes, with CSS inheritance.
public struct StyleResolver {
    private let rules: [CSSRule]
    /// `::before` and `::after` rules, by pseudo-element name.
    private let generatedRules: [String: [CSSRule]]
    private let rootFontSize: Double
    /// What percentages of width resolve against; the real column width isn't known here.
    static let assumedWidth = 320.0

    public init(stylesheets: [CSSStylesheet], rootFontSize: Double = 16) {
        let all = stylesheets.flatMap(\.rules)
        rules = all.filter { $0.selector.pseudoElement == nil }
        generatedRules = Dictionary(grouping: all.filter { $0.selector.pseudoElement == "before" || $0.selector.pseudoElement == "after" }) { $0.selector.pseudoElement ?? "" }
        self.rootFontSize = rootFontSize
    }

    /// The text and style of `node`'s `::before` or `::after` box, if its `content` makes one.
    /// Only strings, quotes and `attr()` are generated; counters and images are not.
    public func generatedContent(_ pseudo: String, for node: XMLNode, style: ComputedStyle) -> (text: String, style: ComputedStyle)? {
        guard node.isElement, let candidates = generatedRules[pseudo] else { return nil }
        var weighted: [Weighted] = []
        for rule in candidates where rule.selector.matches(node) {
            for d in rule.declarations {
                weighted.append(Weighted(declaration: d, rank: 1, specificity: rule.specificity, order: rule.order))
            }
        }
        guard !weighted.isEmpty else { return nil }
        let sorted = Self.cascade(weighted)
        guard let content = sorted.last(where: { $0.property == "content" }),
              let text = Self.contentText(content.value, node: node), !text.isEmpty
        else { return nil }
        let generated = computed(sorted, parent: style)
        guard generated.display != .none else { return nil }
        return (text, generated)
    }

    static func contentText(_ value: String, node: XMLNode) -> String? {
        let v = value.trimmingCharacters(in: .whitespaces)
        if ["none", "normal", ""].contains(v.lowercased()) { return nil }
        var result = ""
        var chars = Substring(v)
        while let c = chars.first {
            if c == "\"" || c == "'" {
                chars.removeFirst()
                var piece = ""
                while let d = chars.first, d != c {
                    chars.removeFirst()
                    if d == "\\", let next = chars.first {
                        // CSS escapes: "\201C" (hex, optional trailing space) or an escaped character.
                        let hex = chars.prefix { $0.isHexDigit }.prefix(6)
                        if !hex.isEmpty, let scalar = UInt32(hex, radix: 16).flatMap({ UnicodeScalar($0) }) {
                            piece.unicodeScalars.append(scalar)
                            chars.removeFirst(hex.count)
                            if chars.first == " " { chars.removeFirst() }
                        } else if next != "\n" {
                            piece.append(next)
                            chars.removeFirst()
                        } else {
                            chars.removeFirst()
                        }
                    } else {
                        piece.append(d)
                    }
                }
                if !chars.isEmpty { chars.removeFirst() }
                result += piece
            } else if c.isWhitespace {
                chars.removeFirst()
            } else {
                let word = chars.prefix { !$0.isWhitespace && $0 != "\"" && $0 != "'" && $0 != "(" }
                chars.removeFirst(word.count)
                var argument = ""
                if chars.first == "(" {
                    let inner = chars.prefix { $0 != ")" }
                    argument = String(inner.dropFirst()).trimmingCharacters(in: .whitespaces)
                    chars.removeFirst(min(chars.count, inner.count + 1))
                }
                switch word.lowercased() {
                case "open-quote": result += "\u{201C}"
                case "close-quote": result += "\u{201D}"
                case "attr": result += node.attribute(argument) ?? ""
                default: break // counter(), url() and the rest aren't generated
                }
            }
        }
        return result
    }

    public func style(for node: XMLNode, parent: ComputedStyle) -> ComputedStyle {
        guard node.isElement else { return parent.inheritedByChild() }

        var weighted: [Weighted] = []
        for (i, d) in (Self.userAgent[node.name] ?? []).enumerated() {
            weighted.append(Weighted(declaration: d, rank: 0, specificity: 0, order: i))
        }
        for rule in rules where rule.selector.matches(node) {
            for d in rule.declarations {
                weighted.append(Weighted(declaration: d, rank: 1, specificity: rule.specificity, order: rule.order))
            }
        }
        if let inline = node.attribute("style") {
            for d in CSSStylesheet.parseDeclarations(inline) {
                weighted.append(Weighted(declaration: d, rank: 2, specificity: 0, order: 0))
            }
        }
        if node.attribute("hidden") != nil {
            weighted.append(Weighted(declaration: CSSDeclaration(property: "display", value: "none"), rank: 1, specificity: 0, order: -1))
        }
        return computed(Self.cascade(weighted), parent: parent)
    }

    private struct Weighted {
        let declaration: CSSDeclaration
        let rank: Int // 0 user agent, 1 author, 2 style attribute
        let specificity: Int
        let order: Int
    }

    /// Declarations in the order they apply, the winner last.
    private static func cascade(_ weighted: [Weighted]) -> [CSSDeclaration] {
        // Stable sort: importance first (author/inline important beats everything normal), then rank, specificity, order.
        weighted.enumerated().sorted { lhs, rhs in
            let a = lhs.element, b = rhs.element
            let ai = a.declaration.important && a.rank > 0, bi = b.declaration.important && b.rank > 0
            if ai != bi { return !ai }
            if a.rank != b.rank { return a.rank < b.rank }
            if a.specificity != b.specificity { return a.specificity < b.specificity }
            if a.order != b.order { return a.order < b.order }
            return lhs.offset < rhs.offset
        }.map(\.element.declaration)
    }

    private func computed(_ sorted: [CSSDeclaration], parent: ComputedStyle) -> ComputedStyle {
        var style = parent.inheritedByChild()
        // Font size first: other lengths in em depend on it.
        if let size = sorted.last(where: { $0.property == "font-size" }) {
            style.fontSize = fontSize(size.value, parent: parent.fontSize)
        }
        for d in sorted where d.property != "font-size" {
            apply(d, to: &style, parent: parent)
        }
        return style
    }

    private func length(_ value: String, _ style: ComputedStyle, percentOf: Double? = nil) -> Double? {
        let v = value.lowercased()
        if v == "auto" { return 0 }
        return CSSLength.parse(v)?.points(fontSize: style.fontSize, rootFontSize: rootFontSize, percentOf: percentOf)
    }

    func fontSize(_ value: String, parent: Double) -> Double {
        let v = value.lowercased().trimmingCharacters(in: .whitespaces)
        let keywords: [String: Double] = [
            "xx-small": 9, "x-small": 10, "small": 13, "medium": 16, "large": 18, "x-large": 24, "xx-large": 32, "xxx-large": 48,
        ]
        if let k = keywords[v] { return k * rootFontSize / 16 }
        if v == "smaller" { return parent * 0.83 }
        if v == "larger" { return parent * 1.2 }
        guard let length = CSSLength.parse(v) else { return parent }
        switch length {
        case .em(let e): return e * parent
        case .percent(let p): return p / 100 * parent
        default: return max(1, length.points(fontSize: parent, rootFontSize: rootFontSize))
        }
    }

    static func fontWeight(_ value: String, parent: Int) -> Int {
        switch value.lowercased().trimmingCharacters(in: .whitespaces) {
        case "normal": return 400
        case "bold": return 700
        case "bolder": return parent < 600 ? 700 : 900
        case "lighter": return parent >= 600 ? 400 : 100
        case let n: return Int(n).map { min(900, max(100, $0)) } ?? parent
        }
    }

    private func apply(_ d: CSSDeclaration, to style: inout ComputedStyle, parent: ComputedStyle) {
        let value = d.value.trimmingCharacters(in: .whitespaces)
        let lower = value.lowercased()
        if lower == "inherit" {
            inherit(d.property, into: &style, from: parent)
            return
        }
        switch d.property {
        case "font-family":
            let families = value.split(separator: ",").map { CSSStylesheet.unquote(String($0)) }.filter { !$0.isEmpty }
            if !families.isEmpty { style.fontFamilies = families }
        case "font-weight":
            style.fontWeight = Self.fontWeight(value, parent: parent.fontWeight)
        case "font-style":
            style.italic = lower == "italic" || lower == "oblique"
        case "font-variant", "font-variant-caps":
            style.smallCaps = lower.contains("small-caps")
        case "line-height":
            if lower == "normal" {
                style.lineHeight = nil
            } else if let number = Double(lower) {
                style.lineHeight = number
            } else if let length = CSSLength.parse(lower) {
                if case .percent(let p) = length {
                    style.lineHeight = p / 100
                } else if style.fontSize > 0 {
                    style.lineHeight = length.points(fontSize: style.fontSize, rootFontSize: rootFontSize) / style.fontSize
                }
            }
        case "text-align":
            switch lower {
            case "center": style.textAlign = .center
            case "right", "end": style.textAlign = .end
            case "justify": style.textAlign = .justify
            default: style.textAlign = .start
            }
        case "text-indent":
            if let v = length(lower, style, percentOf: Self.assumedWidth) { style.textIndent = v }
        case "margin-top": if let v = length(lower, style, percentOf: Self.assumedWidth) { style.marginTop = v }
        case "margin-bottom": if let v = length(lower, style, percentOf: Self.assumedWidth) { style.marginBottom = v }
        case "margin-left": if let v = length(lower, style, percentOf: Self.assumedWidth) { style.marginLeft = v }
        case "margin-right": if let v = length(lower, style, percentOf: Self.assumedWidth) { style.marginRight = v }
        case "padding-left": if let v = length(lower, style, percentOf: Self.assumedWidth) { style.paddingLeft = v }
        case "padding-right": if let v = length(lower, style, percentOf: Self.assumedWidth) { style.paddingRight = v }
        case "padding-top": if let v = length(lower, style, percentOf: Self.assumedWidth) { style.paddingTop = v }
        case "padding-bottom": if let v = length(lower, style, percentOf: Self.assumedWidth) { style.paddingBottom = v }
        case "min-height":
            // Percentages of an unknown page height can't be honoured.
            if !lower.hasSuffix("%"), let v = length(lower, style) { style.minHeight = max(0, v) }
        case "letter-spacing":
            style.letterSpacing = lower == "normal" ? 0 : (length(lower, style) ?? style.letterSpacing)
        case "text-transform":
            switch lower {
            case "uppercase": style.textTransform = .uppercase
            case "lowercase": style.textTransform = .lowercase
            case "capitalize": style.textTransform = .capitalize
            default: style.textTransform = .none
            }
        case "text-decoration":
            if lower.contains("none") {
                style.underline = false
                style.strikethrough = false
            }
            if lower.contains("underline") { style.underline = true }
            if lower.contains("line-through") { style.strikethrough = true }
        case "color":
            if let c = CSSColor.parse(lower) { style.color = c }
        case "background-color":
            style.backgroundColor = CSSColor.parse(lower)
        case "display":
            switch lower {
            case "none": style.display = .none
            case "block", "flex", "grid", "flow-root": style.display = .block
            case "list-item": style.display = .listItem
            case "table": style.display = .table
            case "table-row": style.display = .tableRow
            case "table-cell": style.display = .tableCell
            case "inline", "inline-block", "inline-flex", "contents": style.display = .inline
            default: break
            }
        case "list-style-type":
            switch lower {
            case "none": style.listStyle = .none
            case "disc": style.listStyle = .disc
            case "circle": style.listStyle = .circle
            case "square": style.listStyle = .square
            case "decimal", "decimal-leading-zero": style.listStyle = .decimal
            case "lower-alpha", "lower-latin": style.listStyle = .lowerAlpha
            case "upper-alpha", "upper-latin": style.listStyle = .upperAlpha
            case "lower-roman": style.listStyle = .lowerRoman
            case "upper-roman": style.listStyle = .upperRoman
            default: break
            }
        case "break-before":
            style.breakBefore = ["always", "page", "left", "right", "recto", "verso"].contains(lower)
        case "break-after":
            style.breakAfter = ["always", "page", "left", "right", "recto", "verso"].contains(lower)
        case "vertical-align":
            style.verticalAlign = lower == "super" ? .sup : (lower == "sub" ? .sub : .baseline)
        case "width":
            style.width = CSSLength.parse(lower)
        case "height":
            style.height = CSSLength.parse(lower)
        case "white-space":
            style.preservesWhitespace = lower.hasPrefix("pre")
        default:
            break
        }
    }

    private func inherit(_ property: String, into style: inout ComputedStyle, from parent: ComputedStyle) {
        switch property {
        case "font-family": style.fontFamilies = parent.fontFamilies
        case "font-weight": style.fontWeight = parent.fontWeight
        case "font-style": style.italic = parent.italic
        case "color": style.color = parent.color
        case "line-height": style.lineHeight = parent.lineHeight
        case "text-align": style.textAlign = parent.textAlign
        case "text-indent": style.textIndent = parent.textIndent
        case "margin-left": style.marginLeft = parent.marginLeft
        case "margin-right": style.marginRight = parent.marginRight
        case "display": style.display = parent.display
        default: break
        }
    }

    // MARK: - User-agent stylesheet

    private static func decls(_ text: String) -> [CSSDeclaration] { CSSStylesheet.parseDeclarations(text) }

    static let userAgent: [String: [CSSDeclaration]] = {
        var ua: [String: [CSSDeclaration]] = [:]
        let blocks = ["html", "body", "div", "section", "article", "aside", "nav", "header", "footer", "main", "figure",
                      "figcaption", "address", "dl", "dt", "hgroup", "details", "summary", "fieldset", "form", "caption"]
        for b in blocks { ua[b] = decls("display: block") }
        ua["p"] = decls("display: block; margin-top: 1em; margin-bottom: 1em")
        ua["dd"] = decls("display: block; margin-left: 40px")
        ua["blockquote"] = decls("display: block; margin-top: 1em; margin-bottom: 1em; margin-left: 40px; margin-right: 40px")
        ua["figure"] = decls("display: block; margin-top: 1em; margin-bottom: 1em")
        ua["center"] = decls("display: block; text-align: center")
        let headings: [(String, String, String)] = [
            ("h1", "2em", "0.67em"), ("h2", "1.5em", "0.83em"), ("h3", "1.17em", "1em"),
            ("h4", "1em", "1.33em"), ("h5", "0.83em", "1.67em"), ("h6", "0.67em", "2.33em"),
        ]
        for (tag, size, margin) in headings {
            ua[tag] = decls("display: block; font-size: \(size); font-weight: bold; margin-top: \(margin); margin-bottom: \(margin)")
        }
        ua["ul"] = decls("display: block; padding-left: 40px; list-style-type: disc; margin-top: 1em; margin-bottom: 1em")
        ua["ol"] = decls("display: block; padding-left: 40px; list-style-type: decimal; margin-top: 1em; margin-bottom: 1em")
        ua["li"] = decls("display: list-item")
        ua["pre"] = decls("display: block; font-family: monospace; white-space: pre; margin-top: 1em; margin-bottom: 1em")
        ua["hr"] = decls("display: block; margin-top: 0.5em; margin-bottom: 0.5em")
        for tag in ["b", "strong"] { ua[tag] = decls("font-weight: bold") }
        for tag in ["i", "em", "cite", "var", "dfn"] { ua[tag] = decls("font-style: italic") }
        for tag in ["u", "ins"] { ua[tag] = decls("text-decoration: underline") }
        for tag in ["s", "del", "strike"] { ua[tag] = decls("text-decoration: line-through") }
        for tag in ["tt", "code", "kbd", "samp"] { ua[tag] = decls("font-family: monospace") }
        ua["sup"] = decls("font-size: 0.83em; vertical-align: super")
        ua["sub"] = decls("font-size: 0.83em; vertical-align: sub")
        ua["small"] = decls("font-size: 0.83em")
        ua["big"] = decls("font-size: 1.17em")
        for tag in ["head", "script", "style", "title", "meta", "link", "template", "noscript"] { ua[tag] = decls("display: none") }
        ua["table"] = decls("display: table; margin-top: 1em; margin-bottom: 1em")
        ua["tr"] = decls("display: table-row")
        ua["td"] = decls("display: table-cell")
        ua["th"] = decls("display: table-cell; font-weight: bold")
        for tag in ["thead", "tbody", "tfoot"] { ua[tag] = decls("display: block") }
        return ua
    }()
}

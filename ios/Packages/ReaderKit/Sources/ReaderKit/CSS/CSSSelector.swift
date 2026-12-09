import Foundation

/// A parsed CSS selector. Supports type, universal, class, id and attribute selectors,
/// the descendant, child and sibling combinators, and :first-child, :last-child,
/// :only-child, :first-of-type, :last-of-type, :root and :not(). Anything else makes
/// `parse` return nil so the rule is skipped rather than misapplied.
public struct CSSSelector: Hashable {
    enum Combinator: Hashable { case descendant, child, adjacent, sibling }

    enum AttributeOperator: Hashable { case exists, equals, includes, dashMatch, prefix, suffix, contains }

    struct AttributeTest: Hashable {
        var name: String
        var op: AttributeOperator
        var value: String

        func matches(_ node: XMLNode) -> Bool {
            guard let actual = node.attribute(name) else { return false }
            switch op {
            case .exists: return true
            case .equals: return actual == value
            case .includes: return actual.split(whereSeparator: \.isWhitespace).contains { $0 == value }
            case .dashMatch: return actual == value || actual.hasPrefix(value + "-")
            case .prefix: return !value.isEmpty && actual.hasPrefix(value)
            case .suffix: return !value.isEmpty && actual.hasSuffix(value)
            case .contains: return !value.isEmpty && actual.contains(value)
            }
        }
    }

    enum PseudoClass: Hashable { case firstChild, lastChild, onlyChild, firstOfType, lastOfType, root }

    struct Compound: Hashable {
        var element: String?
        var ids: [String] = []
        var classes: [String] = []
        var attributes: [AttributeTest] = []
        var pseudoClasses: [PseudoClass] = []
        var negations: [Compound] = []

        var isEmpty: Bool {
            element == nil && ids.isEmpty && classes.isEmpty && attributes.isEmpty && pseudoClasses.isEmpty && negations.isEmpty
        }

        var specificity: Int {
            let a = ids.count + negations.reduce(0) { $0 + $1.ids.count }
            let b = classes.count + attributes.count + pseudoClasses.count
                + negations.reduce(0) { $0 + $1.classes.count + $1.attributes.count + $1.pseudoClasses.count }
            let c = (element == nil ? 0 : 1) + negations.reduce(0) { $0 + ($1.element == nil ? 0 : 1) }
            return a * 10000 + b * 100 + c
        }

        func matches(_ node: XMLNode) -> Bool {
            guard node.isElement else { return false }
            if let element, element != node.name { return false }
            if !ids.isEmpty, !ids.allSatisfy({ $0 == node.id }) { return false }
            if !classes.isEmpty {
                let have = node.classes
                if !classes.allSatisfy(have.contains) { return false }
            }
            if !attributes.allSatisfy({ $0.matches(node) }) { return false }
            for pseudo in pseudoClasses {
                switch pseudo {
                case .firstChild: if node.previousElementSibling != nil { return false }
                case .lastChild: if !node.isLastElementChild { return false }
                case .onlyChild: if node.previousElementSibling != nil || !node.isLastElementChild { return false }
                case .firstOfType:
                    if let parent = node.parent, parent.elementChildren.first(where: { $0.name == node.name }) !== node { return false }
                case .lastOfType:
                    if let parent = node.parent, parent.elementChildren.last(where: { $0.name == node.name }) !== node { return false }
                case .root: if node.parent != nil { return false }
                }
            }
            if negations.contains(where: { $0.matches(node) }) { return false }
            return true
        }
    }

    let compounds: [Compound]
    let combinators: [Combinator]
    public let specificity: Int
    /// "before", "after", "first-letter" or "first-line" when the selector targets one.
    public let pseudoElement: String?

    public func matches(_ node: XMLNode) -> Bool {
        match(compounds.count - 1, node)
    }

    private func match(_ index: Int, _ node: XMLNode) -> Bool {
        guard compounds[index].matches(node) else { return false }
        if index == 0 { return true }
        switch combinators[index - 1] {
        case .child:
            guard let parent = node.parent else { return false }
            return match(index - 1, parent)
        case .descendant:
            var ancestor = node.parent
            while let candidate = ancestor {
                if match(index - 1, candidate) { return true }
                ancestor = candidate.parent
            }
            return false
        case .adjacent:
            guard let previous = node.previousElementSibling else { return false }
            return match(index - 1, previous)
        case .sibling:
            var previous = node.previousElementSibling
            while let candidate = previous {
                if match(index - 1, candidate) { return true }
                previous = candidate.previousElementSibling
            }
            return false
        }
    }

    // MARK: - Parsing

    public static func parse(_ text: String) -> CSSSelector? {
        var scanner = SelectorScanner(Array(text.trimmingCharacters(in: .whitespacesAndNewlines)))
        var compounds: [Compound] = []
        var combinators: [Combinator] = []
        var pseudoElement: String?
        var pending: Combinator?

        while !scanner.atEnd {
            let sawSpace = scanner.skipWhitespace()
            guard !scanner.atEnd else { break }
            let c = scanner.peek
            if c == ">" || c == "+" || c == "~" {
                scanner.advance()
                pending = c == ">" ? .child : (c == "+" ? .adjacent : .sibling)
                continue
            }
            if !compounds.isEmpty {
                if pending == nil, sawSpace { pending = .descendant }
                guard let combinator = pending else { return nil }
                combinators.append(combinator)
            } else if pending != nil {
                return nil
            }
            pending = nil
            guard pseudoElement == nil else { return nil } // nothing may follow a pseudo-element
            guard let (compound, pseudo) = scanner.compound() else { return nil }
            compounds.append(compound)
            pseudoElement = pseudo
        }
        guard !compounds.isEmpty, pending == nil else { return nil }
        let specificity = compounds.reduce(0) { $0 + $1.specificity } + (pseudoElement == nil ? 0 : 1)
        return CSSSelector(compounds: compounds, combinators: combinators, specificity: specificity, pseudoElement: pseudoElement)
    }
}

private struct SelectorScanner {
    let chars: [Character]
    var i = 0

    init(_ chars: [Character]) { self.chars = chars }

    var atEnd: Bool { i >= chars.count }
    var peek: Character { chars[i] }
    mutating func advance() { i += 1 }

    @discardableResult
    mutating func skipWhitespace() -> Bool {
        var skipped = false
        while !atEnd, chars[i].isWhitespace {
            i += 1
            skipped = true
        }
        return skipped
    }

    static func isIdentChar(_ c: Character) -> Bool {
        c.isLetter || c.isNumber || c == "-" || c == "_" || c == "\\" || !c.isASCII
    }

    mutating func identifier() -> String? {
        var result = ""
        while !atEnd {
            let c = chars[i]
            if c == "\\" {
                i += 1
                guard !atEnd else { break }
                // Hex escapes are rare in ebook CSS; treat the escaped character literally.
                result.append(chars[i])
                i += 1
                continue
            }
            guard Self.isIdentChar(c) else { break }
            result.append(c)
            i += 1
        }
        return result.isEmpty ? nil : result
    }

    /// "ns|name" -> "ns:name" for attributes ("epub|type"), "*|name" -> "name".
    mutating func qualifiedName() -> String? {
        var first: String
        if !atEnd, chars[i] == "*" {
            i += 1
            first = "*"
        } else {
            guard let ident = identifier() else { return nil }
            first = ident
        }
        if !atEnd, chars[i] == "|", i + 1 < chars.count, chars[i + 1] != "=" {
            i += 1
            guard let local = identifier() else { return nil }
            return first == "*" ? local : "\(first):\(local)"
        }
        return first
    }

    mutating func compound() -> (CSSSelector.Compound, String?)? {
        var result = CSSSelector.Compound()
        var pseudoElement: String?
        var any = false
        while !atEnd {
            let c = chars[i]
            if c == "*" {
                i += 1
                if !atEnd, chars[i] == "|" {
                    i += 1
                    guard let name = identifier() else { return nil }
                    result.element = name.lowercased()
                }
                any = true
            } else if Self.isIdentChar(c), !c.isNumber, !any {
                guard let name = qualifiedName() else { return nil }
                result.element = String(name.split(separator: ":").last ?? Substring(name)).lowercased()
                any = true
            } else if c == "." {
                i += 1
                guard let name = identifier() else { return nil }
                result.classes.append(name)
                any = true
            } else if c == "#" {
                i += 1
                guard let name = identifier() else { return nil }
                result.ids.append(name)
                any = true
            } else if c == "[" {
                i += 1
                guard let test = attributeTest() else { return nil }
                result.attributes.append(test)
                any = true
            } else if c == ":" {
                i += 1
                var isElement = false
                if !atEnd, chars[i] == ":" {
                    i += 1
                    isElement = true
                }
                guard let name = identifier()?.lowercased() else { return nil }
                switch name {
                case "first-letter", "first-line", "before", "after":
                    pseudoElement = name
                case "first-child" where !isElement: result.pseudoClasses.append(.firstChild)
                case "last-child" where !isElement: result.pseudoClasses.append(.lastChild)
                case "only-child" where !isElement: result.pseudoClasses.append(.onlyChild)
                case "first-of-type" where !isElement: result.pseudoClasses.append(.firstOfType)
                case "last-of-type" where !isElement: result.pseudoClasses.append(.lastOfType)
                case "root" where !isElement: result.pseudoClasses.append(.root)
                case "not" where !isElement:
                    guard !atEnd, chars[i] == "(" else { return nil }
                    i += 1
                    skipWhitespace()
                    guard let (inner, innerPseudo) = compound(), innerPseudo == nil else { return nil }
                    skipWhitespace()
                    guard !atEnd, chars[i] == ")" else { return nil }
                    i += 1
                    result.negations.append(inner)
                default:
                    return nil
                }
                any = true
            } else {
                break
            }
            if pseudoElement != nil { break }
        }
        guard any else { return nil }
        return (result, pseudoElement)
    }

    mutating func attributeTest() -> CSSSelector.AttributeTest? {
        skipWhitespace()
        guard let name = qualifiedName() else { return nil }
        skipWhitespace()
        guard !atEnd else { return nil }
        if chars[i] == "]" {
            i += 1
            return .init(name: name.lowercased(), op: .exists, value: "")
        }
        var op: CSSSelector.AttributeOperator
        switch chars[i] {
        case "=": op = .equals
        case "~": op = .includes
        case "|": op = .dashMatch
        case "^": op = .prefix
        case "$": op = .suffix
        case "*": op = .contains
        default: return nil
        }
        i += op == .equals ? 1 : 2
        skipWhitespace()
        guard !atEnd else { return nil }
        var value = ""
        if chars[i] == "\"" || chars[i] == "'" {
            let quote = chars[i]
            i += 1
            while !atEnd, chars[i] != quote {
                value.append(chars[i])
                i += 1
            }
            guard !atEnd else { return nil }
            i += 1
        } else {
            guard let ident = identifier() else { return nil }
            value = ident
        }
        skipWhitespace()
        // Case-sensitivity flags ("i"/"s") are accepted and ignored.
        if !atEnd, chars[i] == "i" || chars[i] == "s" {
            i += 1
            skipWhitespace()
        }
        guard !atEnd, chars[i] == "]" else { return nil }
        i += 1
        return .init(name: name.lowercased(), op: op, value: value)
    }
}

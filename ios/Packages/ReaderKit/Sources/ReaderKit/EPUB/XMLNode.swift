import Foundation

/// A minimal DOM: elements with lowercased local names and attributes, plus text nodes.
public final class XMLNode {
    /// Local name, lowercased ("p", "dc:title" -> "title"). Text nodes are named "#text".
    public let name: String
    public let namespaceURI: String?
    /// Attribute names lowercased; prefixed names keep their prefix ("epub:type").
    public var attributes: [String: String]
    public var children: [XMLNode] = []
    /// Non-nil only for text nodes.
    public var text: String?
    public weak var parent: XMLNode?

    init(name: String, namespaceURI: String? = nil, attributes: [String: String] = [:], text: String? = nil) {
        self.name = name
        self.namespaceURI = namespaceURI
        self.attributes = attributes
        self.text = text
    }

    public var isElement: Bool { text == nil }

    public func attribute(_ name: String) -> String? {
        attributes[name.lowercased()]
    }

    /// Depth-first search, including `self`.
    public func first(where predicate: (XMLNode) -> Bool) -> XMLNode? {
        if predicate(self) { return self }
        for child in children {
            if let match = child.first(where: predicate) { return match }
        }
        return nil
    }

    /// Every node below `self`, depth-first, in document order.
    public func descendants() -> [XMLNode] {
        var result: [XMLNode] = []
        func visit(_ node: XMLNode) {
            for child in node.children {
                result.append(child)
                visit(child)
            }
        }
        visit(self)
        return result
    }

    public var textContent: String {
        if let text { return text }
        return children.map(\.textContent).joined()
    }

    public var elementChildren: [XMLNode] { children.filter(\.isElement) }

    /// Position among the parent's element children.
    public var index: Int {
        guard let parent else { return 0 }
        return parent.elementChildren.firstIndex { $0 === self } ?? 0
    }

    public var previousElementSibling: XMLNode? {
        guard let parent else { return nil }
        let siblings = parent.elementChildren
        guard let at = siblings.firstIndex(where: { $0 === self }), at > 0 else { return nil }
        return siblings[at - 1]
    }

    public var isLastElementChild: Bool {
        guard let parent else { return true }
        return parent.elementChildren.last === self
    }

    public var classes: Set<String> {
        guard let value = attribute("class") else { return [] }
        return Set(value.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    public var id: String? {
        attribute("id") ?? attribute("xml:id")
    }

    /// The `epub:type` tokens, plus `role` tokens, lowercased ("footnote", "noteref", "doc-noteref").
    public var semanticTypes: Set<String> {
        let raw = [attribute("epub:type"), attribute("role")].compactMap { $0 }.joined(separator: " ")
        return Set(raw.lowercased().split(whereSeparator: \.isWhitespace).map(String.init))
    }
}

public enum XMLError: Error, Equatable {
    case malformed(line: Int, message: String)
}

/// Parses XML into `XMLNode`s with Foundation's `XMLParser`. Never fetches external entities.
public enum XMLDocumentParser {
    public static func parse(_ data: Data) throws -> XMLNode {
        let text = String(decoding: data, as: UTF8.self)
        return try parse(string: declaringKnownPrefixes(text))
    }

    /// Tries a strict parse, then repairs common HTML-isms and tries once more. Named HTML
    /// entities are always made numeric first: with an external DTD in the DOCTYPE, libxml2
    /// accepts an undeclared `&eacute;` but silently drops it.
    public static func parseLenient(_ data: Data) throws -> XMLNode {
        let text = String(decoding: data, as: UTF8.self)
        do {
            return try parse(string: declaringKnownPrefixes(XHTMLRepair.numericEntities(text)))
        } catch {
            return try parse(string: declaringKnownPrefixes(XHTMLRepair.repair(text)))
        }
    }

    private static func parse(string: String) throws -> XMLNode {
        let parser = XMLParser(data: Data(string.utf8))
        parser.shouldProcessNamespaces = false
        parser.shouldReportNamespacePrefixes = false
        parser.shouldResolveExternalEntities = false
        let builder = TreeBuilder()
        parser.delegate = builder
        guard parser.parse(), let root = builder.root else {
            let error = parser.parserError as NSError?
            throw XMLError.malformed(line: parser.lineNumber, message: error?.localizedDescription ?? "unreadable XML")
        }
        return root
    }

    /// Books often use `epub:` attributes without declaring the prefix, which libxml2 rejects.
    static func declaringKnownPrefixes(_ text: String) -> String {
        var result = text
        for (prefix, uri) in [("epub", "http://www.idpf.org/2007/ops"), ("xlink", "http://www.w3.org/1999/xlink")] {
            guard result.contains("\(prefix):"), !result.contains("xmlns:\(prefix)") else { continue }
            guard let root = firstElementStart(in: result) else { continue }
            let insertAt = result.index(root, offsetBy: 0)
            // Insert after the root element's name.
            var nameEnd = result.index(after: insertAt)
            while nameEnd < result.endIndex, !result[nameEnd].isWhitespace, result[nameEnd] != ">", result[nameEnd] != "/" {
                nameEnd = result.index(after: nameEnd)
            }
            result.insert(contentsOf: " xmlns:\(prefix)=\"\(uri)\"", at: nameEnd)
        }
        return result
    }

    /// The index of the "<" that opens the first element (skipping the XML declaration, comments and DOCTYPE).
    private static func firstElementStart(in text: String) -> String.Index? {
        var index = text.startIndex
        while let open = text[index...].firstIndex(of: "<") {
            let next = text.index(after: open)
            guard next < text.endIndex else { return nil }
            let c = text[next]
            if c == "?" || c == "!" {
                guard let close = text[next...].firstIndex(of: ">") else { return nil }
                index = text.index(after: close)
                continue
            }
            return open
        }
        return nil
    }

    private final class TreeBuilder: NSObject, XMLParserDelegate {
        var root: XMLNode?
        private var stack: [XMLNode] = []

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let local = elementName.split(separator: ":").last.map(String.init) ?? elementName
            var attributes: [String: String] = [:]
            for (key, value) in attributeDict { attributes[key.lowercased()] = value }
            let node = XMLNode(name: local.lowercased(), namespaceURI: namespaceURI, attributes: attributes)
            if let parent = stack.last {
                node.parent = parent
                parent.children.append(node)
            } else if root == nil {
                root = node
            }
            stack.append(node)
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            _ = stack.popLast()
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            appendText(string)
        }

        func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
            appendText(String(decoding: CDATABlock, as: UTF8.self))
        }

        private func appendText(_ string: String) {
            guard let parent = stack.last else { return }
            if let last = parent.children.last, let existing = last.text {
                last.text = existing + string
            } else {
                let node = XMLNode(name: "#text", text: string)
                node.parent = parent
                parent.children.append(node)
            }
        }
    }
}

/// Fixes the HTML habits that make XHTML chapters fail strict XML parsing.
public enum XHTMLRepair {
    private static let xmlEntities: Set<String> = ["amp", "lt", "gt", "quot", "apos"]

    public static func repair(_ html: String) -> String {
        var text = html

        // Control characters other than tab and newlines are illegal in XML.
        text = text.replacingOccurrences(of: "[\\u0000-\\u0008\\u000B\\u000C\\u000E-\\u001F]", with: "", options: .regularExpression)

        // A DOCTYPE pointing at an external DTD can't be resolved offline; entities are handled below.
        text = text.replacingOccurrences(of: "<!DOCTYPE[^>]*>", with: "", options: [.regularExpression, .caseInsensitive])

        text = numericEntities(text)

        // Bare ampersands.
        text = text.replacingOccurrences(of: "&(?!(#[0-9]+|#[xX][0-9a-fA-F]+|[A-Za-z][A-Za-z0-9]*);)", with: "&amp;", options: .regularExpression)

        // Void elements written HTML-style.
        text = text.replacingOccurrences(of: "</(br|hr|img|meta|link|input|col|area|base|wbr|source)\\s*>", with: "", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(
            of: "<(br|hr|img|meta|link|input|col|area|base|wbr|source)((?:\\s[^>]*?)?)\\s*(?<!/)>",
            with: "<$1$2/>",
            options: [.regularExpression, .caseInsensitive]
        )
        return text
    }

    /// Named HTML entities become numeric references; unknown names become literal text.
    public static func numericEntities(_ html: String) -> String {
        guard html.contains("&") else { return html }
        return replaceMatches(in: html, pattern: "&([A-Za-z][A-Za-z0-9]*);") { match in
            let name = match[1]
            if xmlEntities.contains(name) { return match[0] }
            if let code = HTMLEntities.codePoints[name] { return "&#\(code);" }
            return "&amp;\(name);"
        }
    }

    private static func replaceMatches(in text: String, pattern: String, _ transform: ([String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let ns = text as NSString
        var result = ""
        var cursor = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            result += ns.substring(with: NSRange(location: cursor, length: match.range.location - cursor))
            let groups = (0 ..< match.numberOfRanges).map { i -> String in
                let range = match.range(at: i)
                return range.location == NSNotFound ? "" : ns.substring(with: range)
            }
            result += transform(groups)
            cursor = match.range.location + match.range.length
        }
        result += ns.substring(from: cursor)
        return result
    }
}

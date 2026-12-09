import Foundation

public enum ChapterParser {
    public static func parse(_ dom: ChapterDOM, resolver: StyleResolver, chapterIndex: Int) -> ChapterContent {
        let builder = ChapterBuilder(dom: dom, resolver: resolver)
        builder.run()
        let title = builder.blocks.first { block in
            if case .heading(let level) = block.kind { return level <= 3 }
            return false
        }.map { $0.runs.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines) }
            ?? dom.root.first { $0.name == "title" }.map { NavParser.collapse($0.textContent) }
        return ChapterContent(
            index: chapterIndex,
            href: dom.resource.href,
            canonicalText: builder.canonical,
            blocks: builder.blocks,
            footnotes: builder.footnotes,
            anchors: builder.anchors,
            title: title?.isEmpty == true ? nil : title
        )
    }

    /// The canonical length without styling or blocks: cheap enough to run on every chapter.
    public static func canonicalLength(of dom: ChapterDOM) -> Int {
        guard let body = dom.body else { return 0 }
        var total = 0
        func visit(_ node: XMLNode, inPre: Bool) {
            if let text = node.text {
                total += canonicalPiece(text, inPre: inPre).utf16.count
                return
            }
            if node.name == "br" || isImage(node) { total += 1 }
            for child in node.children { visit(child, inPre: inPre || node.name == "pre") }
        }
        visit(body, inPre: false)
        return total
    }

    static func canonicalPiece(_ text: String, inPre: Bool) -> String {
        inPre ? text : collapseWhitespace(text)
    }

    static func collapseWhitespace(_ text: String) -> String {
        var result = ""
        result.reserveCapacity(text.utf8.count)
        var inSpace = false
        for scalar in text.unicodeScalars {
            if scalar == " " || scalar == "\t" || scalar == "\n" || scalar == "\r" || scalar == "\u{0C}" {
                if !inSpace { result.append(" ") }
                inSpace = true
            } else {
                result.unicodeScalars.append(scalar)
                inSpace = false
            }
        }
        return result
    }

    static func isImage(_ node: XMLNode) -> Bool {
        node.name == "img" || (node.name == "image" && (node.attribute("xlink:href") ?? node.attribute("href")) != nil)
    }
}

private final class ChapterBuilder {
    struct Context {
        var style: ComputedStyle
        var kind: BlockKind
        var id: String?
        var indentLeft: Double
        var indentRight: Double
        var emitted = false
    }

    let dom: ChapterDOM
    let resolver: StyleResolver
    var canonical = ""
    var canonicalCount = 0
    var blocks: [Block] = []
    var footnotes: [String: Footnote] = [:]
    var anchors: [String: Int] = [:]
    private var contexts: [Context] = []
    private var runs: [InlineRun] = []
    private var pendingBreak = false

    private static let footnoteTypes: Set<String> = ["footnote", "endnote", "rearnote", "doc-footnote", "doc-endnote", "doc-rearnote"]

    init(dom: ChapterDOM, resolver: StyleResolver) {
        self.dom = dom
        self.resolver = resolver
    }

    func run() {
        guard let body = dom.body else { return }
        var htmlStyle = ComputedStyle.root
        if let html = body.parent {
            htmlStyle = resolver.style(for: html, parent: .root)
        }
        let bodyStyle = resolver.style(for: body, parent: htmlStyle)
        contexts = [Context(style: bodyStyle, kind: .paragraph, id: nil, indentLeft: bodyStyle.marginLeft + bodyStyle.paddingLeft, indentRight: bodyStyle.marginRight + bodyStyle.paddingRight)]
        if let id = body.id { anchors[id] = 0 }
        for child in body.children {
            walk(child, parentStyle: bodyStyle, inPre: false, hidden: bodyStyle.display == .none, link: nil, isNoteRef: false)
        }
        flush()
    }

    private func appendCanonical(_ piece: String) -> NSRange {
        let start = canonicalCount
        canonical += piece
        let length = piece.utf16.count
        canonicalCount += length
        return NSRange(location: start, length: length)
    }

    private func walk(_ node: XMLNode, parentStyle: ComputedStyle, inPre: Bool, hidden: Bool, link: String?, isNoteRef: Bool) {
        if let text = node.text {
            let piece = ChapterParser.canonicalPiece(text, inPre: inPre)
            let range = appendCanonical(piece)
            guard !hidden, !piece.isEmpty else { return }
            addText(piece, range: range, style: parentStyle, link: link, isNoteRef: isNoteRef, preserve: inPre)
            return
        }

        let style = resolver.style(for: node, parent: parentStyle)
        if let id = node.id, anchors[id] == nil { anchors[id] = canonicalCount }
        let hiddenHere = hidden || style.display == .none

        if node.name == "br" {
            let range = appendCanonical("\n")
            if !hiddenHere {
                // A line break inside the paragraph, not a new paragraph.
                runs.append(InlineRun(text: "\u{2028}", canonicalRange: range, style: style, link: link, isNoteRef: isNoteRef, image: nil))
            }
            return
        }
        if ChapterParser.isImage(node) {
            let range = appendCanonical("\u{FFFC}")
            guard !hiddenHere, let src = node.attribute("src") ?? node.attribute("xlink:href") ?? node.attribute("href") else { return }
            let ref = ImageRef(
                href: ZipContainer.resolve(href: src, relativeTo: dom.basePath),
                alt: node.attribute("alt"),
                width: style.width ?? node.attribute("width").flatMap(CSSLength.parse),
                height: style.height ?? node.attribute("height").flatMap(CSSLength.parse)
            )
            runs.append(InlineRun(text: "\u{FFFC}", canonicalRange: range, style: style, link: link, isNoteRef: false, image: ref))
            return
        }
        if node.name == "hr" {
            if !hiddenHere {
                flush()
                let ctx = contexts.last!
                var ruleStyle = style
                ruleStyle.marginLeft = ctx.indentLeft
                ruleStyle.marginRight = ctx.indentRight
                blocks.append(Block(kind: .rule, style: ruleStyle, runs: [], canonicalRange: NSRange(location: canonicalCount, length: 0), breakBefore: takeBreak(style.breakBefore), breakAfter: style.breakAfter, id: node.id))
                if style.breakAfter { pendingBreak = true }
            }
            return
        }

        var childLink = link
        var childNoteRef = isNoteRef
        if node.name == "a", let href = node.attribute("href") ?? node.attribute("xlink:href") {
            childLink = resolveLink(href)
            let types = node.semanticTypes
            childNoteRef = types.contains("noteref") || types.contains("doc-noteref")
        }
        let childInPre = inPre || node.name == "pre"

        // Footnote asides leave the flow and are kept for popovers. Endnotes in lists or
        // sections stay in the flow: they're a chapter of their own that readers page through.
        if let id = node.id, node.name == "aside", !node.semanticTypes.isDisjoint(with: Self.footnoteTypes) {
            flush()
            let savedBlocks = blocks
            let savedBreak = pendingBreak
            blocks = []
            contexts.append(Context(style: style, kind: .paragraph, id: nil, indentLeft: 0, indentRight: 0))
            for child in node.children {
                walk(child, parentStyle: style, inPre: childInPre, hidden: hidden, link: childLink, isNoteRef: childNoteRef)
            }
            flush()
            contexts.removeLast()
            footnotes[id] = Footnote(id: id, blocks: blocks)
            blocks = savedBlocks
            pendingBreak = savedBreak
            return
        }

        switch style.display {
        case .block, .listItem, .table, .tableRow:
            if hiddenHere {
                for child in node.children {
                    walk(child, parentStyle: style, inPre: childInPre, hidden: true, link: childLink, isNoteRef: childNoteRef)
                }
                return
            }
            flush()
            if style.breakBefore { pendingBreak = true }
            let parent = contexts.last!
            let context = Context(
                style: style,
                kind: kind(for: node, style: style),
                id: node.id,
                indentLeft: parent.indentLeft + style.marginLeft + style.paddingLeft,
                indentRight: parent.indentRight + style.marginRight + style.paddingRight
            )
            contexts.append(context)
            for child in node.children {
                walk(child, parentStyle: style, inPre: childInPre, hidden: false, link: childLink, isNoteRef: childNoteRef)
            }
            flush()
            contexts.removeLast()
            if style.breakAfter {
                pendingBreak = true
                if !blocks.isEmpty { blocks[blocks.count - 1].breakAfter = true }
            }
        case .tableCell:
            if !hiddenHere, !runs.isEmpty {
                runs.append(InlineRun(text: "\t", canonicalRange: NSRange(location: canonicalCount, length: 0), style: style, link: nil, isNoteRef: false, image: nil))
            }
            for child in node.children {
                walk(child, parentStyle: style, inPre: childInPre, hidden: hiddenHere, link: childLink, isNoteRef: childNoteRef)
            }
        case .inline, .none:
            for child in node.children {
                walk(child, parentStyle: style, inPre: childInPre, hidden: hiddenHere, link: childLink, isNoteRef: childNoteRef)
            }
        }
    }

    private func takeBreak(_ own: Bool) -> Bool {
        let value = pendingBreak || own
        pendingBreak = false
        return value
    }

    private func addText(_ piece: String, range: NSRange, style: ComputedStyle, link: String?, isNoteRef: Bool, preserve: Bool) {
        var text = piece
        var range = range
        if !preserve {
            // Collapse spaces across runs: no space at the start of a block or after a space.
            let previous = runs.last?.text.last
            if text.hasPrefix(" "), previous == nil || previous == " " || previous == "\u{2028}" || previous == "\t" {
                text.removeFirst()
                range.location += 1
                range.length -= 1
            }
        }
        guard !text.isEmpty else { return }
        runs.append(InlineRun(text: text, canonicalRange: range, style: style, link: link, isNoteRef: isNoteRef, image: nil))
    }

    private func kind(for node: XMLNode, style: ComputedStyle) -> BlockKind {
        switch node.name {
        case "h1": return .heading(1)
        case "h2": return .heading(2)
        case "h3": return .heading(3)
        case "h4": return .heading(4)
        case "h5": return .heading(5)
        case "h6": return .heading(6)
        case "pre": return .preformatted
        default: break
        }
        if style.display == .tableRow { return .tableRow }
        if style.display == .listItem { return .listItem(marker: marker(for: node, style: style)) }
        return .paragraph
    }

    private func marker(for node: XMLNode, style: ComputedStyle) -> String {
        let siblings = node.parent?.elementChildren.filter { $0.name == "li" } ?? [node]
        let position = (siblings.firstIndex { $0 === node } ?? 0)
        let start = node.parent?.attribute("start").flatMap(Int.init) ?? 1
        let n = start + position
        switch style.listStyle {
        case .none: return ""
        case .disc: return "•"
        case .circle: return "◦"
        case .square: return "▪"
        case .decimal: return "\(n)."
        case .lowerAlpha: return Self.alpha(n).lowercased() + "."
        case .upperAlpha: return Self.alpha(n) + "."
        case .lowerRoman: return Self.roman(n).lowercased() + "."
        case .upperRoman: return Self.roman(n) + "."
        }
    }

    static func alpha(_ n: Int) -> String {
        var n = max(1, n)
        var result = ""
        while n > 0 {
            n -= 1
            result = String(UnicodeScalar(UInt8(65 + n % 26))) + result
            n /= 26
        }
        return result
    }

    static func roman(_ n: Int) -> String {
        let table: [(Int, String)] = [(1000, "M"), (900, "CM"), (500, "D"), (400, "CD"), (100, "C"), (90, "XC"), (50, "L"), (40, "XL"), (10, "X"), (9, "IX"), (5, "V"), (4, "IV"), (1, "I")]
        var n = max(1, min(n, 3999))
        var result = ""
        for (value, symbol) in table {
            while n >= value {
                result += symbol
                n -= value
            }
        }
        return result
    }

    private func resolveLink(_ href: String) -> String {
        let lower = href.lowercased()
        if lower.hasPrefix("http:") || lower.hasPrefix("https:") || lower.hasPrefix("mailto:") { return href }
        let fragment = ZipContainer.fragment(of: href)
        let path = href.hasPrefix("#") ? dom.basePath : ZipContainer.resolve(href: href, relativeTo: dom.basePath)
        return fragment.map { "\(path)#\($0)" } ?? path
    }

    func flush() {
        defer { runs = [] }
        // Trim trailing spaces from the end of the block.
        while let last = runs.last, !last.isGenerated, last.image == nil, last.text.hasSuffix(" ") || last.text.hasSuffix("\u{2028}") {
            var trimmed = last
            trimmed.text.removeLast()
            trimmed.canonicalRange.length -= 1
            runs.removeLast()
            if !trimmed.text.isEmpty { runs.append(trimmed) }
        }
        while let first = runs.first, first.isGenerated { runs.removeFirst() }
        guard !runs.isEmpty, var context = contexts.last else { return }

        var style = context.style
        style.marginLeft = context.indentLeft
        style.marginRight = context.indentRight
        var kind = context.kind
        if context.emitted {
            if case .listItem = kind { kind = .paragraph }
            style.marginTop = 0
        }
        let visible = runs.filter { !($0.text.trimmingCharacters(in: .whitespaces).isEmpty && $0.image == nil) }
        if !visible.isEmpty, visible.allSatisfy({ $0.image != nil }) { kind = .image }

        let real = runs.filter { !$0.isGenerated }
        let start = real.first?.canonicalRange.location ?? canonicalCount
        let end = real.last.map { NSMaxRange($0.canonicalRange) } ?? start
        blocks.append(Block(
            kind: kind,
            style: style,
            runs: runs,
            canonicalRange: NSRange(location: start, length: end - start),
            breakBefore: takeBreak(false),
            breakAfter: false,
            id: context.emitted ? nil : context.id
        ))
        context.emitted = true
        contexts[contexts.count - 1] = context
    }
}

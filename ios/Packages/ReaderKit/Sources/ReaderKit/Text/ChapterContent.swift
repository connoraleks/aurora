import Foundation

public struct ImageRef: Hashable {
    /// Zip path.
    public let href: String
    public let alt: String?
    public let width: CSSLength?
    public let height: CSSLength?
}

/// A stretch of text with one style. `text` is what's shown; `canonicalRange` is where it sits
/// in the chapter's canonical text. For text from the book the two have the same length;
/// generated text (list markers, cell separators) has an empty canonical range.
public struct InlineRun: Hashable {
    public var text: String
    public var canonicalRange: NSRange
    public var style: ComputedStyle
    /// Zip path plus "#fragment" for links inside the book, or an absolute URL.
    public var link: String?
    public var isNoteRef: Bool
    public var image: ImageRef?

    public var isGenerated: Bool { canonicalRange.length == 0 && !text.isEmpty }
}

public enum BlockKind: Hashable {
    case paragraph
    case heading(Int)
    case listItem(marker: String)
    case image
    case rule
    case preformatted
    case tableRow
}

public struct Block: Hashable {
    public var kind: BlockKind
    /// The block element's style, with `marginLeft`/`marginRight` holding the total indent
    /// from all enclosing blocks.
    public var style: ComputedStyle
    public var runs: [InlineRun]
    public var canonicalRange: NSRange
    public var breakBefore: Bool
    public var breakAfter: Bool
    public var id: String?
}

public struct Footnote: Hashable {
    public let id: String
    public let blocks: [Block]
}

/// A chapter reduced to blocks of styled runs, plus its canonical text.
///
/// Canonical text is the contract positions are stored against, so it depends only on
/// the EPUB: the text nodes of `<body>` in document order, each with runs of whitespace
/// collapsed to one space (kept as-is inside `<pre>`), "\n" for each `<br>`, U+FFFC for each
/// image, and nothing generated. Hidden elements and footnotes still count.
public struct ChapterContent {
    public let index: Int
    public let href: String
    public let canonicalText: String
    public var canonicalLength: Int { canonicalText.utf16.count }
    /// The visible flow, without footnotes or hidden elements.
    public let blocks: [Block]
    public let footnotes: [String: Footnote]
    /// Element id -> canonical offset where the element starts.
    public let anchors: [String: Int]
    public let title: String?
}

public extension ChapterContent {
    /// Stands in for a chapter that couldn't be parsed: one generated paragraph and no
    /// canonical text, so positions and progress treat the chapter as empty.
    static func notice(_ message: String, index: Int, href: String) -> ChapterContent {
        let none = NSRange(location: 0, length: 0)
        let run = InlineRun(text: message, canonicalRange: none, style: .root, link: nil, isNoteRef: false, image: nil)
        let block = Block(kind: .paragraph, style: .root, runs: [run], canonicalRange: none, breakBefore: false, breakAfter: false, id: nil)
        return ChapterContent(index: index, href: href, canonicalText: "", blocks: [block], footnotes: [:], anchors: [:], title: nil)
    }
}

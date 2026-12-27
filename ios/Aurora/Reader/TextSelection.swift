import ReaderKit
import UIKit

/// The colours a highlight can be: your theme's, which follows the theme when you change it, or
/// one that stays what it is.
enum HighlightColour: String, CaseIterable, Identifiable, Codable {
    case theme, yellow, green, blue, pink, purple

    var id: String { rawValue }
    var label: String { rawValue.capitalized }

    /// The wash behind the text. Dark pages keep their light text, so the wash is deeper there.
    @MainActor
    func fill(on page: ReaderTheme) -> UIColor {
        switch (self, page.isDark) {
        case (.theme, _): ReaderAccent.highlight(on: page)
        case (.yellow, false): .hex(0xFFD84D, 0.55)
        case (.yellow, true): .hex(0xC9A227, 0.5)
        case (.green, false): .hex(0x8EDB8E, 0.55)
        case (.green, true): .hex(0x3F9A50, 0.5)
        case (.blue, false): .hex(0x8CC8FF, 0.55)
        case (.blue, true): .hex(0x2F78C8, 0.55)
        case (.pink, false): .hex(0xFFA3C4, 0.55)
        case (.pink, true): .hex(0xB8457A, 0.55)
        case (.purple, false): .hex(0xC9A8F5, 0.55)
        case (.purple, true): .hex(0x7B5EA7, 0.6)
        }
    }

    /// A solid dot for menus and lists.
    var swatch: UIColor {
        switch self {
        case .theme:
            guard let accent = AppThemeStore.shared.theme?.resolvedAccent else { return Theme.UI.accent }
            return Theme.dynamicColor(light: UIColor(hex: accent.paper), dark: UIColor(hex: accent.night))
        case .yellow: return .hex(0xF2C230)
        case .green: return .hex(0x5CBF6A)
        case .blue: return .hex(0x4E9BEA)
        case .pink: return .hex(0xF06C9B)
        case .purple: return .hex(0x9B7AD8)
        }
    }

    /// Not the key used before highlights could follow the theme ("reader.highlightColour"), so
    /// everyone starts on their theme's.
    static let lastUsedKey = "reader.highlightPick"

    /// The colour the reader picked last, or the theme's; a new highlight uses it.
    static var lastUsed: HighlightColour {
        get { UserDefaults.standard.string(forKey: lastUsedKey).flatMap(HighlightColour.init) ?? .theme }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: lastUsedKey) }
    }
}

/// A saved highlight as the pages need it: where it is and what colour.
struct HighlightSpan: Equatable {
    let id: UUID
    /// Canonical offsets in the chapter, like bookmark positions.
    let range: NSRange
    let colour: HighlightColour
}

/// A highlight on one page.
struct PageHighlight: Equatable {
    let id: UUID
    /// Rendered offsets in the chapter's text.
    let range: NSRange
    let colour: HighlightColour
}

/// Text the reader selected, ready to copy, quote or highlight.
struct SelectedText: Equatable {
    var chapter: Int
    /// Canonical offset and length, like bookmark positions.
    var offset: Int
    var length: Int
    /// The words themselves, tidied (see `QuoteText.clean`).
    var text: String
}

/// The highlights a selection is in, when every word of it is highlighted: what the menu offers
/// Unhighlight, colors and a note for.
struct HighlightedWords: Equatable {
    var ids: [UUID]
    /// Nil when they are not all one color.
    var colour: HighlightColour?
    var hasNote: Bool

    /// A note belongs to one highlight.
    var noteTarget: UUID? { ids.count == 1 ? ids[0] : nil }
}

/// What the reader asked for from the selection menu, for the model to carry out.
enum SelectionAction: Equatable {
    case highlight(SelectedText, HighlightColour)
    /// Take the highlight off these words, leaving the rest of a longer highlight.
    case unhighlight(SelectedText)
    /// Move an existing highlight's ends to the selection.
    case resize(UUID, SelectedText)
    case recolour([UUID], HighlightColour)
    /// Write or change the reader's own note on a highlight.
    case note(UUID)
    /// Keep the passage as a saved quote (synced, shown on the book's page and the profile).
    case saveQuote(SelectedText)
    /// Share the passage as a picture (the share card), without saving it.
    case shareCard(SelectedText)
    /// Leave an emoji on the words for the reader's club.
    case react(SelectedText, String)
    /// Write to the club about the words.
    case comment(SelectedText)
}

/// The arithmetic of a selection, apart from any view, so it can be tested.
enum SelectionMath {
    /// Pressing and dragging selects whole words: everything from the word first pressed to
    /// the word under the finger (or the gap between words there, as an empty range).
    static func extend(anchor: NSRange, to focus: NSRange) -> NSRange {
        let start = min(anchor.location, focus.location)
        let end = max(NSMaxRange(anchor), NSMaxRange(focus))
        return NSRange(location: start, length: end - start)
    }

    /// Dragging a handle: from the end that stays put (`fixed`) to the gap under the finger.
    /// Dragged past the fixed end, the handles swap sides. Never empty: at the fixed end it
    /// keeps the one character on the side the handle started (`movingEnd`: the end handle).
    static func drag(fixed: Int, to index: Int, movingEnd: Bool, length: Int) -> NSRange {
        guard length > 0 else { return NSRange(location: 0, length: 0) }
        let fixed = min(max(0, fixed), length)
        let index = min(max(0, index), length)
        if index == fixed {
            let start = movingEnd ? min(fixed, length - 1) : max(0, fixed - 1)
            return NSRange(location: start, length: 1)
        }
        return NSRange(location: min(fixed, index), length: abs(index - fixed))
    }

    /// The range without white space or line breaks at either end.
    static func trimmed(_ range: NSRange, in text: NSString) -> NSRange {
        var start = max(0, range.location)
        var end = min(NSMaxRange(range), text.length)
        let space = CharacterSet.whitespacesAndNewlines
        func isSpace(_ index: Int) -> Bool {
            guard let scalar = Unicode.Scalar(text.character(at: index)) else { return false }
            return space.contains(scalar)
        }
        while start < end, isSpace(start) { start += 1 }
        while end > start, isSpace(end - 1) { end -= 1 }
        return NSRange(location: start, length: max(0, end - start))
    }

    /// Whether two stretches of a chapter overlap or sit end to end (so highlighting one
    /// next to the other makes one highlight).
    static func touches(_ a: NSRange, _ b: NSRange) -> Bool {
        a.location <= NSMaxRange(b) && b.location <= NSMaxRange(a)
    }

    /// A new highlight takes in the highlights it overlaps or touches, so the same words
    /// are never highlighted twice: the range covering them all, and which of `others`
    /// (by index) it took in.
    static func merged(_ range: NSRange, with others: [NSRange]) -> (range: NSRange, absorbed: [Int]) {
        var range = range
        var absorbed: [Int] = []
        // Taking one in can bring the passage up against another: go round again.
        var grew = true
        while grew {
            grew = false
            for (index, other) in others.enumerated() where !absorbed.contains(index) && touches(range, other) {
                range = NSUnionRange(range, other)
                absorbed.append(index)
                grew = true
            }
        }
        return (range, absorbed.sorted())
    }
}

/// Selected text as words to copy or quote.
enum QuoteText {
    /// Tidies text taken off the page: pictures and soft hyphens dropped, runs of spaces
    /// closed up, each paragraph on its own line.
    static func clean(_ raw: String) -> String {
        let dropped: Set<Character> = ["\u{FFFC}", "\u{00AD}", "\u{200B}"]
        return raw
            .filter { !dropped.contains($0) }
            .split(whereSeparator: \.isNewline)
            .map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
    }

    /// The passage in quotation marks with who wrote it and where:
    /// “Beware; for I am fearless, and therefore powerful.”
    /// Mary Shelley, Frankenstein
    static func quote(_ text: String, title: String, author: String?) -> String {
        let source = [author, title]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
        let passage = "\u{201C}\(text)\u{201D}"
        return source.isEmpty ? passage : "\(passage)\n\(source)"
    }

    /// The selection when it is one word (letters, no spaces), for the word sheet.
    static func singleWord(_ text: String) -> String? {
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !word.isEmpty, word.count <= 40, word.contains(where: \.isLetter),
              !word.contains(where: \.isWhitespace) else { return nil }
        return word
    }
}

/// Draws the selection over the pages: a wash on the selected lines and a handle at each
/// end. It sits above the pages, not in them, so pictures taken of pages for the page curl
/// never include it.
final class SelectionOverlayView: UIView {
    /// The selected lines, in this view's coordinates.
    private(set) var rects: [CGRect] = []
    /// The line the selection starts on and the line it ends on, when those ends are on
    /// screen (a selection can run on from the page before or onto the next).
    private(set) var startLine: CGRect?
    private(set) var endLine: CGRect?
    var tint: UIColor = .systemBlue { didSet { setNeedsDisplay() } }
    /// The wash is stronger on dark pages, where a faint one disappears.
    var washAlpha: CGFloat = 0.22 { didSet { setNeedsDisplay() } }

    static let dotRadius: CGFloat = 5.5

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
        isAccessibilityElement = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(rects: [CGRect], startLine: CGRect?, endLine: CGRect?) {
        self.rects = rects
        self.startLine = startLine
        self.endLine = endLine
        accessibilityElements = [(false, "Start of selection"), (true, "End of selection")].compactMap { end, label in
            grabZone(end: end).map { zone in
                let handle = UIAccessibilityElement(accessibilityContainer: self)
                handle.accessibilityLabel = label
                handle.accessibilityHint = "Double tap, hold and drag to change what's selected"
                handle.accessibilityFrameInContainerSpace = zone
                return handle
            }
        }
        setNeedsDisplay()
    }

    /// Everything selected on screen, for placing the menu.
    var bounding: CGRect? {
        guard var box = rects.first else { return nil }
        for rect in rects.dropFirst() { box = box.union(rect) }
        return box
    }

    /// The bar of the start handle: the leading edge of the first line.
    var startBar: CGRect? {
        startLine.map { CGRect(x: $0.minX - 1, y: $0.minY - 1, width: 2, height: $0.height + 2) }
    }

    /// The bar of the end handle: the trailing edge of the last line.
    var endBar: CGRect? {
        endLine.map { CGRect(x: $0.maxX - 1, y: $0.minY - 1, width: 2, height: $0.height + 2) }
    }

    /// Where a finger can take hold of a handle: the bar, its dot, and room around them.
    func grabZone(end: Bool) -> CGRect? {
        guard let bar = end ? endBar : startBar else { return nil }
        let dot = Self.dotRadius * 2
        let whole = end
            ? CGRect(x: bar.minX, y: bar.minY, width: bar.width, height: bar.height + dot)
            : CGRect(x: bar.minX, y: bar.minY - dot, width: bar.width, height: bar.height + dot)
        return whole.insetBy(dx: -22, dy: -10)
    }

    override func draw(_ rect: CGRect) {
        guard !rects.isEmpty else { return }
        tint.withAlphaComponent(washAlpha).setFill()
        for line in rects {
            UIBezierPath(roundedRect: line.insetBy(dx: -1.5, dy: -1), cornerRadius: 2.5).fill()
        }
        tint.setFill()
        let radius = Self.dotRadius
        if let bar = startBar {
            UIBezierPath(rect: bar).fill()
            UIBezierPath(ovalIn: CGRect(x: bar.midX - radius, y: bar.minY - radius * 2 + 1, width: radius * 2, height: radius * 2)).fill()
        }
        if let bar = endBar {
            UIBezierPath(rect: bar).fill()
            UIBezierPath(ovalIn: CGRect(x: bar.midX - radius, y: bar.maxY - 1, width: radius * 2, height: radius * 2)).fill()
        }
    }
}

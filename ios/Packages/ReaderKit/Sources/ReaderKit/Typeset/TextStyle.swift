import Foundation

public enum LayoutMode: String, Codable, Hashable {
    /// The book's own typography (fonts, sizes, spacing), like Apple Books' "Original".
    case publisher
    /// Aurora's typography: the reader's font, size and spacing, keeping only the book's structure.
    case aurora
}

/// The reader's typography choices.
public struct TextStyle: Hashable, Codable {
    public var mode: LayoutMode = .publisher
    /// Font family in Aurora layout; nil means the system serif (New York).
    public var fontFamily: String?
    /// Scales every size, 0.7–2.5.
    public var sizeScale: Double = 1
    /// Multiple of the font's natural line height in Aurora layout (and when a book sets none).
    public var lineHeight: Double = 1.15
    /// Multiple of the standard page margin.
    public var margins: Double = 1
    public var justified = false
    public var hyphenate = true
    public var bold = false
    /// Body size in Aurora layout, in points.
    public var baseSize: Double = 17

    public init() {}
}

/// Page colours.
public struct ReaderTheme: Hashable {
    public var text: RGBA
    public var background: RGBA
    public var link: RGBA
    public var isDark: Bool

    public init(text: RGBA, background: RGBA, link: RGBA, isDark: Bool) {
        self.text = text
        self.background = background
        self.link = link
        self.isDark = isDark
    }

    public static let paper = ReaderTheme(text: RGBA(hex: 0x1A1A1A), background: RGBA(hex: 0xFFFFFF), link: RGBA(hex: 0x1F5FBF), isDark: false)
    public static let sepia = ReaderTheme(text: RGBA(hex: 0x5B4636), background: RGBA(hex: 0xFAF4E8), link: RGBA(hex: 0x7A4A1A), isDark: false)
    public static let night = ReaderTheme(text: RGBA(hex: 0xE6E6E6), background: RGBA(hex: 0x000000), link: RGBA(hex: 0x8AB4F8), isDark: true)
}

public extension NSAttributedString.Key {
    /// On a footnote reference: the footnote's element id.
    static let readerNoteRef = NSAttributedString.Key("aurora.reader.noteRef")
    /// On a heading's text: it opens what follows, so a page never squeezes it in at its foot.
    static let readerHeading = NSAttributedString.Key("aurora.reader.heading")
}

/// Supplies the book's images to the typesetter.
public protocol ImageProvider {
    func image(href: String) -> PlatformImage?
}

extension EPUBDocument: ImageProvider {}

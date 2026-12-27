import Foundation
import ReaderKit

/// How the reader looks: layout, appearance, typeface, size, spacing. Saved on the device
/// and turned into ReaderKit's `TextStyle` and `ReaderTheme`.
struct ReaderPreferences: Codable, Equatable {
    enum Appearance: String, Codable, CaseIterable, Identifiable {
        case system, paper, sepia, night
        var id: String { rawValue }
        var label: String {
            switch self {
            case .system: return "Auto"
            case .paper: return "Paper"
            case .sepia: return "Sepia"
            case .night: return "Night"
            }
        }
    }

    /// The typeface in Aurora layout. (`publisher` is kept as the raw value of the default so
    /// settings saved before the native reader still load.)
    enum Typeface: String, Codable, CaseIterable, Identifiable {
        case publisher, serif, sans, dyslexic
        var id: String { rawValue }
        var label: String {
            switch self {
            case .publisher: return "New York"
            case .serif: return "Iowan"
            case .sans: return "Helvetica"
            case .dyslexic: return "OpenDyslexic"
            }
        }

        /// Nil means the system serif (New York).
        var family: String? {
            switch self {
            case .publisher: return nil
            case .serif: return "Iowan Old Style"
            case .sans: return "Helvetica Neue"
            case .dyslexic: return "OpenDyslexic"
            }
        }
    }

    /// Publisher keeps the book's own typography; Aurora uses the choices below.
    var layoutMode: LayoutMode = .publisher
    var appearance: Appearance = .system
    var typeface: Typeface = .publisher
    /// 0.7–2.5, where 1 is the book's (or Aurora's) normal size.
    var fontSize: Double = 1.0
    /// 1.0–2.0, multiplying Aurora's normal line height.
    var lineHeight: Double = 1.0
    /// Page margins, 0.5–2.0.
    var margins: Double = 1.0
    var justify = false
    /// Page curl (like Apple Books) or a plain slide.
    var pageTurn: PageTurn = .curl
    /// Two facing pages when the screen is wide (unfolded, landscape).
    var spreads = true
    /// Unused since the native reader (paged only for now); kept so saved settings decode.
    var scroll = false
    var keepAwake = true
    /// Make The Story So Far ahead of time while reading (phones with Apple Intelligence).
    var prepareRecaps = true
    /// Book mode on a foldable: the cover when folded, the page when unfolded.
    var bookMode = true

    static let fontSizeRange = 0.7 ... 2.5
    /// 10%: one notch of the size slider, and one tap of the arrows beside it.
    static let fontSizeStep = 0.1
    static let lineHeightRange = 1.0 ... 2.0
    static let marginsRange = 0.5 ... 2.0

    /// The size that many steps up (or down, below zero), on a whole step and never past an end.
    static func fontSize(_ size: Double, steppedBy steps: Int) -> Double {
        // Counted in whole steps, so taps don't add up to 1.2000000000000002.
        let perWhole = (1 / fontSizeStep).rounded()
        let stepped = ((size * perWhole).rounded() + Double(steps)) / perWhole
        return min(max(stepped, fontSizeRange.lowerBound), fontSizeRange.upperBound)
    }

    private static let key = "reader.preferences"

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = ReaderPreferences()
        layoutMode = try c.decodeIfPresent(LayoutMode.self, forKey: .layoutMode) ?? defaults.layoutMode
        appearance = try c.decodeIfPresent(Appearance.self, forKey: .appearance) ?? defaults.appearance
        typeface = try c.decodeIfPresent(Typeface.self, forKey: .typeface) ?? defaults.typeface
        fontSize = try c.decodeIfPresent(Double.self, forKey: .fontSize) ?? defaults.fontSize
        lineHeight = try c.decodeIfPresent(Double.self, forKey: .lineHeight) ?? defaults.lineHeight
        margins = try c.decodeIfPresent(Double.self, forKey: .margins) ?? defaults.margins
        justify = try c.decodeIfPresent(Bool.self, forKey: .justify) ?? defaults.justify
        pageTurn = try c.decodeIfPresent(PageTurn.self, forKey: .pageTurn) ?? defaults.pageTurn
        spreads = try c.decodeIfPresent(Bool.self, forKey: .spreads) ?? defaults.spreads
        scroll = try c.decodeIfPresent(Bool.self, forKey: .scroll) ?? defaults.scroll
        keepAwake = try c.decodeIfPresent(Bool.self, forKey: .keepAwake) ?? defaults.keepAwake
        prepareRecaps = try c.decodeIfPresent(Bool.self, forKey: .prepareRecaps) ?? defaults.prepareRecaps
        bookMode = try c.decodeIfPresent(Bool.self, forKey: .bookMode) ?? defaults.bookMode
    }

    static func load(from defaults: UserDefaults = .standard) -> ReaderPreferences {
        guard let data = defaults.data(forKey: key),
              let prefs = try? JSONDecoder().decode(ReaderPreferences.self, from: data)
        else { return ReaderPreferences() }
        return prefs
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    func textStyle() -> TextStyle {
        var style = TextStyle()
        style.mode = layoutMode
        style.fontFamily = typeface.family
        style.sizeScale = fontSize
        style.lineHeight = 1.15 * lineHeight
        style.margins = margins
        style.justified = justify
        return style
    }

    func theme(systemIsDark: Bool) -> ReaderTheme {
        switch appearance {
        case .system: return systemIsDark ? .night : .paper
        case .paper: return .paper
        case .sepia: return .sepia
        case .night: return .night
        }
    }
}

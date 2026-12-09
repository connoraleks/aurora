import Foundation
import ReadiumNavigator

/// How the reader looks: appearance, typeface, size, spacing and layout. Saved on the
/// device and translated into Readium's `EPUBPreferences`.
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

    enum Typeface: String, Codable, CaseIterable, Identifiable {
        case publisher, serif, sans, dyslexic
        var id: String { rawValue }
        var label: String {
            switch self {
            case .publisher: return "Book's own"
            case .serif: return "Serif"
            case .sans: return "Sans"
            case .dyslexic: return "OpenDyslexic"
            }
        }

        var family: FontFamily? {
            switch self {
            case .publisher: return nil
            case .serif: return .iowanOldStyle
            case .sans: return .helveticaNeue
            case .dyslexic: return .openDyslexic
            }
        }
    }

    var appearance: Appearance = .system
    var typeface: Typeface = .publisher
    /// 0.7–2.5, where 1 is the publisher's size.
    var fontSize: Double = 1.0
    /// 1.0–2.0 line height; 1.0 keeps the publisher's.
    var lineHeight: Double = 1.0
    /// Page margins, 0.5–2.0.
    var margins: Double = 1.0
    var scroll = false
    var keepAwake = true

    static let fontSizeRange = 0.7 ... 2.5
    static let lineHeightRange = 1.0 ... 2.0
    static let marginsRange = 0.5 ... 2.0

    private static let key = "reader.preferences"

    static func load(from defaults: UserDefaults = .standard) -> ReaderPreferences {
        guard let data = defaults.data(forKey: key),
              let prefs = try? JSONDecoder().decode(ReaderPreferences.self, from: data)
        else { return ReaderPreferences() }
        return prefs
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.key) }
    }

    func readiumTheme(systemIsDark: Bool) -> ReadiumNavigator.Theme {
        switch appearance {
        case .system: return systemIsDark ? .dark : .light
        case .paper: return .light
        case .sepia: return .sepia
        case .night: return .dark
        }
    }

    /// Readium applies line height only once publisher styles are off, so they're
    /// turned off when the reader changes typeface or spacing.
    func epubPreferences(systemIsDark: Bool) -> EPUBPreferences {
        let customTypography = typeface != .publisher || lineHeight != 1.0
        return EPUBPreferences(
            fontFamily: typeface.family,
            fontSize: fontSize,
            lineHeight: customTypography ? lineHeight * 1.3 : nil,
            pageMargins: margins,
            publisherStyles: customTypography ? false : nil,
            scroll: scroll,
            theme: readiumTheme(systemIsDark: systemIsDark)
        )
    }
}

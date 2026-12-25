import Foundation

/// Your app theme as the widgets draw it, for the "My theme" background (thread "Make widgets
/// match your app theme", 2026-12-17).
///
/// The app works the colors out (WidgetThemeSync, from AppTheme's rules) and writes them to the
/// App Group whenever your theme changes, so the widget extension only draws finished colors.
/// Widgets are always on a dark tile, so these are your theme's Night tones, made readable there:
/// the wash is your backdrop's colors laid over the widget's night only as strongly as keeps the
/// faintest widget text at 4.5:1, and the accent is fitted to read on every one of them.
/// Nil (no file) means the app's own look: no theme, the default theme, or "Use it across the
/// app" switched off. Then "My theme" shows the app's own Night glow.
struct WidgetAppTheme: Codable, Equatable {
    enum Backdrop: String, Codable {
        /// The app's own aurora glow (theme "Book Worms", or only the accent or font changed).
        case glow
        /// The book's cover art (theme "Book cover"), as the Cover color background.
        case cover
        /// Your backdrop's colors.
        case wash
    }

    var backdrop: Backdrop
    /// "#rrggbb", top left to bottom right, already mixed over the widget's night. Empty unless `wash`.
    var wash: [String]
    /// Your accent, fitted to read on the wash; nil keeps the app's own amber.
    var accent: String?
    /// A lighter tone of the accent, for the end of progress bars (the app's accent hover).
    var accentHover: String?
    /// Your backdrop's main color and your accent as picked, not toned for text: what the Bookshelf
    /// widget paints its wall and its board with. Nil for the app's own (Book Worms and Book cover
    /// have no main color), and in a file from an older build until the app next opens.
    var mainColor: String?
    var accentColor: String?

    /// The app's own amber, for a theme (or no theme) that keeps it.
    static let amber = "#f0b768"
}

#if DEBUG
extension WidgetAppTheme {
    /// Themes for the preview renderer (scripts/WidgetPreviews.swift), which runs without the
    /// app. WidgetThemeTests checks each one is exactly what WidgetThemeSync makes for its theme.
    static let previewNightSky = WidgetAppTheme(backdrop: .wash, wash: ["#222136", "#141527", "#0e0f1c", "#221c36"],
                                                accent: "#b7a2e3", accentHover: "#c4b3e8",
                                                mainColor: "#3b3a6b", accentColor: "#b7a2e3")
    static let previewSunset = WidgetAppTheme(backdrop: .wash, wash: ["#45311e", "#3f211e", "#2c1b26"],
                                              accent: "#efa198", accentHover: "#f2b2ab",
                                              mainColor: "#f2a65a", accentColor: "#ec8d82")
    static let previewMeadow = WidgetAppTheme(backdrop: .wash, wash: ["#252e1f", "#1a231a", "#3a351f"],
                                              accent: "#93c4a0", accentHover: "#a6cfb1",
                                              mainColor: "#6f9a5e", accentColor: "#93c4a0")
    /// Custom: the default custom backdrop (#2f6f73) and accent (#5b8def).
    static let previewCustom = WidgetAppTheme(backdrop: .wash, wash: ["#293737", "#192c2c", "#131f1f"],
                                              accent: "#97b7f5", accentHover: "#aac4f7",
                                              mainColor: "#2f6f73", accentColor: "#5b8def")
    /// Colors somebody picked: a deep teal page, and a pale cream one.
    static let previewTeal = WidgetAppTheme(backdrop: .wash, wash: ["#21393f", "#092932", "#091d23"],
                                            accent: "#c1fffe", accentHover: "#ccfffe",
                                            mainColor: "#005871", accentColor: "#c1fffe")
    static let previewCream = WidgetAppTheme(backdrop: .wash, wash: ["#383430", "#38332d", "#282520"],
                                             accent: "#e4a68c", accentHover: "#e9b6a1",
                                             mainColor: "#f5e6c8", accentColor: "#a24b26")
}
#endif

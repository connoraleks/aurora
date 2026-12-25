import Foundation

/// Your app theme as the widgets draw it, for the "My theme" background (thread "Make widgets
/// match your app theme", 2026-12-17).
///
/// The app works the colors out (WidgetThemeSync, from AppTheme's rules) and writes them to the
/// App Group whenever your theme changes, so the widget extension only draws finished colors.
/// A widget on "My theme" looks like the app's page (Connor, 2026-12-25): a color you picked is
/// drawn as picked, with light or dark text by the color alone, and a ready-made theme has the
/// colors its page has on Night. The words' tones are worked out for those colors under the light
/// iOS lays over a widget (`ShelfWall.sheen`).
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
    /// "#rrggbb": a color you picked, top to bottom (two), or a ready-made theme's page, corner to
    /// corner (three or more). Widgets draw the first and the last (`wall`). Empty unless `wash`.
    var wash: [String]
    /// Your accent, fitted to read on the wash; nil keeps the app's own amber.
    var accent: String?
    /// A lighter tone of the accent, for the end of progress bars (the app's accent hover).
    var accentHover: String?
    /// Your backdrop's main color and your accent as picked, not toned for text: what the Bookshelf
    /// widget paints its board with, and its wall in the accent. Nil for the app's own (Book Worms and Book cover
    /// have no main color), and in a file from an older build until the app next opens.
    var mainColor: String?
    var accentColor: String?
    /// What's drawn over `wash`. Nil without one, and in a file from an older build until the app
    /// next opens: its wash was dark enough for the widgets' own cream.
    var page: Page?

    struct Page: Codable, Equatable {
        /// Words, and how much of that ink the quieter ones need.
        var ink: String
        var muted: Double
        /// Dark ink on a light page.
        var isLight: Bool
        /// Behind stats and buttons: this much black or white over the page.
        var tile: String
        var tileShare: Double
        /// The app's green and streak colors, as they show on this page.
        var week: String
        var streak: String
    }

    /// The page as a plain wall, top to bottom. Every widget on My app theme draws this one, so they
    /// match side by side (Connor, 2026-12-25).
    var wall: ShelfWall? {
        guard backdrop == .wash, let top = wash.first, let bottom = wash.last else { return nil }
        let ink = page?.ink ?? "#f4efe4"
        return ShelfWall(top: top, bottom: bottom, ink: ink, inkMuted: ink, isLight: page?.isLight ?? false)
    }

    /// The Bookshelf's "My app theme's main color". A color you picked is the page already. A
    /// ready-made theme's color is much paler as picked than on its page, so that's the page too.
    var mainWall: ShelfWall? { wall ?? ShelfWall.painted(mainColor) }

    /// The app's own amber, for a theme (or no theme) that keeps it.
    static let amber = "#f0b768"
}

#if DEBUG
extension WidgetAppTheme {
    /// Themes for the preview renderer (scripts/WidgetPreviews.swift), which runs without the
    /// app. WidgetThemeTests checks each one is exactly what WidgetThemeSync makes for its theme.
    static let previewNightSky = WidgetAppTheme(backdrop: .wash, wash: ["#302f53", "#181a3a", "#0f1127", "#2f2653"],
                                       accent: "#c0aee7", accentHover: "#cbbdeb", mainColor: "#3b3a6b", accentColor: "#b7a2e3",
                                       page: Page(ink: "#f4efe4", muted: 0.7, isLight: false, tile: "#000000", tileShare: 0.16, week: "#5cb073", streak: "#f28b7d"))
    static let previewSunset = WidgetAppTheme(backdrop: .wash, wash: ["#573d24", "#6b342f", "#603554"],
                                       accent: "#f4bdb7", accentHover: "#f6c9c4", mainColor: "#f2a65a", accentColor: "#ec8d82",
                                       page: Page(ink: "#f4efe4", muted: 0.8, isLight: false, tile: "#000000", tileShare: 0.16, week: "#74bc88", streak: "#f39386"))
    static let previewMeadow = WidgetAppTheme(backdrop: .wash, wash: ["#37482e", "#2d4a34", "#484326"],
                                       accent: "#b1d4ba", accentHover: "#bfdcc6", mainColor: "#6f9a5e", accentColor: "#93c4a0",
                                       page: Page(ink: "#f4efe4", muted: 0.82, isLight: false, tile: "#000000", tileShare: 0.16, week: "#74bc88", streak: "#f39386"))
    static let previewRain = WidgetAppTheme(backdrop: .wash, wash: ["#374550", "#25323f", "#3d454c"],
                                       accent: "#afd0ec", accentHover: "#bdd8ef", mainColor: "#5f7d95", accentColor: "#86b8e2",
                                       page: Page(ink: "#f4efe4", muted: 0.82, isLight: false, tile: "#000000", tileShare: 0.16, week: "#74bc88", streak: "#f39386"))
    /// Custom: the default custom backdrop (#2f6f73) and accent (#5b8def).
    static let previewCustom = WidgetAppTheme(backdrop: .wash, wash: ["#326568", "#245558"],
                                       accent: "#d8e4fb", accentHover: "#dfe9fc", mainColor: "#2f6f73", accentColor: "#5b8def",
                                       page: Page(ink: "#fdf8ee", muted: 0.98, isLight: false, tile: "#000000", tileShare: 0.16, week: "#a8d5b4", streak: "#f8bdb5"))
    /// Colors somebody picked: a deep teal page, and a pale cream one.
    static let previewTeal = WidgetAppTheme(backdrop: .wash, wash: ["#0d6078", "#005168"],
                                       accent: "#c1fffe", accentHover: "#ccfffe", mainColor: "#005871", accentColor: "#c1fffe",
                                       page: Page(ink: "#fdf8ee", muted: 0.94, isLight: false, tile: "#000000", tileShare: 0.16, week: "#9dd0ab", streak: "#f7b4ab"))
    static let previewCream = WidgetAppTheme(backdrop: .wash, wash: ["#f6e7cb", "#e1d4b8"],
                                       accent: "#853e1f", accentHover: "#6d3319", mainColor: "#f5e6c8", accentColor: "#a24b26",
                                       page: Page(ink: "#15110f", muted: 0.66, isLight: true, tile: "#000000", tileShare: 0.06, week: "#3b7a4c", streak: "#966119"))
}
#endif

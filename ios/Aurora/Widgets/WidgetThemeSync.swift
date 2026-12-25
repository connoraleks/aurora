import Foundation
import WidgetKit

/// Hands your app theme to the widgets' "My theme" background (see `WidgetAppTheme`).
/// AppThemeStore calls `store` whenever the theme it shows changes, including on sign-out.
enum WidgetThemeSync {
    /// The words on a ready-made theme's page (WidgetTheme.ink).
    static let ink = "#f4efe4"
    /// How much of the ink quieter words show, where that reads; up to all of it.
    static let mutedShare = 0.66
    /// Behind stats: white over a dark page and a little black over a light one, or the other way
    /// around where that would leave the quieter words too faint.
    static let lightTile = 0.09
    static let darkTile = 0.06
    static let swappedTile = 0.16
    /// Bars, rings and symbols (WCAG 1.4.11). Words in the accent have the ink instead.
    static let graphicContrast = 3.0
    /// The accent's other tone (AppThemeStore's accent hover on Night).
    static let hoverMix = 0.18

    /// Works your theme out for the widgets and saves it to the App Group; reloads the widgets
    /// when it changed. Nil (the app's own look) removes it.
    static func store(_ theme: PageTheme?) {
        guard WidgetStore.isAvailable else { return }
        if WidgetStore.writeTheme(make(theme)) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }

    /// The widgets' version of `theme`, or nil for the app's own look.
    static func make(_ theme: PageTheme?) -> WidgetAppTheme? {
        guard let theme, AppTheme.isCustomized(theme) else { return nil }
        let picked = AppTheme.trueColor(theme)
        let main = picked ?? AppTheme.washStops(theme)?.first
        guard let (wash, page) = readablePage(theme) else {
            // The app's own glow or the book's cover, which are dark; cream stays the app's own amber there.
            let base = theme.accent == .custom ? theme.accentColor : theme.accent == .cream ? nil : AppTheme.presetAccents[theme.accent]?.night
            let backdrop: WidgetAppTheme.Backdrop = theme.backdrop == .cover ? .cover : .glow
            guard let base else { return WidgetAppTheme(backdrop: backdrop, wash: [], mainColor: main) }
            let accent = AppTheme.fitAccent(base, .night, [AppTheme.bgNight, AppTheme.mix(AppTheme.bgNight, "#ffffff", lightTile)])
            return WidgetAppTheme(backdrop: backdrop, wash: [], accent: accent, accentHover: AppTheme.mix(accent, "#ffffff", hoverMix),
                                  mainColor: main, accentColor: base)
        }
        let mode: AppTheme.Mode = page.isLight ? .paper : .night
        let resolved = AppTheme.resolveAccent(theme)
        // The accent as the app's page shows it, moved only where iOS's light would leave it too faint.
        let accent = AppTheme.fitAccent(resolved?.page ?? resolved?.night ?? WidgetAppTheme.amber, mode, surfaces(wash, page), min: graphicContrast)
        return WidgetAppTheme(backdrop: .wash, wash: wash, accent: accent, accentHover: AppTheme.mix(accent, page.isLight ? "#000000" : "#ffffff", hoverMix),
                              mainColor: main, accentColor: (theme.accent == .custom ? theme.accentColor : AppTheme.presetAccents[theme.accent]?.night) ?? WidgetAppTheme.amber,
                              page: page)
    }

    /// The app's page in this theme, and the tones that read on it; nil for the app's own glow and Book cover.
    private static func readablePage(_ theme: PageTheme) -> (wash: [String], page: WidgetAppTheme.Page)? {
        let wash: [String]
        var ink = Self.ink, isLight = false
        if let picked = AppTheme.trueColor(theme) {
            // Exactly as the Bookshelf paints a wall of this color, so the two match.
            guard let wall = ShelfWall.painted(picked) else { return nil }
            wash = [wall.top.lowercased(), wall.bottom.lowercased()]
            (ink, isLight) = (wall.ink.lowercased(), wall.isLight)
        } else if let colors = AppTheme.pageColors(theme, .night) {
            wash = colors
        } else {
            return nil
        }
        let mode: AppTheme.Mode = isLight ? .paper : .night
        var page = WidgetAppTheme.Page(ink: ink, muted: mutedShare, isLight: isLight, tile: isLight ? "#000000" : "#ffffff",
                                       tileShare: isLight ? darkTile : lightTile, week: "", streak: "")
        let tiled = lit(wash).map { AppTheme.mix($0, page.tile, page.tileShare) }
        if !tiled.allSatisfy({ reads(ink, 0.8, on: $0) }) {
            (page.tile, page.tileShare) = (isLight ? "#ffffff" : "#000000", swappedTile)
        }
        let surfaces = Self.surfaces(wash, page)
        page.muted = stride(from: 66, to: 100, by: 2).map { Double($0) / 100 }
            .first { share in surfaces.allSatisfy { reads(ink, share, on: $0) } } ?? 1
        // DailyRing.color's green, and its streak color in this mode.
        page.week = AppTheme.fitAccent("#5cb073", mode, surfaces, min: graphicContrast)
        page.streak = AppTheme.fitAccent(isLight ? "#b9781f" : "#f28b7d", mode, surfaces, min: graphicContrast)
        return (wash, page)
    }

    /// The page as drawn, and under the most light iOS lays over a widget.
    static func lit(_ wash: [String]) -> [String] {
        wash.flatMap { [$0, AppTheme.mix($0, "#ffffff", ShelfWall.sheen.top)] }
    }

    /// Everything words and symbols sit on: the page, and the tiles over it.
    static func surfaces(_ wash: [String], _ page: WidgetAppTheme.Page) -> [String] {
        lit(wash).flatMap { [$0, AppTheme.mix($0, page.tile, page.tileShare)] }
    }

    private static func reads(_ ink: String, _ share: Double, on surface: String) -> Bool {
        AppTheme.contrast(AppTheme.mix(surface, ink, share), surface) >= AppTheme.minContrast
    }
}

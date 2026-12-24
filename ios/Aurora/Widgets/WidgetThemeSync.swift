import Foundation
import WidgetKit

/// Hands your app theme to the widgets' "My theme" background (see `WidgetAppTheme`).
/// AppThemeStore calls `store` whenever the theme it shows changes, including on sign-out.
enum WidgetThemeSync {
    /// The widget tile's night (WidgetTheme.bg) and cream ink (WidgetTheme.ink).
    static let widgetBg = AppTheme.bgNight
    static let widgetInk = "#f4efe4"
    /// The faintest text widgets draw (WidgetTheme.inkFaint): cream at 56%.
    static let faintInkAlpha = 0.56
    /// The stat tiles on Book and stats (white at 9% over the background).
    static let tileAlpha = 0.09
    /// How strongly your backdrop's colors fill a widget: up to this, less where the faintest
    /// text would stop reading at 4.5:1, never below the floor.
    static let washMax = 0.45
    static let washMin = 0.12
    /// The accent's lighter tone (AppThemeStore's accent hover on Night).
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
        let stops = AppTheme.washStops(theme)
        let wash: [String] = stops.map { stops in
            let strength = washStrength(stops)
            return stops.map { AppTheme.mix(widgetBg, $0, strength) }
        } ?? []
        let main = theme.backdrop == .custom ? theme.backdropColor : stops?.first
        let backdrop: WidgetAppTheme.Backdrop = !wash.isEmpty ? .wash : theme.backdrop == .cover ? .cover : .glow

        // Cream stays the app's own amber unless your colors are behind it (as resolveAccent).
        var base: String?
        if theme.accent == .custom {
            base = theme.accentColor
        } else if theme.accent != .cream || !wash.isEmpty {
            base = AppTheme.presetAccents[theme.accent]?.night
        }
        guard let base else { return WidgetAppTheme(backdrop: backdrop, wash: wash, mainColor: main) }
        let surfaces = (wash + [widgetBg]).flatMap { [$0, AppTheme.mix($0, "#ffffff", tileAlpha)] }
        let accent = AppTheme.fitAccent(base, .night, surfaces)
        return WidgetAppTheme(backdrop: backdrop, wash: wash, accent: accent, accentHover: AppTheme.mix(accent, "#ffffff", hoverMix),
                              mainColor: main, accentColor: base)
    }

    /// The strongest wash, in steps of 0.01, at which the widgets' faintest text still reads at
    /// 4.5:1 on every one of the backdrop's colors.
    static func washStrength(_ stops: [String]) -> Double {
        var strength = washMax
        while strength > washMin, !reads(stops, strength) {
            strength = (strength * 100 - 1).rounded() / 100
        }
        return max(washMin, strength)
    }

    static func reads(_ stops: [String], _ strength: Double) -> Bool {
        stops.allSatisfy { stop in
            let surface = AppTheme.mix(widgetBg, stop, strength)
            return AppTheme.contrast(AppTheme.mix(surface, widgetInk, faintInkAlpha), surface) >= AppTheme.minContrast
        }
    }
}

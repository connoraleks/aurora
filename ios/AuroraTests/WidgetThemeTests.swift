import XCTest
@testable import Aurora

/// The widgets' "My theme" background: your app theme's colors on a dark widget, readable.
final class WidgetThemeTests: XCTestCase {
    private func theme(_ backdrop: String, _ accent: String, accentColor: String? = nil, backdropColor: String? = nil,
                       font: String = "serif") -> PageTheme {
        PageTheme(rawBackdrop: backdrop, rawAccent: accent, rawFont: font, accentColor: accentColor, backdropColor: backdropColor)
    }

    func testTheAppsOwnLookHasNoWidgetTheme() {
        XCTAssertNil(WidgetThemeSync.make(nil))
        XCTAssertNil(WidgetThemeSync.make(theme("glow", "cream")))
    }

    func testBookCoverKeepsTheCoverLookAndTheAppsAmber() {
        XCTAssertEqual(WidgetThemeSync.make(theme("cover", "cream")), WidgetAppTheme(backdrop: .cover, wash: []))
    }

    func testOnlyAFontChangeKeepsTheGlow() {
        XCTAssertEqual(WidgetThemeSync.make(theme("glow", "cream", font: "rounded")), WidgetAppTheme(backdrop: .glow, wash: []))
    }

    func testAnAccentOnTheAppsGlowIsKept() {
        let made = WidgetThemeSync.make(theme("glow", "sage"))
        XCTAssertEqual(made?.backdrop, .glow)
        XCTAssertEqual(made?.wash, [])
        XCTAssertEqual(made?.accent, "#93c4a0")
    }

    /// The preview renderer draws these without the app; they must be what the app writes.
    func testPreviewThemesMatchWhatTheAppWrites() {
        XCTAssertEqual(WidgetThemeSync.make(theme("night", "lilac")), .previewNightSky)
        XCTAssertEqual(WidgetThemeSync.make(theme("sunset", "rose")), .previewSunset)
        XCTAssertEqual(WidgetThemeSync.make(theme("meadow", "sage")), .previewMeadow)
        XCTAssertEqual(WidgetThemeSync.make(theme("custom", "custom", accentColor: "#5b8def", backdropColor: "#2f6f73")), .previewCustom)
        XCTAssertEqual(WidgetThemeSync.make(theme("custom", "custom", accentColor: "#c1fffe", backdropColor: "#005871")), .previewTeal)
        XCTAssertEqual(WidgetThemeSync.make(theme("custom", "custom", accentColor: "#a24b26", backdropColor: "#f5e6c8")), .previewCream)
    }

    /// The bookshelf paints with the colors as picked, not the ones toned for text.
    func testTheShelfGetsYourColorsAsPicked() {
        let made = WidgetThemeSync.make(theme("custom", "custom", accentColor: "#7a5c00", backdropColor: "#1f3f8f"))
        XCTAssertEqual(made?.mainColor, "#1f3f8f")
        XCTAssertEqual(made?.accentColor, "#7a5c00")
        // The app's amber over your own colors; nothing to pass on for the app's own glow.
        XCTAssertEqual(WidgetThemeSync.make(theme("rain", "cream"))?.accentColor, WidgetAppTheme.amber)
        XCTAssertNil(WidgetThemeSync.make(theme("glow", "sage"))?.mainColor)
        // A theme saved by an older build still opens.
        let old = try? JSONDecoder().decode(WidgetAppTheme.self, from: Data(##"{"backdrop":"wash","wash":["#222136"],"accent":"#b7a2e3"}"##.utf8))
        XCTAssertEqual(old?.accent, "#b7a2e3")
        XCTAssertNil(old?.mainColor)
    }

    /// Every preset and some hard custom colors: the faintest widget text and the accent read at
    /// 4.5:1 on every wash color and on the stat tiles over them.
    func testEveryThemeStaysReadable() {
        var themes = AppTheme.presets.map { theme($0.backdrop.rawValue, $0.accent.rawValue) }
        for backdrop in ["#ffffff", "#000000", "#ffeb3b", "#ff0000", "#f5e6c8", "#2f6f73"] {
            for accent in ["#1a1a1a", "#ffffff", "#5b8def", "#ff0000", "#808080"] {
                themes.append(theme("custom", "custom", accentColor: accent, backdropColor: backdrop))
            }
        }
        for t in themes {
            guard let made = WidgetThemeSync.make(t) else { continue }
            let surfaces = (made.wash + [WidgetThemeSync.widgetBg]).flatMap { [$0, AppTheme.mix($0, "#ffffff", WidgetThemeSync.tileAlpha)] }
            for surface in made.wash {
                let faint = AppTheme.mix(surface, WidgetThemeSync.widgetInk, WidgetThemeSync.faintInkAlpha)
                XCTAssertGreaterThanOrEqual(AppTheme.contrast(faint, surface), 4.5, "\(t) faint text on \(surface)")
            }
            if let accent = made.accent {
                for surface in surfaces {
                    XCTAssertGreaterThanOrEqual(AppTheme.contrast(accent, surface), 4.5, "\(t) accent \(accent) on \(surface)")
                }
            }
        }
    }

    func testWashIsAsStrongAsReadabilityAllows() {
        // Night sky is dark enough to wash at full strength; Sunset's bright orange is held back.
        XCTAssertEqual(WidgetThemeSync.washStrength(AppTheme.backdropStops[.night]!), WidgetThemeSync.washMax)
        XCTAssertLessThan(WidgetThemeSync.washStrength(AppTheme.backdropStops[.sunset]!), 0.3)
    }
}

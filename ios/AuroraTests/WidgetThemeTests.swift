import XCTest
@testable import Aurora

/// The widgets' "My theme" background: the app's own page, readable under iOS's light.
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
        XCTAssertEqual(WidgetThemeSync.make(theme("rain", "sky")), .previewRain)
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

    /// Widgets show what the app does: a color you picked with the ink that reads on it, exactly as
    /// the Bookshelf paints it, and a ready-made theme's own page.
    func testWidgetsShowTheAppsPage() throws {
        for color in ["#005871", "#f5e6c8", "#2f6f73", "#1f3f8f"] {
            let made = try XCTUnwrap(WidgetThemeSync.make(theme("custom", "cream", backdropColor: color)))
            let wall = try XCTUnwrap(ShelfWall.painted(color))
            XCTAssertEqual(made.wash, [wall.top.lowercased(), wall.bottom.lowercased()], color)
            XCTAssertEqual(made.page?.isLight, AppTheme.textMode(color) == .paper, color)
            XCTAssertEqual(made.wall?.ink.lowercased(), wall.ink.lowercased(), color)
        }
        for preset in AppTheme.presets {
            let look = theme(preset.backdrop.rawValue, preset.accent.rawValue)
            guard let colors = AppTheme.pageColors(look, .night) else { continue }
            XCTAssertEqual(WidgetThemeSync.make(look)?.wash, colors, preset.id)
            XCTAssertEqual(WidgetThemeSync.make(look)?.accent, AppTheme.resolveAccent(look)?.night, preset.id)
        }
        // A light page's accent is the app's page accent, not the one for Night.
        let cream = theme("custom", "custom", accentColor: "#a24b26", backdropColor: "#f5e6c8")
        XCTAssertEqual(WidgetThemeSync.make(cream)?.accent, AppTheme.resolveAccent(cream)?.page)
    }

    /// The Bookshelf's two theme backgrounds and the Cover's panel are one wall, in every theme with
    /// a color. On Rainy window the shelf's main color used to be a pale blue beside a dark Cover.
    func testTheShelfsMainColorMatchesTheOtherWidgets() throws {
        for preset in AppTheme.presets {
            let look = theme(preset.backdrop.rawValue, preset.accent.rawValue)
            guard let made = WidgetThemeSync.make(look), made.backdrop == .wash else { continue }
            let page = try XCTUnwrap(AppTheme.pageColors(look, .night))
            XCTAssertEqual(made.mainWall, made.wall, preset.id)
            XCTAssertEqual(made.mainWall?.top, page.first, preset.id)
            XCTAssertEqual(made.mainWall?.isLight, false, preset.id)
        }
        for color in ["#005871", "#f5e6c8", "#808080"] {
            let made = try XCTUnwrap(WidgetThemeSync.make(theme("custom", "cream", backdropColor: color)))
            let painted = try XCTUnwrap(ShelfWall.painted(color))
            XCTAssertEqual(made.mainWall, made.wall, color)
            XCTAssertEqual([made.mainWall?.top, made.mainWall?.bottom], [painted.top.lowercased(), painted.bottom.lowercased()], color)
        }
        // Nothing to paint for the app's own glow: the shelf keeps walnut's brown.
        XCTAssertNil(WidgetThemeSync.make(theme("glow", "sage"))?.mainWall)
        XCTAssertNil(WidgetThemeSync.make(theme("cover", "cream"))?.mainWall)
    }

    /// Every preset and some hard custom colors, on the page and on the tiles over it, as drawn and
    /// under iOS's light: words read at 4.5:1, and bars, rings and symbols at 3:1.
    func testEveryThemeStaysReadable() throws {
        var themes = AppTheme.presets.map { theme($0.backdrop.rawValue, $0.accent.rawValue) }
        for backdrop in ["#ffffff", "#000000", "#ffeb3b", "#ff0000", "#808080", "#f5e6c8", "#2f6f73"] {
            for accent in ["#1a1a1a", "#ffffff", "#5b8def", "#ff0000", "#808080"] {
                themes.append(theme("custom", "custom", accentColor: accent, backdropColor: backdrop))
            }
        }
        for t in themes {
            guard let made = WidgetThemeSync.make(t), !made.wash.isEmpty else { continue }
            let page = try XCTUnwrap(made.page), accent = try XCTUnwrap(made.accent)
            for surface in WidgetThemeSync.surfaces(made.wash, page) {
                for share in [1, page.muted] {
                    XCTAssertGreaterThanOrEqual(AppTheme.contrast(AppTheme.mix(surface, page.ink, share), surface), 4.5, "\(t) words at \(share) on \(surface)")
                }
                for color in [accent, page.week, page.streak] {
                    XCTAssertGreaterThanOrEqual(AppTheme.contrast(color, surface), 3, "\(t) \(color) on \(surface)")
                }
            }
        }
    }

    /// The file an older build left: a dark wash with the widgets' own cream over it, until the app opens.
    func testAnOlderThemeFileStillReads() throws {
        let old = try JSONDecoder().decode(WidgetAppTheme.self, from: Data(##"{"backdrop":"wash","wash":["#383430","#38332d","#282520"],"mainColor":"#f5e6c8"}"##.utf8))
        XCTAssertNil(old.page)
        let wall = try XCTUnwrap(old.wall)
        XCTAssertFalse(wall.isLight)
        XCTAssertGreaterThanOrEqual(AppTheme.contrast(wall.ink, wall.top), 4.5)
    }
}

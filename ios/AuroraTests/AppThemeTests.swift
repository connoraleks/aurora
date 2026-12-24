import XCTest
@testable import Aurora

/// Your theme across the app: the same readable colors as the website (src/domain/app-theme.ts).
/// src/domain/app-theme.test.ts reads the cases below and checks the website gets the same
/// answers, so a change to either side has to change both.
final class AppThemeTests: XCTestCase {
    struct Case {
        let backdrop: String
        let accent: String
        let accentColor: String?
        let backdropColor: String?
        let night: String?
        let paper: String?
    }

    // app-theme cases: start
    static let cases: [Case] = [
        Case(backdrop: "glow", accent: "cream", accentColor: nil, backdropColor: nil, night: nil, paper: nil),
        Case(backdrop: "cover", accent: "cream", accentColor: nil, backdropColor: nil, night: nil, paper: nil),
        Case(backdrop: "library", accent: "amber", accentColor: nil, backdropColor: nil, night: "#f1c37f", paper: "#6a410c"),
        Case(backdrop: "rain", accent: "sky", accentColor: nil, backdropColor: nil, night: "#afd0ec", paper: "#244c6e"),
        Case(backdrop: "night", accent: "lilac", accentColor: nil, backdropColor: nil, night: "#c0aee7", paper: "#513f80"),
        Case(backdrop: "meadow", accent: "sage", accentColor: nil, backdropColor: nil, night: "#b1d4ba", paper: "#2e5139"),
        Case(backdrop: "sunset", accent: "rose", accentColor: nil, backdropColor: nil, night: "#f4bdb7", paper: "#80302a"),
        Case(backdrop: "custom", accent: "custom", accentColor: "#5b8def", backdropColor: "#2f6f73", night: "#b8cef8", paper: "#1043a6"),
        Case(backdrop: "glow", accent: "custom", accentColor: "#ffeb3b", backdropColor: nil, night: "#ffeb3b", paper: "#827500"),
        Case(backdrop: "glow", accent: "custom", accentColor: "#1a1a1a", backdropColor: nil, night: "#838383", paper: "#1a1a1a"),
        Case(backdrop: "sunset", accent: "custom", accentColor: "#ff0000", backdropColor: nil, night: "#ffb8b8", paper: "#990000"),
        Case(backdrop: "night", accent: "custom", accentColor: "#808080", backdropColor: nil, night: "#b6b6b6", paper: "#4a4a4a"),
        Case(backdrop: "library", accent: "cream", accentColor: nil, backdropColor: nil, night: "#f2c27f", paper: "#79381c"),
        Case(backdrop: "custom", accent: "sky", accentColor: nil, backdropColor: "#f5e6c8", night: "#afd0ec", paper: "#275176"),
    ]
    // app-theme cases: end

    func testPicksTheSameColorsAsTheWebsite() {
        for c in Self.cases {
            let theme = PageTheme(rawBackdrop: c.backdrop, rawAccent: c.accent, rawFont: "serif", accentColor: c.accentColor, backdropColor: c.backdropColor)
            let r = AppTheme.resolveAccent(theme)
            XCTAssertEqual(r?.night, c.night, "\(c.backdrop)/\(c.accent)/\(c.accentColor ?? "-") Night")
            XCTAssertEqual(r?.paper, c.paper, "\(c.backdrop)/\(c.accent)/\(c.accentColor ?? "-") Paper")
        }
    }

    func testEveryAccentReadsOnEverySurface() {
        for c in Self.cases {
            let theme = PageTheme(rawBackdrop: c.backdrop, rawAccent: c.accent, rawFont: "serif", accentColor: c.accentColor, backdropColor: c.backdropColor)
            guard let r = AppTheme.resolveAccent(theme) else { continue }
            let stops = AppTheme.pageStops(theme)
            for s in AppTheme.accentSurfaces(.night, stops) { XCTAssertGreaterThanOrEqual(AppTheme.contrast(r.night, s), 4.5) }
            for s in AppTheme.accentSurfaces(.paper, stops) { XCTAssertGreaterThanOrEqual(AppTheme.contrast(r.paper, s), 4.5) }
        }
    }

    func testCustomNeedsAValidColor() {
        let theme = PageTheme(rawBackdrop: "custom", rawAccent: "custom", rawFont: "mono", accentColor: "blue", backdropColor: "#2F6F73")
        XCTAssertEqual(theme.accent, .cream)
        XCTAssertNil(theme.accentColor)
        XCTAssertEqual(theme.backdrop, .custom)
        XCTAssertEqual(theme.backdropColor, "#2f6f73")
        XCTAssertEqual(AppTheme.normalizeHex("5B8DEF"), "#5b8def")
        XCTAssertNil(AppTheme.normalizeHex("#5b8de"))
    }

    func testDecodesCustomColorsFromProfileSpace() throws {
        let json = ##"{"backdrop":"custom","accent":"custom","font":"rounded","accent_color":"#5B8DEF","backdrop_color":"#2f6f73"}"##
        let theme = try JSONDecoder().decode(PageTheme.self, from: Data(json.utf8))
        XCTAssertEqual(theme, PageTheme(backdrop: .custom, accent: .custom, font: .rounded, accentColor: "#5b8def", backdropColor: "#2f6f73"))
    }

    func testDefaultLookLeavesTheAppAlone() {
        let store = AppThemeStore()
        store.update(theme: PageTheme(), appWide: true)
        XCTAssertNil(store.theme)
        XCTAssertNil(store.accent)
        store.update(theme: PageTheme(backdrop: .rain, accent: .sky, font: .sans), appWide: false)
        XCTAssertNil(store.theme, "switched off: profile only")
        store.update(theme: PageTheme(backdrop: .rain, accent: .sky, font: .sans), appWide: true)
        XCTAssertNotNil(store.accent)
        XCTAssertNotNil(store.wash)
        XCTAssertEqual(store.headingDesign, .default)
    }

    func testPresetsMatch() {
        XCTAssertEqual(AppTheme.presets.map(\.id), ["default", "cover", "library", "rain", "night", "meadow", "sunset"])
        XCTAssertEqual(AppTheme.preset(for: PageTheme(backdrop: .meadow, accent: .sage, font: .rounded))?.label, "Meadow")
        XCTAssertNil(AppTheme.preset(for: PageTheme(backdrop: .meadow, accent: .rose, font: .rounded)))
    }
}

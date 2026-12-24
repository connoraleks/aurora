import SwiftUI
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
        var cards: String = "match"
        var cardColor: String? = nil
        let night: String?
        let paper: String?

        var theme: PageTheme {
            PageTheme(rawBackdrop: backdrop, rawAccent: accent, rawFont: "serif", accentColor: accentColor, backdropColor: backdropColor, rawCards: cards, cardColor: cardColor)
        }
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
        // Cards with a look of their own.
        Case(backdrop: "custom", accent: "custom", accentColor: "#e8b86b", backdropColor: "#4f787c", cards: "accent", cardColor: nil, night: "#ecc585", paper: "#63430f"),
        Case(backdrop: "custom", accent: "custom", accentColor: "#e8b86b", backdropColor: "#4f787c", cards: "custom", cardColor: "#6b4a7a", night: "#ecc585", paper: "#63430f"),
        Case(backdrop: "custom", accent: "custom", accentColor: "#e8b86b", backdropColor: "#4f787c", cards: "plain", cardColor: nil, night: "#ecc585", paper: "#63430f"),
        Case(backdrop: "glow", accent: "cream", accentColor: nil, backdropColor: nil, cards: "plain", cardColor: nil, night: nil, paper: nil),
        Case(backdrop: "glow", accent: "cream", accentColor: nil, backdropColor: nil, cards: "custom", cardColor: "#6b4a7a", night: "#f2c27f", paper: "#75361b"),
        Case(backdrop: "rain", accent: "sky", accentColor: nil, backdropColor: nil, cards: "accent", cardColor: nil, night: "#afd0ec", paper: "#244c6e"),
        Case(backdrop: "sunset", accent: "rose", accentColor: nil, backdropColor: nil, cards: "custom", cardColor: "#ffeb3b", night: "#f4bdb7", paper: "#80302a"),
    ]
    // app-theme cases: end

    /// What the Blur and Color shelf backs are drawn in for one of the cases above.
    struct ShelfBack {
        let blurNight: String
        let blurPaper: String
        let colorNight: String
        let colorPaper: String
    }

    // One per case above, in the same order; src/domain/app-theme.test.ts checks the website
    // against the same list.
    // shelf-back cases: start
    static let shelfBacks: [ShelfBack] = [
        ShelfBack(blurNight: "#3d3731", blurPaper: "#4a3f35", colorNight: "#3d3731", colorPaper: "#4a3f35"),
        ShelfBack(blurNight: "#3d3731", blurPaper: "#4a3f35", colorNight: "#3d3731", colorPaper: "#4a3f35"),
        ShelfBack(blurNight: "#4d3e33", blurPaper: "#5a4736", colorNight: "#4d3e33", colorPaper: "#5a4736"),
        ShelfBack(blurNight: "#444f5a", blurPaper: "#475159", colorNight: "#444f5a", colorPaper: "#475159"),
        ShelfBack(blurNight: "#383a56", blurPaper: "#403f54", colorNight: "#383a56", colorPaper: "#403f54"),
        ShelfBack(blurNight: "#46604c", blurPaper: "#475442", colorNight: "#46604c", colorPaper: "#475442"),
        ShelfBack(blurNight: "#7d4c48", blurPaper: "#5e4d3b", colorNight: "#7d4c48", colorPaper: "#5e4d3b"),
        ShelfBack(blurNight: "#18383a", blurPaper: "#3a5456", colorNight: "#18383a", colorPaper: "#3a5456"),
        ShelfBack(blurNight: "#3d3731", blurPaper: "#4a3f35", colorNight: "#3d3731", colorPaper: "#4a3f35"),
        ShelfBack(blurNight: "#3d3731", blurPaper: "#4a3f35", colorNight: "#3d3731", colorPaper: "#4a3f35"),
        ShelfBack(blurNight: "#7d4c48", blurPaper: "#5e4d3b", colorNight: "#7d4c48", colorPaper: "#5e4d3b"),
        ShelfBack(blurNight: "#383a56", blurPaper: "#403f54", colorNight: "#383a56", colorPaper: "#403f54"),
        ShelfBack(blurNight: "#4d3e33", blurPaper: "#5a4736", colorNight: "#4d3e33", colorPaper: "#5a4736"),
        ShelfBack(blurNight: "#5d5851", blurPaper: "#524f4a", colorNight: "#5d5851", colorPaper: "#524f4a"),
        ShelfBack(blurNight: "#4a5d5f", blurPaper: "#445355", colorNight: "#4f4028", colorPaper: "#614d2d"),
        ShelfBack(blurNight: "#4a5d5f", blurPaper: "#445355", colorNight: "#533a5d", colorPaper: "#624470"),
        ShelfBack(blurNight: "#4a5d5f", blurPaper: "#445355", colorNight: "#1b1816", colorPaper: "#4f4e4d"),
        ShelfBack(blurNight: "#3d3731", blurPaper: "#4a3f35", colorNight: "#3d3731", colorPaper: "#4f4e4d"),
        ShelfBack(blurNight: "#3d3731", blurPaper: "#4a3f35", colorNight: "#533a5d", colorPaper: "#624470"),
        ShelfBack(blurNight: "#444f5a", blurPaper: "#475159", colorNight: "#444f5a", colorPaper: "#285378"),
        ShelfBack(blurNight: "#7d4c48", blurPaper: "#5e4d3b", colorNight: "#4a4417", colorPaper: "#575014"),
    ]
    // shelf-back cases: end

    func testShelfBacksMatchTheWebsiteAndKeepPaleThingsClear() {
        XCTAssertEqual(Self.shelfBacks.count, Self.cases.count)
        for (c, want) in zip(Self.cases, Self.shelfBacks) {
            let stops = AppTheme.pageStops(c.theme)
            let got = [
                AppTheme.shelfBackColor(stops, .night), AppTheme.shelfBackColor(stops, .paper),
                AppTheme.shelfColorBack(c.theme, .night), AppTheme.shelfColorBack(c.theme, .paper),
            ]
            XCTAssertEqual(got, [want.blurNight, want.blurPaper, want.colorNight, want.colorPaper], "\(c.backdrop)/\(c.cards)/\(c.cardColor ?? "-")")
            // Light text on a back (a missing book's title), as on the website, well past the 4.5 it needs.
            for back in got { XCTAssertGreaterThanOrEqual(AppTheme.contrast(AppTheme.shelfBackInk, back), 5.9, back) }
        }
        // The app's own look has one tone for both.
        XCTAssertEqual(AppTheme.shelfBackColor(nil, .night), AppTheme.ownShelfBackNight)
        XCTAssertEqual(AppTheme.shelfBackColor(nil, .paper), AppTheme.ownShelfBackPaper)
    }

    func testPicksTheSameColorsAsTheWebsite() {
        for c in Self.cases {
            let r = AppTheme.resolveAccent(c.theme)
            XCTAssertEqual(r?.night, c.night, "\(c.backdrop)/\(c.accent)/\(c.accentColor ?? "-")/\(c.cards) Night")
            XCTAssertEqual(r?.paper, c.paper, "\(c.backdrop)/\(c.accent)/\(c.accentColor ?? "-")/\(c.cards) Paper")
        }
    }

    func testEveryAccentReadsOnEverySurface() {
        for c in Self.cases {
            let theme = c.theme
            guard let r = AppTheme.resolveAccent(theme) else { continue }
            let stops = AppTheme.pageStops(theme)
            for s in AppTheme.accentSurfaces(.night, stops, AppTheme.cardFill(theme, .night)) { XCTAssertGreaterThanOrEqual(AppTheme.contrast(r.night, s), 4.5) }
            for s in AppTheme.accentSurfaces(.paper, stops, AppTheme.cardFill(theme, .paper)) { XCTAssertGreaterThanOrEqual(AppTheme.contrast(r.paper, s), 4.5) }
        }
    }

    /// Small text (captions, a form's section titles, footers and values) reads at 4.5:1 or
    /// better on the page and on every kind of card, for a middling, a pale and a dark color.
    /// Checks the colors the app draws with, not only the numbers behind them.
    @MainActor
    func testSmallTextReadsOnEveryPageAndCard() {
        let store = AppThemeStore.shared
        let before = (theme: store.savedTheme ?? PageTheme(), shown: store.theme != nil)
        defer { store.update(theme: before.theme, appWide: before.shown) }

        for theme in Self.colorfulThemes {
            store.update(theme: theme, appWide: true)
            for (mode, scheme) in [(AppTheme.Mode.night, ColorScheme.dark), (.paper, .light)] {
                let pages = AppTheme.pageStops(theme).map { AppTheme.washColors($0, mode) } ?? [AppTheme.ownPlain(mode).bg]
                let cards = AppTheme.cardFill(theme, mode).map { [$0] } ?? pages.map { Self.over($0, Theme.baseSurface, scheme) }
                let tones = [("muted", Theme.inkMuted), ("faint", Theme.inkFaint), ("form", Theme.secondaryText), ("hint", Theme.hintText ?? .clear),
                             ("red", Theme.danger), ("red button", Theme.dangerText ?? .clear)]
                for (name, tone) in tones {
                    for (place, surfaces) in [("page", pages), ("card", cards)] {
                        for surface in surfaces {
                            let ratio = AppTheme.contrast(Self.over(surface, tone, scheme), surface)
                            XCTAssertGreaterThanOrEqual(ratio, 4.5, "\(name) text on the \(place) \(surface), \(theme.cards) cards, \(theme.backdropColor ?? "own page"), \(mode)")
                        }
                    }
                }
                // "Remove" on its red fill, behind a book you swipe in the Library.
                let fill = Self.over("#000000", Theme.danger, scheme)
                if store.onWash {
                    XCTAssertGreaterThanOrEqual(AppTheme.contrast(Self.over(fill, Theme.dangerInk, scheme), fill), 4.5, "words on red, \(mode)")
                }
            }
        }
    }

    /// A middling, a pale and a dark color with every kind of card, on a page of that color
    /// and on the app's own.
    private static var colorfulThemes: [PageTheme] {
        let colors = [("#4f787c", "#e8b86b"), ("#f5e6c8", "#f7d9e3"), ("#14213d", "#3d0c11")]
        var themes: [PageTheme] = []
        for (backdrop, accent) in colors {
            for cards in PageCards.allCases {
                let cardColors = cards == .custom ? ["#6b4a7a", backdrop, accent] : [nil]
                for cardColor in cardColors {
                    themes.append(PageTheme(backdrop: .custom, accent: .custom, accentColor: accent, backdropColor: backdrop, cards: cards, cardColor: cardColor))
                    // The same cards on the app's own page.
                    if cards != .match { themes.append(PageTheme(accent: .custom, accentColor: accent, cards: cards, cardColor: cardColor)) }
                }
            }
        }
        return themes
    }

    /// The readers' controls over each paper: words and small icons at 4.5:1 or better, and the
    /// accent (the scrubber, an icon that's on) at 3:1. On the glass tinted with your color,
    /// which lets a tenth of the page through, on that color solid (before iOS 26), and straight
    /// on the page, where the Duo's column puts its title and page numbers.
    @MainActor
    func testReaderControlsReadOnEveryPaper() throws {
        let store = AppThemeStore.shared
        let before = (theme: store.savedTheme ?? PageTheme(), shown: store.theme != nil)
        defer { store.update(theme: before.theme, appWide: before.shown) }

        let papers: [(name: String, paper: String, scheme: ColorScheme)] = [("Paper", "#ffffff", .light), ("Sepia", "#faf4e8", .light), ("Night", "#000000", .dark)]
        var tinted = 0
        for theme in Self.colorfulThemes {
            store.update(theme: theme, appWide: true)
            // Plain cards on the app's own page have no color to tint with.
            XCTAssertEqual(store.barTint == nil, !store.washesApp)
            for (name, paper, scheme) in papers {
                var surfaces = [("page", paper)]
                if let tint = store.barTint {
                    let solid = Self.over(paper, tint, scheme)
                    surfaces += [("solid", solid), ("glass", AppTheme.mix(paper, solid, 0.9))]
                    tinted += 1
                }
                for (place, surface) in surfaces {
                    let what = "on the \(place) \(surface), \(name), \(theme.cards) cards, \(theme.backdropColor ?? "own page")"
                    for (tone, color) in [("ink", Theme.ink), ("second line", Theme.secondaryText), ("faint", Theme.inkFaint)] {
                        XCTAssertGreaterThanOrEqual(AppTheme.contrast(Self.over(surface, color, scheme), surface), 4.5, "\(tone) \(what)")
                    }
                    let accent = try XCTUnwrap(store.accent)
                    XCTAssertGreaterThanOrEqual(AppTheme.contrast(Self.over(surface, accent, scheme), surface), 3, "accent \(what)")
                }
            }
        }
        XCTAssertGreaterThan(tinted, 0)

        // Without a theme the glass stays clear.
        store.update(theme: PageTheme(), appWide: true)
        XCTAssertNil(store.barTint)
    }

    /// The page number on a comic's thumbnail, over the lightest and darkest page.
    func testComicPageNumbersReadOnTheirPill() {
        for scheme in [ColorScheme.light, .dark] {
            for page in ["#ffffff", "#000000"] {
                let pill = Self.over(page, ComicThumbnail.numberPill, scheme)
                XCTAssertGreaterThanOrEqual(AppTheme.contrast(Self.over(pill, ComicThumbnail.numberInk, scheme), pill), 4.5, "over \(page), \(scheme)")
            }
        }
    }

    /// `color` as drawn over `under` in Night or Paper.
    private static func over(_ under: String, _ color: Color, _ scheme: ColorScheme) -> String {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        let c = color.resolve(in: environment)
        let top = AppTheme.toHex([c.red, c.green, c.blue].map { Double($0) * 255 })
        return AppTheme.mix(under, top, Double(c.opacity))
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

    func testCardsTakeALookOfTheirOwn() {
        var theme = PageTheme(backdrop: .custom, accent: .custom, accentColor: "#e8b86b", backdropColor: "#4f787c")
        XCTAssertNil(AppTheme.cardFill(theme, .night))
        XCTAssertNil(AppTheme.cardFill(theme, .paper))
        theme.cards = .accent
        XCTAssertEqual(AppTheme.cardFill(theme, .night), "#4f4028")
        XCTAssertEqual(AppTheme.cardFill(theme, .paper), "#f0dab6")
        theme.cards = .custom
        theme.cardColor = "#6b4a7a"
        XCTAssertEqual(AppTheme.cardFill(theme, .night), "#533a5d")
        XCTAssertEqual(AppTheme.cardFill(theme, .paper), "#cdc0c8")
        theme.cards = .plain
        XCTAssertEqual(AppTheme.cardFill(theme, .night), "#1b1816")
        XCTAssertEqual(AppTheme.cardFill(theme, .paper), "#fffdf9")

        // On the app's own backdrop, colored cards need the firmer text and plain ones don't.
        XCTAssertFalse(AppTheme.isWashed(PageTheme(cards: .plain)))
        XCTAssertTrue(AppTheme.isWashed(PageTheme(cards: .accent)))
        XCTAssertTrue(AppTheme.isCustomized(PageTheme(cards: .plain)))
        // Presets leave your cards alone, so they still match with any cards.
        XCTAssertEqual(AppTheme.preset(for: PageTheme(backdrop: .meadow, accent: .sage, font: .rounded, cards: .accent))?.label, "Meadow")
    }

    func testCustomCardsNeedAValidColor() {
        func theme(_ cards: String?, _ color: String?) -> PageTheme {
            PageTheme(rawBackdrop: "glow", rawAccent: "cream", rawFont: "serif", accentColor: nil, backdropColor: nil, rawCards: cards, cardColor: color)
        }
        XCTAssertEqual(theme("custom", "purple"), PageTheme())
        XCTAssertEqual(theme("velvet", nil), PageTheme())
        XCTAssertEqual(theme("accent", "#6b4a7a"), PageTheme(cards: .accent), "a color only goes with Custom")
        XCTAssertEqual(theme("custom", "6B4A7A"), PageTheme(cards: .custom, cardColor: "#6b4a7a"))
    }

    func testCardsSurviveBeingSavedOnThisDevice() throws {
        let theme = PageTheme(backdrop: .rain, accent: .sky, font: .sans, cards: .custom, cardColor: "#6b4a7a")
        XCTAssertEqual(try JSONDecoder().decode(PageTheme.self, from: JSONEncoder().encode(theme)), theme)
        // Saved before cards were a choice.
        let old = ##"{"backdrop":"rain","accent":"sky","font":"sans"}"##
        XCTAssertEqual(try JSONDecoder().decode(PageTheme.self, from: Data(old.utf8)), PageTheme(backdrop: .rain, accent: .sky, font: .sans))
    }

    /// A friend's page draws its own cards over your app's, and see-through ones go back to the
    /// app's own.
    func testCardsFollowThePageOnScreen() {
        let store = AppThemeStore()
        store.update(theme: PageTheme(cards: .accent), appWide: true)
        XCTAssertNotNil(store.card)
        XCTAssertNotNil(store.shownCard)
        XCTAssertTrue(store.onWash)
        let friend = UUID()
        store.showPage(friend, tones: PageTheme().tones)
        XCTAssertNil(store.shownCard)
        XCTAssertFalse(store.onWash)
        store.showPage(friend, tones: PageTheme(cards: .plain).tones)
        XCTAssertNotNil(store.shownCard)
        store.showPage(friend, tones: nil)
        XCTAssertTrue(store.onWash, "your own page in your app's look")
        store.hidePage(friend)
        XCTAssertNotNil(store.shownCard)
    }

    func testDecodesCustomColorsFromProfileSpace() throws {
        let json = ##"{"backdrop":"custom","accent":"custom","font":"rounded","accent_color":"#5B8DEF","backdrop_color":"#2f6f73","card_style":"custom","card_color":"#6B4A7A"}"##
        let theme = try JSONDecoder().decode(PageTheme.self, from: Data(json.utf8))
        XCTAssertEqual(theme, PageTheme(backdrop: .custom, accent: .custom, font: .rounded, accentColor: "#5b8def", backdropColor: "#2f6f73", cards: .custom, cardColor: "#6b4a7a"))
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

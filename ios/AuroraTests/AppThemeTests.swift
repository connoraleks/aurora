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
        /// Straight on the page, over a color you picked.
        var page: String? = nil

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
        Case(backdrop: "custom", accent: "custom", accentColor: "#5b8def", backdropColor: "#2f6f73", night: "#80a7f3", paper: "#1043a6", page: "#d8e4fb"),
        Case(backdrop: "glow", accent: "custom", accentColor: "#ffeb3b", backdropColor: nil, night: "#ffeb3b", paper: "#645a00"),
        Case(backdrop: "glow", accent: "custom", accentColor: "#1a1a1a", backdropColor: nil, night: "#838383", paper: "#1a1a1a"),
        Case(backdrop: "sunset", accent: "custom", accentColor: "#ff0000", backdropColor: nil, night: "#ffb8b8", paper: "#990000"),
        Case(backdrop: "night", accent: "custom", accentColor: "#808080", backdropColor: nil, night: "#b6b6b6", paper: "#4a4a4a"),
        Case(backdrop: "library", accent: "cream", accentColor: nil, backdropColor: nil, night: "#f2c27f", paper: "#78371c"),
        Case(backdrop: "custom", accent: "sky", accentColor: nil, backdropColor: "#f5e6c8", night: "#abceeb", paper: "#29577d", page: "#29577d"),
        // Cards with a look of their own.
        Case(backdrop: "custom", accent: "custom", accentColor: "#e8b86b", backdropColor: "#4f787c", cards: "accent", cardColor: nil, night: "#e8b86b", paper: "#5f400f", page: "#fcf5eb"),
        Case(backdrop: "custom", accent: "custom", accentColor: "#e8b86b", backdropColor: "#4f787c", cards: "custom", cardColor: "#6b4a7a", night: "#e8b86b", paper: "#52370d", page: "#fcf5eb"),
        Case(backdrop: "custom", accent: "custom", accentColor: "#e8b86b", backdropColor: "#4f787c", cards: "plain", cardColor: nil, night: "#e8b86b", paper: "#704c11", page: "#fcf5eb"),
        Case(backdrop: "glow", accent: "cream", accentColor: nil, backdropColor: nil, cards: "plain", cardColor: nil, night: nil, paper: nil),
        Case(backdrop: "glow", accent: "cream", accentColor: nil, backdropColor: nil, cards: "custom", cardColor: "#6b4a7a", night: "#f2c27f", paper: "#78371c"),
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
        ShelfBack(blurNight: "#18383a", blurPaper: "#18383a", colorNight: "#18383a", colorPaper: "#18383a"),
        ShelfBack(blurNight: "#3d3731", blurPaper: "#4a3f35", colorNight: "#3d3731", colorPaper: "#4a3f35"),
        ShelfBack(blurNight: "#3d3731", blurPaper: "#4a3f35", colorNight: "#3d3731", colorPaper: "#4a3f35"),
        ShelfBack(blurNight: "#7d4c48", blurPaper: "#5e4d3b", colorNight: "#7d4c48", colorPaper: "#5e4d3b"),
        ShelfBack(blurNight: "#383a56", blurPaper: "#403f54", colorNight: "#383a56", colorPaper: "#403f54"),
        ShelfBack(blurNight: "#4d3e33", blurPaper: "#5a4736", colorNight: "#4d3e33", colorPaper: "#5a4736"),
        ShelfBack(blurNight: "#524f4a", blurPaper: "#524f4a", colorNight: "#524f4a", colorPaper: "#524f4a"),
        ShelfBack(blurNight: "#283c3e", blurPaper: "#283c3e", colorNight: "#4f4028", colorPaper: "#614d2d"),
        ShelfBack(blurNight: "#283c3e", blurPaper: "#283c3e", colorNight: "#533a5d", colorPaper: "#624470"),
        ShelfBack(blurNight: "#283c3e", blurPaper: "#283c3e", colorNight: "#1b1816", colorPaper: "#514f49"),
        ShelfBack(blurNight: "#3d3731", blurPaper: "#4a3f35", colorNight: "#3d3731", colorPaper: "#514f49"),
        ShelfBack(blurNight: "#3d3731", blurPaper: "#4a3f35", colorNight: "#533a5d", colorPaper: "#624470"),
        ShelfBack(blurNight: "#444f5a", blurPaper: "#475159", colorNight: "#444f5a", colorPaper: "#285378"),
        ShelfBack(blurNight: "#7d4c48", blurPaper: "#5e4d3b", colorNight: "#4a4417", colorPaper: "#575014"),
    ]
    // shelf-back cases: end

    /// The Blur shelf back over each case's page: a veil of white or black, Night then Paper.
    // shelf-haze cases: start
    static let shelfHazes = [
        "own, own",
        "#ffffff 0.12, #000000 0.45",
        "#ffffff 0.09, #000000 0.39",
        "#ffffff 0.09, #000000 0.37",
        "#ffffff 0.09, #000000 0.42",
        "#ffffff 0.08, #000000 0.37",
        "#ffffff 0.08, #000000 0.37",
        "#000000 0.31, #000000 0.31",
        "own, own",
        "own, own",
        "#ffffff 0.08, #000000 0.37",
        "#ffffff 0.09, #000000 0.42",
        "#ffffff 0.09, #000000 0.39",
        "#000000 0.41, #000000 0.41",
        "#000000 0.31, #000000 0.31",
        "#000000 0.31, #000000 0.31",
        "#000000 0.31, #000000 0.31",
        "own, own",
        "own, own",
        "#ffffff 0.09, #000000 0.37",
        "#ffffff 0.08, #000000 0.37",
    ]
    // shelf-haze cases: end

    func testShelfBacksMatchTheWebsiteAndKeepPaleThingsClear() {
        XCTAssertEqual(Self.shelfBacks.count, Self.cases.count)
        for (c, want) in zip(Self.cases, Self.shelfBacks) {
            let got = [
                AppTheme.shelfBackColor(c.theme, .night), AppTheme.shelfBackColor(c.theme, .paper),
                AppTheme.shelfColorBack(c.theme, .night), AppTheme.shelfColorBack(c.theme, .paper),
            ]
            XCTAssertEqual(got, [want.blurNight, want.blurPaper, want.colorNight, want.colorPaper], "\(c.backdrop)/\(c.cards)/\(c.cardColor ?? "-")")
            // The faintest text on a back (a missing book's number) reads.
            for back in got {
                XCTAssertGreaterThanOrEqual(AppTheme.contrast(AppTheme.mix(back, AppTheme.shelfBackInk, AppTheme.shelfBackFaint), back), AppTheme.minContrast, back)
            }
        }
        // The app's own look has one tone for both.
        let own = PageTheme(rawBackdrop: "glow", rawAccent: "cream", rawFont: "serif", accentColor: nil, backdropColor: nil, rawCards: "match", cardColor: nil)
        XCTAssertEqual(AppTheme.shelfBackColor(own, .night), AppTheme.ownShelfBackNight)
        XCTAssertEqual(AppTheme.shelfBackColor(own, .paper), AppTheme.ownShelfBackPaper)
    }

    /// The Blur shelf back lets the cover glow through: it only lightens or darkens the page.
    func testShelfHazesMatchTheWebsite() {
        let words = Self.cases.map { c in
            [AppTheme.Mode.night, .paper].map { mode in
                AppTheme.shelfHaze(c.theme, mode).map { "\($0.color) \(String(format: "%.2f", $0.alpha))" } ?? "own"
            }.joined(separator: ", ")
        }
        XCTAssertEqual(words, Self.shelfHazes)
    }

    /// Text over a color you picked, on Night's cards, Paper's and the page itself: the card's fill
    /// (or which mode's text the page takes), then the tones in the order of `describe` below.
    struct ToneCase {
        let color: String
        let cards: String
        let night: String
        let paper: String
        let page: String
    }

    // text tones: start
    static let toneCases: [ToneCase] = [
        ToneCase(color: "#005871", cards: "match",
                 night: "#063643 #f4efe4 84 76 56 18 50 #99dab3 #f3c484 #f8c1b9 #d5c8ed #f28b7d",
                 paper: "#d2d6cc #211d18 84 78 70 6 14 #1f4f34 #663f09 #871a12 #513f80 #8a540c",
                 page: "night #ffffff 84 76 56 18 50 #99dab3 #f3c484 #f8c1b9 #d5c8ed #f28b7d"),
        ToneCase(color: "#f5e6c8", cards: "match",
                 night: "#5a5449 #ffffff 84 76 56 18 50 #99dab3 #f3c484 #f8c1b9 #d5c8ed #f28b7d",
                 paper: "#f0e7d6 #211d18 84 78 70 6 14 #205336 #663f09 #901c13 #513f80 #8a540c",
                 page: "paper #211d18 84 78 70 6 14 #205336 #663f09 #901c13 #513f80 #8a540c"),
        ToneCase(color: "#7a7a7a", cards: "match",
                 night: "#494948 #f4efe4 84 76 56 18 50 #99dab3 #f3c484 #f8c1b9 #d5c8ed #f28b7d",
                 paper: "#e1dacd #211d18 84 78 70 6 14 #205336 #663f09 #901c13 #513f80 #8a540c",
                 page: "paper #000000 100 100 70 6 4 #000000 #000000 #000000 #2e2449 #3f2605"),
        ToneCase(color: "#ff0000", cards: "match",
                 night: "#930505 #f4efe4 84 76 56 18 50 #99dab3 #f3c484 #f8c1b9 #d5c8ed #f28b7d",
                 paper: "#f1cbbe #211d18 84 78 70 6 14 #1f4f34 #663f09 #871a12 #513f80 #8a540c",
                 page: "paper #000000 88 88 70 6 8 #000000 #000000 #000000 #332750 #442906"),
        ToneCase(color: "#10131f", cards: "match",
                 night: "#0f1016 #f4efe4 84 76 56 18 50 #99dab3 #f3c484 #f8c1b9 #d5c8ed #f28b7d",
                 paper: "#d4cec2 #211d18 84 78 70 6 14 #1d4c31 #613c09 #821911 #513f80 #8a540c",
                 page: "night #f4efe4 84 76 56 18 50 #99dab3 #f3c484 #f8c1b9 #d5c8ed #f28b7d"),
        ToneCase(color: "#4f787c", cards: "accent",
                 night: "#4f4028 #f4efe4 84 76 56 18 50 #99dab3 #f3c484 #f8c1b9 #d5c8ed #f28b7d",
                 paper: "#e7cda3 #211d18 84 78 70 6 14 #1f4f34 #613c09 #821911 #513f80 #8a540c",
                 page: "night #ffffff 94 94 64 18 50 #eff9f3 #fdf5ea #fef6f5 #d5c8ed #f8bdb5"),
    ]
    // text tones: end

    func testTextOverAPickedColorMatchesTheWebsite() {
        func percent(_ share: Double) -> String { String(Int((share * 100).rounded())) }
        for c in Self.toneCases {
            let theme = PageTheme(rawBackdrop: "custom", rawAccent: "custom", rawFont: "serif", accentColor: "#e8b86b", backdropColor: c.color, rawCards: c.cards, cardColor: nil)
            func describe(_ place: AppTheme.Place) throws -> String {
                let t = try XCTUnwrap(AppTheme.textTones(theme, place))
                let ground = try XCTUnwrap(AppTheme.ground(theme, place))
                let first = place == .page ? (ground.mode == .night ? "night" : "paper") : ground.surface
                return ([first, t.ink] + [t.muted, t.faint, t.edge, t.sunken, t.soft].map(percent) + [t.success, t.warning, t.danger, t.focus, t.ring]).joined(separator: " ")
            }
            XCTAssertEqual(try describe(.night), c.night, "\(c.color) Night cards")
            XCTAssertEqual(try describe(.paper), c.paper, "\(c.color) Paper cards")
            XCTAssertEqual(try describe(.page), c.page, "\(c.color) page")
        }
    }

    func testPicksTheSameColorsAsTheWebsite() {
        for c in Self.cases {
            let r = AppTheme.resolveAccent(c.theme)
            XCTAssertEqual(r?.night, c.night, "\(c.backdrop)/\(c.accent)/\(c.accentColor ?? "-")/\(c.cards) Night")
            XCTAssertEqual(r?.paper, c.paper, "\(c.backdrop)/\(c.accent)/\(c.accentColor ?? "-")/\(c.cards) Paper")
            XCTAssertEqual(r?.page, c.page, "\(c.backdrop)/\(c.accent)/\(c.accentColor ?? "-")/\(c.cards) page")
        }
    }

    func testEveryAccentReadsOnEverySurface() {
        for c in Self.cases {
            let theme = c.theme
            guard let r = AppTheme.resolveAccent(theme) else { continue }
            for (place, tone) in [(AppTheme.Place.night, r.night), (.paper, r.paper), (.page, r.page ?? "")] {
                let surfaces: [String]
                if let (surface, _) = AppTheme.ground(theme, place) {
                    surfaces = [surface]
                } else if place != .page {
                    surfaces = AppTheme.accentSurfaces(theme, place == .night ? .night : .paper)
                } else {
                    continue
                }
                for s in surfaces { XCTAssertGreaterThanOrEqual(AppTheme.contrast(tone, s), 4.5, "\(c.backdropColor ?? c.backdrop), \(place)") }
            }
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
            // A color you picked is the page as it is, with text by that color alone.
            let own = AppTheme.trueColor(theme)
            XCTAssertEqual(store.shownSide, own.map { AppTheme.textMode($0).scheme })
            for (mode, scheme) in [(AppTheme.Mode.night, ColorScheme.dark), (.paper, .light)] {
                let pages = AppTheme.pageColors(theme, mode) ?? [AppTheme.ownPlain(mode).bg]
                if let own { XCTAssertEqual(pages, [own, own]) }
                let cards = AppTheme.cardFill(theme, mode).map { [$0] } ?? pages.map { Self.over($0, Theme.baseSurface, scheme) }
                if let card = store.card { XCTAssertEqual(Self.over(pages[0], card, scheme), cards[0], "the pane comes out as the card's color") }
                let tones = [("muted", Theme.inkMuted), ("faint", Theme.inkFaint), ("form", Theme.secondaryText), ("hint", Theme.hint),
                             ("red", Theme.danger), ("red button", Theme.dangerText(in: scheme) ?? .clear)]
                for (name, tone) in tones {
                    for (place, surfaces) in [("page", pages), ("card", cards)] {
                        for surface in surfaces {
                            let onPage = own != nil && place == "page"
                            let ratio = AppTheme.contrast(Self.over(surface, tone, onPage ? store.shownSide! : scheme, onPage: onPage), surface)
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

    /// Forms with no theme: Paper wears the app's own page and cards, whose small text must read,
    /// and Night stays as the system draws it, but for the hints, which it draws under 3:1.
    @MainActor
    func testPlainFormsReadOnPaper() {
        let store = AppThemeStore.shared
        let before = (theme: store.savedTheme ?? PageTheme(), shown: store.theme != nil)
        defer { store.update(theme: before.theme, appWide: before.shown) }
        store.update(theme: PageTheme(), appWide: true)

        XCTAssertTrue(store.fillsForms(in: .light))
        let page = AppTheme.ownPlain(.paper).bg
        for surface in [page, Self.over(page, Theme.baseSurfaceRaised, .light)] {
            for (name, tone) in [("form", Theme.secondaryText), ("hint", Theme.hint), ("red button", Theme.dangerText(in: .light) ?? .clear)] {
                XCTAssertGreaterThanOrEqual(AppTheme.contrast(Self.over(surface, tone, .light), surface), 4.5, "\(name) on \(surface)")
            }
        }
        XCTAssertFalse(store.fillsForms(in: .dark))
        // The app's own page and boxes, the grays of the system's form rows, and the glass behind a
        // message being written (as measured in a picture).
        let night = AppTheme.ownPlain(.night).bg
        for surface in [night, Self.over(night, Theme.baseSurface, .dark), Self.over(night, Theme.baseSurfaceRaised, .dark), "#1c1c1e", "#2c2c2e", "#3d3832"] {
            XCTAssertGreaterThanOrEqual(AppTheme.contrast(Self.over(surface, Theme.hint, .dark), surface), 4.5, "hint on \(surface)")
        }
        XCTAssertNil(Theme.dangerText(in: .dark))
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
        for theme in Self.colorfulThemes + Self.readyMade {
            store.update(theme: theme, appWide: true)
            // Plain cards on the app's own page have no color to tint with.
            XCTAssertEqual(store.barTint == nil, !store.washesApp)
            for (name, paper, scheme) in papers {
                var surfaces = [("page", paper)]
                if let tint = store.barTint {
                    let solid = Self.over(paper, tint, scheme, inReader: true)
                    surfaces += [("solid", solid), ("glass", AppTheme.mix(paper, solid, 0.9))]
                    tinted += 1
                }
                for (place, surface) in surfaces {
                    let what = "on the \(place) \(surface), \(name), \(theme.cards) cards, \(theme.backdropColor ?? theme.backdrop.rawValue)"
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

    /// Every color a theme gives the readers' controls and sheets keeps the theme's own hue over a
    /// light page, not only over Night's, where it was all Connor saw of it. The app's own Paper
    /// is warm cream with a little of the color, and stays that outside a reader.
    @MainActor
    func testYourColorShowsOverALightPage() throws {
        let store = AppThemeStore.shared
        let before = (theme: store.savedTheme ?? PageTheme(), shown: store.theme != nil)
        defer { store.update(theme: before.theme, appWide: before.shown) }

        func apart(_ a: Double, _ b: Double) -> Double { min(abs(a - b), 360 - abs(a - b)) } // degrees
        let picked = PageTheme(backdrop: .custom, accent: .custom, accentColor: "#c1fffe", backdropColor: "#005871")
        let cards = PageTheme(accent: .custom, accentColor: "#c1fffe", cards: .custom, cardColor: "#6b4a7a")
        for theme in Self.readyMade + [picked, cards] {
            store.update(theme: theme, appWide: true)
            let tone = try XCTUnwrap(theme.backdropColor ?? AppTheme.washStops(theme)?[1] ?? theme.cardColor)
            var colors = [("bar", try XCTUnwrap(store.barTint))]
            if theme.backdropColor == nil, let wash = store.wash { colors += [("page", wash.bg), ("menu", wash.raised)] }
            for (name, color) in colors {
                let what = "\(name), \(theme.backdrop) \(tone)"
                let app = Self.over("#ffffff", color, .light)
                let reader = Self.over("#ffffff", color, .light, inReader: true)
                let colorful = try XCTUnwrap(ColorMath.RGB(reader)).chroma
                XCTAssertLessThan(apart(AppTheme.toHsl(reader).h, AppTheme.toHsl(tone).h), 10, "\(what): \(reader)")
                XCTAssertGreaterThanOrEqual(colorful, 0.05, "\(what): \(reader)")
                XCTAssertEqual(AppTheme.luminance(reader), AppTheme.luminance(app), accuracy: 0.02, "as light as before, \(what)")
                XCTAssertEqual(Self.over("#000000", color, .dark, inReader: true), Self.over("#000000", color, .dark), "Night is as it was, \(what)")
            }
        }
        XCTAssertEqual(AppTheme.readerPaper("#cac3b7", tone: "#2c3e50"), "#b0c7dd")
        // The page of a color you picked is that color, in a sheet over a book too.
        store.update(theme: picked, appWide: true)
        XCTAssertEqual(Self.over("#ffffff", try XCTUnwrap(store.wash).bg, .light, inReader: true), "#005871")
    }

    /// The ready-made themes that color the page.
    private static var readyMade: [PageTheme] {
        AppTheme.presets.map { PageTheme(backdrop: $0.backdrop, accent: $0.accent, font: $0.font) }.filter { AppTheme.washStops($0) != nil }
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
    private static func over(_ under: String, _ color: Color, _ scheme: ColorScheme, onPage: Bool = false, inReader: Bool = false) -> String {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        environment.isOnPage = onPage
        environment.readerTone = inReader ? 2 : 0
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
        // See-through: Night's or Paper's own card with some of your color in it.
        XCTAssertEqual(AppTheme.cardFill(theme, .night), "#324749")
        XCTAssertEqual(AppTheme.cardFill(theme, .paper), "#dcdacd")
        XCTAssertNil(AppTheme.cardFill(PageTheme(backdrop: .rain, accent: .sky), .night))
        theme.cards = .accent
        XCTAssertEqual(AppTheme.cardFill(theme, .night), "#4f4028")
        XCTAssertEqual(AppTheme.cardFill(theme, .paper), "#e7cda3")
        theme.cards = .custom
        theme.cardColor = "#6b4a7a"
        XCTAssertEqual(AppTheme.cardFill(theme, .night), "#533a5d")
        XCTAssertEqual(AppTheme.cardFill(theme, .paper), "#d0c1bb")
        theme.cards = .plain
        XCTAssertEqual(AppTheme.cardFill(theme, .night), "#1b1816")
        XCTAssertEqual(AppTheme.cardFill(theme, .paper), "#efe7d8")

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

    /// Over the color of somebody else's page the Duo's rail is clear glass, so the tab on show is
    /// in ink there and reads as well as the other tabs. On your own pages it keeps your accent.
    @MainActor
    func testTheTabOnShowReadsOverAThemedPage() throws {
        let store = AppThemeStore.shared
        let before = (theme: store.savedTheme ?? PageTheme(), shown: store.theme != nil)
        let page = UUID()
        defer {
            store.hidePage(page)
            store.update(theme: before.theme, appWide: before.shown)
        }
        store.update(theme: PageTheme(), appWide: true)
        for scheme in [ColorScheme.light, .dark] {
            XCTAssertEqual(Self.over("#777777", store.tabMark.ink, scheme), Self.over("#777777", Theme.accent, scheme))
        }
        // The glass over a dark green club page, as it came out in pictures.
        let glass: [(ColorScheme, String)] = [(.light, "#85b39b"), (.dark, "#2f6b4c")]
        for theme in Self.readyMade + [PageTheme(backdrop: .custom, accent: .custom, accentColor: "#e8b86b", backdropColor: "#1d5038")] {
            store.showPage(page, tones: theme.tones)
            for (scheme, ground) in glass {
                let mark = store.tabMark
                let behind = Self.over(ground, mark.fill, scheme)
                XCTAssertGreaterThanOrEqual(AppTheme.contrast(Self.over(behind, mark.ink, scheme), behind), 4.5, "\(theme.backdrop) \(scheme)")
            }
        }
        store.hidePage(page)
        // Your own color fills the glass itself, and your accent is fitted to it.
        store.update(theme: try XCTUnwrap(Self.readyMade.first), appWide: true)
        XCTAssertEqual(Self.over("#777777", store.tabMark.ink, .light), Self.over("#777777", Theme.accent, .light))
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

    /// A theme across the app glows with your theme book on every screen, whatever its color; the
    /// app's own look keeps each screen's own books.
    @MainActor func testAThemeAcrossTheAppGlowsWithYourThemeBook() {
        let store = AppThemeStore(), me = UUID()
        let cover = PageTheme(backdrop: .cover, accent: .cream, font: .serif)
        let book = SpaceBook(id: UUID(), title: "Dune", authors: [], coverUrl: "https://covers.invalid/dune.jpg")
        let bare = SpaceBook(id: UUID(), title: "Piranesi", authors: [], coverUrl: nil)
        store.restore(userId: me)
        store.update(theme: cover, appWide: true, books: [])
        XCTAssertFalse(store.glowsWithCovers, "no book to glow with: each screen keeps its own")
        store.update(theme: cover, appWide: true, books: [bare])
        XCTAssertTrue(store.glowsWithCovers, "a book with no cover glows in its placeholder's color")
        store.update(theme: cover, appWide: true, books: [book, bare])
        XCTAssertTrue(store.glowsWithCovers)
        store.update(theme: cover, appWide: false)
        XCTAssertFalse(store.glowsWithCovers, "switched off: profile only")
        for theme in [PageTheme(backdrop: .rain, accent: .sky, font: .sans), PageTheme(backdrop: .custom, backdropColor: "#f5e6c8")] {
            store.update(theme: theme, appWide: true)
            XCTAssertTrue(store.glowsWithCovers, "over a color too, the same on every tab")
            XCTAssertNotNil(store.wash)
        }
        store.update(theme: PageTheme(backdrop: .glow, accent: .rose, font: .serif), appWide: true)
        XCTAssertFalse(store.glowsWithCovers, "the app's own look, whatever its accent")
        store.update(theme: cover, appWide: true)
        XCTAssertTrue(store.glowsWithCovers, "the books already known are kept")
        // The next launch knows them before anything loads; signing out forgets them.
        let next = AppThemeStore()
        next.restore(userId: me)
        XCTAssertTrue(next.glowsWithCovers)
        next.clear()
        XCTAssertFalse(next.glowsWithCovers)
        store.clear()
    }

    /// Your theme book leads the glow even when it has no cover, or its cover can't be loaded: it
    /// used to be left out, and the first Top 8 book took over.
    @MainActor func testAThemeBookWithNoCoverStillLeadsTheGlow() async {
        let books = [
            SpaceBook(id: UUID(), title: "Piranesi", authors: [], coverUrl: nil),
            SpaceBook(id: UUID(), title: "Dune", authors: [], coverUrl: "https://covers.invalid/dune.jpg"),
        ]
        let glow = GlowBook.list(books)
        XCTAssertEqual(glow.map(\.title), ["Piranesi", "Dune"])
        let bare = await GlowBook.art(Array(glow.prefix(1)))
        XCTAssertEqual(bare.images.count, 1)
        XCTAssertFalse(bare.missed)
        let offline = await GlowBook.art(glow)
        XCTAssertEqual(offline.images.count, 2)
        XCTAssertTrue(offline.missed, "tried again at the next update")
    }

    /// The Blur shelf back is see-through over a theme's color, and the app's own tone without one.
    @MainActor func testTheBlurShelfBackLetsAThemesGlowThrough() throws {
        let blur = ShelfLook(shelf: .glass, back: .blur)
        for scheme in [ColorScheme.dark, .light] {
            var here = EnvironmentValues()
            here.colorScheme = scheme
            func alpha(_ theme: PageTheme?) throws -> Float { try XCTUnwrap(ShelfBackPaint(blur, on: theme)).haze.resolve(in: here).opacity }
            XCTAssertEqual(try alpha(nil), Float(AppTheme.shelfHazeShare), accuracy: 0.01)
            XCTAssertLessThan(try alpha(PageTheme(backdrop: .rain, accent: .sky, font: .sans)), 0.5)
            XCTAssertLessThan(try alpha(PageTheme(backdrop: .cover, accent: .cream, font: .serif)), 0.6)
        }
    }

    func testPresetsMatch() {
        XCTAssertEqual(AppTheme.presets.map(\.id), ["default", "cover", "library", "rain", "night", "meadow", "sunset"])
        XCTAssertEqual(AppTheme.preset(for: PageTheme(backdrop: .meadow, accent: .sage, font: .rounded))?.label, "Meadow")
        XCTAssertNil(AppTheme.preset(for: PageTheme(backdrop: .meadow, accent: .rose, font: .rounded)))
    }
}

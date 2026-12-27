import Foundation

/// Your theme across the whole app (thread "Carry profile themes across the app", 2026-12-16).
///
/// The theme you pick for your profile (presets, or any accent and backdrop color you like)
/// also colors your own Home, Library, Social and You, unless you switch that off. Friends
/// still see it only on your profile. The readers' controls
/// and sheets take it too; the page itself keeps its own Paper, Sepia or Night.
///
/// Readability: whatever accent you pick, the app keeps its hue and nudges its lightness
/// (lighter on Night, darker on Paper) until it reads at 4.5:1 on every surface it can sit
/// on, including the backdrop's color. Colors that already pass are used exactly as picked.
///
/// A backdrop color you pick yourself is drawn exactly as picked, in Night and in Paper alike
/// (Connor, 2026-12-24): the color alone decides whether the page's text is light or dark
/// (textMode), and Night or Paper changes the cards, and what sits like a card (the tab bar,
/// menus). The ready-made themes keep today's wash: no one text color reads on all of their colors.
///
/// Mirrors src/domain/app-theme.ts line for line; src/domain/app-theme.test.ts checks that the
/// numbers here match and AppThemeTests.swift checks both pick the same colors.
enum AppTheme {
    enum Mode { case night, paper }

    /// How strongly a backdrop's colors fill the page, whatever the cover glow is set to: as much
    /// of each color as the faintest text can still be read on (washStrength), up to this.
    static let washMaxNight = 0.75
    static let washMaxPaper = 0.4
    static func washMax(_ mode: Mode) -> Double { mode == .night ? washMaxNight : washMaxPaper }
    /// How strongly the brand glow shows behind a page in the app's own look (--theme-wash).
    static func glowOpacity(_ mode: Mode) -> Double { mode == .night ? 0.3 : 0.15 }

    /// The page, and what text and buttons sit on, in each mode (same as Theme.swift).
    static let bgNight = "#0e0c0b"
    static let bgPaper = "#e6dbc9"
    static let raisedNight = "#1b1816"
    static let raisedPaper = "#efe7d8"
    /// Text on a button filled with the accent.
    static let accentInkNight = "#1d1611"
    static let accentInkPaper = "#fffaf5"
    /// The faintest text on a washed page (Theme.Washed.inkFaint).
    static let washedFaintNight = (color: "#f4efe4", alpha: 0.76)
    static let washedFaintPaper = (color: "#514940", alpha: 1.0)
    /// Night: a glass card, and glass again on top of it. Paper: the sunken fill on the page.
    static let nightGlassAlpha = 0.05
    static let paperSunken = (color: "#211d18", alpha: 0.06)

    static let minContrast = 4.5

    /// The preset accents' Night and Paper tones (cream = the app's own accent).
    static let presetAccents: [PageAccent: (night: String, paper: String)] = [
        .cream: ("#f0b768", "#8d4121"),
        .rose: ("#ec8d82", "#a63f37"),
        .amber: ("#edb055", "#8a5510"),
        .sage: ("#93c4a0", "#3b6849"),
        .sky: ("#86b8e2", "#2c5c85"),
        .lilac: ("#b7a2e3", "#5c4791"),
    ]

    /// The color stops of each washing backdrop (Aurora keeps the app's own glow; Book cover glows with your theme book).
    static let backdropStops: [PageBackdrop: [String]] = [
        .library: ["#7a4b26", "#3b2414", "#a0692f"],
        .rain: ["#5f7d95", "#2c3e50", "#8aa3b5"],
        .night: ["#3b3a6b", "#1b1f4a", "#0f1230", "#3a2f6b"],
        .meadow: ["#6f9a5e", "#3e6b4a", "#c4b85e"],
        .sunset: ["#f2a65a", "#d9645a", "#8a4a7a"],
    ]

    struct Preset: Identifiable {
        let id: String
        let label: String
        let backdrop: PageBackdrop
        let accent: PageAccent
        let font: PageFont
    }

    /// Ready-made themes: one tap sets backdrop, accent and heading font together.
    static let presets: [Preset] = [
        Preset(id: "default", label: "Book Worms", backdrop: .glow, accent: .cream, font: .serif),
        Preset(id: "cover", label: "Book cover", backdrop: .cover, accent: .cream, font: .serif),
        Preset(id: "library", label: "Old library", backdrop: .library, accent: .amber, font: .serif),
        Preset(id: "rain", label: "Rainy window", backdrop: .rain, accent: .sky, font: .sans),
        Preset(id: "night", label: "Night sky", backdrop: .night, accent: .lilac, font: .serif),
        Preset(id: "meadow", label: "Meadow", backdrop: .meadow, accent: .sage, font: .rounded),
        Preset(id: "sunset", label: "Sunset", backdrop: .sunset, accent: .rose, font: .serif),
    ]

    /// Custom colors before any are picked.
    static let defaultCustomAccent = "#5b8def"
    static let defaultCustomBackdrop = "#2f6f73"
    static let defaultCustomCard = "#6b4a7a"

    // MARK: - Colors

    /// "#rrggbb" (lowercase) from "#RRGGBB", "rrggbb" and the like; nil when it isn't one.
    static func normalizeHex(_ value: String?) -> String? {
        guard let raw = value?.trimmingCharacters(in: .whitespaces).lowercased() else { return nil }
        let digits = raw.hasPrefix("#") ? String(raw.dropFirst()) : raw
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit) else { return nil }
        return "#" + digits
    }

    static func rgb(_ hex: String) -> [Double] {
        let digits = Array(hex.dropFirst())
        return [0, 2, 4].map { Double(Int(String(digits[$0 ..< $0 + 2]), radix: 16) ?? 0) }
    }

    static func toHex(_ c: [Double]) -> String {
        // JavaScript's Math.round: halves round up.
        "#" + c.map { String(format: "%02x", Int(max(0, min(255, ($0 + 0.5).rounded(.down))))) }.joined()
    }

    /// `top` at `alpha` over `under`.
    static func mix(_ under: String, _ top: String, _ alpha: Double) -> String {
        let a = rgb(under)
        let b = rgb(top)
        return toHex((0 ..< 3).map { a[$0] + (b[$0] - a[$0]) * alpha })
    }

    static func luminance(_ hex: String) -> Double {
        let c = rgb(hex).map { v -> Double in
            let s = v / 255
            return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]
    }

    static func contrast(_ a: String, _ b: String) -> Double {
        let la = luminance(a)
        let lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    static func toHsl(_ hex: String) -> (h: Double, s: Double, l: Double) {
        let c = rgb(hex).map { $0 / 255 }
        let (r, g, b) = (c[0], c[1], c[2])
        let hi = max(r, g, b)
        let lo = min(r, g, b)
        let l = (hi + lo) / 2
        if hi == lo { return (0, 0, l) }
        let d = hi - lo
        let s = l > 0.5 ? d / (2 - hi - lo) : d / (hi + lo)
        var h: Double
        if hi == r { h = (g - b) / d + (g < b ? 6 : 0) } else if hi == g { h = (b - r) / d + 2 } else { h = (r - g) / d + 4 }
        h /= 6
        return (h, s, l)
    }

    static func fromHsl(_ h: Double, _ s: Double, _ l: Double) -> String {
        if s == 0 { return toHex([l * 255, l * 255, l * 255]) }
        func hue(_ p: Double, _ q: Double, _ t: Double) -> Double {
            var x = t
            if x < 0 { x += 1 }
            if x > 1 { x -= 1 }
            if x < 1.0 / 6 { return p + (q - p) * 6 * x }
            if x < 1.0 / 2 { return q }
            if x < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - x) * 6 }
            return p
        }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        return toHex([hue(p, q, h + 1.0 / 3) * 255, hue(p, q, h) * 255, hue(p, q, h - 1.0 / 3) * 255])
    }

    // MARK: - The theme's colors

    /// The colors a custom backdrop washes with: a lighter tint, the color, a deeper shade.
    static func customStops(_ color: String) -> [String] {
        [mix(color, "#ffffff", 0.25), color, mix(color, "#000000", 0.35)]
    }

    /// A theme's backdrop colors, or nil for Aurora (the app's own glow) and Book cover (a book's).
    static func washStops(_ theme: PageTheme) -> [String]? {
        if theme.backdrop == .custom { return theme.backdropColor.map(customStops) }
        return backdropStops[theme.backdrop]
    }

    /// The backdrop color you picked yourself, which the page shows as it is; nil for every other backdrop.
    static func trueColor(_ theme: PageTheme) -> String? {
        theme.backdrop == .custom ? theme.backdropColor : nil
    }

    /// The hardest thing to read on over a page of this color: Night's lightest, Paper's darkest.
    static func hardestSurface(_ page: String, _ mode: Mode) -> String {
        if mode == .paper { return mix(page, paperSunken.color, paperSunken.alpha) }
        return mix(mix(page, "#ffffff", nightGlassAlpha), "#ffffff", nightGlassAlpha)
    }

    /// The most of `stop` the page can take with its faintest text still at 4.5:1, in steps of 0.01.
    static func washStrength(_ stop: String, _ mode: Mode) -> Double {
        let ink = mode == .night ? washedFaintNight : washedFaintPaper
        var step = Int((washMax(mode) * 100).rounded())
        while step > 0 {
            let surface = hardestSurface(mix(mode == .night ? bgNight : bgPaper, stop, Double(step) / 100), mode)
            if contrast(mix(surface, ink.color, ink.alpha), surface) >= minContrast { break }
            step -= 1
        }
        return Double(step) / 100
    }

    /// The page's own colors under a theme: each backdrop color as strong as text allows.
    static func washColors(_ stops: [String], _ mode: Mode) -> [String] {
        stops.map { mix(mode == .night ? bgNight : bgPaper, $0, washStrength($0, mode)) }
    }

    /// The app's own page and raised panels, for a page with colored cards and no color of its own.
    static func ownPlain(_ mode: Mode) -> (bg: String, raised: String) {
        mode == .night ? (bgNight, raisedNight) : (bgPaper, raisedPaper)
    }

    /// What the page is filled with under a theme, corner to corner: your own color, or the
    /// ready-made theme's. Nil for the app's own glow.
    static func pageColors(_ theme: PageTheme, _ mode: Mode) -> [String]? {
        if let own = trueColor(theme) { return [own, own] }
        return washStops(theme).map { washColors($0, mode) }
    }

    /// A washed page's plain background and raised panels (menus), where the gradient doesn't reach.
    static func pagePlain(_ theme: PageTheme, _ mode: Mode) -> (bg: String, raised: String) {
        // Menus sit like cards, so over your own color they are your cards' color.
        if let own = trueColor(theme) { return (own, cardFill(theme, mode) ?? ownPlain(mode).raised) }
        guard let bg = pageColors(theme, mode)?[1] else { return ownPlain(mode) }
        return (bg, mode == .night ? hardestSurface(bg, mode) : raisedPaper)
    }

    /// What a Paper color of a theme turns into over a book's light page (ReaderPageTrait): `tone`'s
    /// own hue, exactly as light as `paper`, so everything that reads on the one reads on the other.
    /// Paper's colors are a little of the theme in the app's warm cream, which next to a white page
    /// is only beige: Rainy window's blue was gone there. The hue shows at least as much as on
    /// Night, and never so much that a pale panel turns neon.
    static func readerPaper(_ paper: String, tone: String) -> String {
        let (h, s, _) = toHsl(tone)
        let shows = min(max(s, min(s * 1.5, 0.4)), 0.6)
        let light = luminance(paper)
        var out = paper
        for step in 0 ... 400 {
            out = fromHsl(h, shows, 0.2 + Double(step) / 500)
            if luminance(out) >= light { break }
        }
        return out
    }

    /// The light text on a shelf's back (ShelfBackPaint.ink), in either mode.
    static let shelfBackInk = "#f4efe4"
    /// A shelf's back on the app's own page.
    static let ownShelfBackNight = "#3d3731"
    static let ownShelfBackPaper = "#4a3f35"

    /// The faintest text on a shelf's back (a missing book's number), as a share of shelfBackInk.
    static let shelfBackFaint = 0.8

    /// What the Blur shelf back is drawn in (ShelfLook.Back): a deep shade of the page's
    /// color, dark enough in either mode for pale keepsakes to stand out and for light text to
    /// read. Paper's is a little softer. On a Night page nearly that dark already it's a
    /// lighter shade instead, so the back still shows. The same as shelfBackColor in src/domain/app-theme.ts.
    static func shelfBackColor(_ theme: PageTheme, _ mode: Mode) -> String {
        let own = trueColor(theme)
        guard let color = own ?? washStops(theme)?.first, let page = pageColors(theme, mode)?[1] else {
            return mode == .night ? ownShelfBackNight : ownShelfBackPaper
        }
        // A color you picked fills the page as it is, so its own lightness counts, not Night or Paper.
        let side = own.map(textMode) ?? mode
        var back = "#000000"
        for step in 50...100 {
            back = mix(color, "#000000", Double(step) / 100)
            if side == .paper { back = mix(back, "#ffffff", 0.15) }
            if contrast(shelfBackInk, back) >= 7 { break }
        }
        guard side == .night, contrast(back, page) < 1.25 else { return back }
        // As much lighter than the page as the faintest text on a back still reads at.
        var lift = 14
        repeat {
            back = mix(page, "#ffffff", Double(lift) / 100)
            lift -= 1
        } while lift >= 0 && contrast(mix(back, shelfBackInk, shelfBackFaint), back) < minContrast
        return back
    }

    /// How much of a page the Blur shelf back covers.
    static let shelfHazeShare = 0.62

    /// The Blur shelf back in a theme: a veil of white or black exactly as light as the
    /// shelf back's own shade would leave the page, so the glow of your theme book shows through
    /// the bookcase. "Book cover" has no color, only the glow, so its veil is measured on the app's
    /// plain page. Nil in the app's own look, whose haze keeps its own tone. The same as shelfHaze
    /// in src/domain/app-theme.ts.
    static func shelfHaze(_ theme: PageTheme, _ mode: Mode) -> (color: String, alpha: Double)? {
        let plain = theme.backdrop == .cover ? (mode == .night ? bgNight : bgPaper) : nil
        guard let page = pageColors(theme, mode)?[1] ?? plain else { return nil }
        let hazed = luminance(mix(page, shelfBackColor(theme, mode), shelfHazeShare))
        let lighter = hazed > luminance(page)
        let color = lighter ? "#ffffff" : "#000000"
        var percent = 0
        while percent < 100 {
            let veiled = luminance(mix(page, color, Double(percent) / 100))
            if lighter ? veiled >= hazed : veiled <= hazed { break }
            percent += 1
        }
        return (color, Double(percent) / 100)
    }

    /// What the Color shelf back is drawn in: tied to the Cards setting. Cards with a color of
    /// their own lend it: the cards' own fill where that is dark enough (Night, mostly), and a
    /// deeper shade of their color where cards are pale (Paper). See-through cards show the
    /// page, so the back is the page's, as it is when the cards' color is the page's own,
    /// which would hide the back. The same as shelfColorBack in src/domain/app-theme.ts.
    static func shelfColorBack(_ theme: PageTheme, _ mode: Mode) -> String {
        let fromPage = shelfBackColor(theme, mode)
        guard let tone = cardTone(theme, mode), var back = cardFill(theme, mode) else { return fromPage }
        var step = 0
        while step <= 100, contrast(shelfBackInk, back) < 7 {
            back = mix(tone, "#000000", Double(step) / 100)
            step += 1
        }
        let page = pageColors(theme, mode)?[1] ?? ownPlain(mode).bg
        return sameAtAGlance(back, page) ? fromPage : back
    }

    /// How far apart, on any of red, green and blue (0 to 255), two colors must be to tell them apart.
    static let sameAtAGlance: Double = 28

    /// True when two colors are too alike to tell a panel of one from a page of the other.
    static func sameAtAGlance(_ a: String, _ b: String) -> Bool {
        zip(rgb(a), rgb(b)).allSatisfy { abs($0 - $1) < sameAtAGlance }
    }

    /// The accent before it's made readable: the picked color, or the preset's tone in this mode.
    static func accentTone(_ theme: PageTheme, _ mode: Mode) -> String {
        if theme.accent == .custom, let picked = theme.accentColor { return picked }
        let tones = presetAccents[theme.accent] ?? presetAccents[.cream]!
        return mode == .night ? tones.night : tones.paper
    }

    /// The color the Cards setting gives cards, before it's fitted to the page: the solid
    /// panel's, your accent or a color of their own. Nil when they're see-through.
    static func cardTone(_ theme: PageTheme, _ mode: Mode) -> String? {
        switch theme.cards {
        case .match: nil
        case .plain: ownPlain(mode).raised
        case .accent: accentTone(theme, mode)
        case .custom: theme.cardColor
        }
    }

    /// See-through cards over a color you picked: Night's or Paper's own, with up to this much of
    /// your color.
    static func cardBase(_ mode: Mode) -> String { mode == .night ? bgNight : raisedPaper }
    static func cardTintMax(_ mode: Mode) -> Double { mode == .night ? 0.55 : 0.12 }
    /// Chips and fields: a little darker than what they sit on (Theme.Washed.surfaceSunken).
    static func sunken(_ mode: Mode) -> (color: String, alpha: Double) { mode == .night ? ("#000000", 0.18) : paperSunken }

    /// How much of `color` a see-through card lets in with its faintest text still at 4.5:1.
    static func cardTint(_ color: String, _ mode: Mode) -> Double {
        let ink = mode == .night ? washedFaintNight : washedFaintPaper
        var step = Int((cardTintMax(mode) * 100).rounded())
        while step > 0 {
            let card = mix(cardBase(mode), color, Double(step) / 100)
            let surfaces = [card, mix(card, sunken(mode).color, sunken(mode).alpha)]
            if surfaces.allSatisfy({ contrast(mix($0, ink.color, ink.alpha), $0) >= minContrast }) { break }
            step -= 1
        }
        return Double(step) / 100
    }

    /// The color cards are filled with in this mode, as strong as text allows, or nil when
    /// they're see-through over the app's own page or a ready-made theme. Over a color you
    /// picked, see-through cards come out as this color; PageLook draws them as a pane, so the
    /// cover glow shows too.
    static func cardFill(_ theme: PageTheme, _ mode: Mode) -> String? {
        if theme.cards == .match { return trueColor(theme).map { mix(cardBase(mode), $0, cardTint($0, mode)) } }
        guard let tone = cardTone(theme, mode) else { return nil }
        return theme.cards == .plain ? tone : washColors([tone], mode)[0]
    }

    /// True when text needs the firmer tones (Theme.Washed): the page or its cards are filled
    /// with a color.
    static func isWashed(_ theme: PageTheme) -> Bool {
        washStops(theme) != nil || theme.cards == .accent || (theme.cards == .custom && theme.cardColor != nil)
    }

    /// Which mode's text reads on a page of this color: Night's light text or Paper's dark,
    /// whichever stands out more.
    static func textMode(_ color: String) -> Mode {
        contrast("#ffffff", color) >= contrast("#000000", color) ? .night : .paper
    }

    /// Where text goes over a color you picked: straight on the page, or on Night's or Paper's
    /// cards.
    enum Place: CaseIterable { case night, paper, page }

    /// What's under the text there, and which mode's text it is. Nil for every other backdrop.
    static func ground(_ theme: PageTheme, _ place: Place) -> (surface: String, mode: Mode)? {
        guard let own = trueColor(theme) else { return nil }
        let mode: Mode = switch place {
        case .page: textMode(own)
        case .night: .night
        case .paper: .paper
        }
        return (place == .page ? own : cardFill(theme, mode) ?? cardBase(mode), mode)
    }

    /// How strong a soft badge is: half of a deep shade under light text, a little of the color
    /// under dark.
    static func soft(_ mode: Mode) -> Double { mode == .night ? 0.5 : 0.14 }

    static func softColor(_ color: String, _ mode: Mode) -> String { mode == .night ? mix("#000000", color, 0.3) : color }

    /// A soft badge of `color` on `surface`.
    static func softOn(_ surface: String, _ color: String, _ mode: Mode, _ share: Double) -> String {
        mix(surface, softColor(color, mode), share)
    }

    /// The most of a fill, up to `most`, that pure white or black still reads on: under dark text
    /// on a middling color even black only just reads.
    private static func readableShare(_ most: Double, _ mode: Mode, _ fill: (Double) -> String) -> Double {
        var step = Int((most * 100).rounded())
        while step > 0, contrast(tones(mode).strong, fill(Double(step) / 100)) < minContrast { step -= 1 }
        return Double(step) / 100
    }

    /// How strong soft badges are there (softOn), and how deep chips and fields sink (sunken).
    private static func shares(_ surface: String, _ mode: Mode) -> (soft: Double, sunken: Double) {
        (readableShare(soft(mode), mode) { softOn(surface, tones(mode).strong, mode, $0) },
         readableShare(sunken(mode).alpha, mode) { mix(surface, sunken(mode).color, $0) })
    }

    /// Everything accent-colored text or an accent button can sit on in this mode, on the app's
    /// own page or a ready-made theme.
    static func accentSurfaces(_ theme: PageTheme, _ mode: Mode) -> [String] {
        // Paper's own page too: it's a little darker than its cards.
        let own = mode == .night ? [raisedNight, accentInkNight] : [raisedPaper, accentInkPaper, hardestSurface(bgPaper, .paper)]
        let pages = (pageColors(theme, mode) ?? []) + (cardFill(theme, mode).map { [$0] } ?? [])
        return own + pages.map { hardestSurface($0, mode) }
    }

    /// `color` made readable on `surfaces`: same hue, lightness stepped lighter (Night) or
    /// darker (Paper) one percent at a time until it reaches `min` on all of them, and with
    /// `soft` on its own soft badge of that strength there too.
    static func fitAccent(_ color: String, _ mode: Mode, _ surfaces: [String], min needed: Double = minContrast, soft: Double? = nil) -> String {
        func worst(_ c: String) -> Double {
            surfaces.map { s in
                Swift.min(contrast(c, s), soft.map { contrast(c, softOn(s, c, mode, $0)) } ?? 21)
            }.min() ?? 21
        }
        let (h, s, start) = toHsl(color)
        var l = start
        var out = color
        var i = 0
        while i < 100, worst(out) < needed {
            l = max(0, Swift.min(1, l + (mode == .night ? 0.01 : -0.01)))
            out = fromHsl(h, s, l)
            i += 1
        }
        return out
    }

    /// Text and little touches over a color you picked. The numbers are how much of the ink shows.
    struct TextTones: Equatable {
        var ink: String
        /// Pure white or black, for a middling color.
        var strong: String
        var muted: Double
        var faint: Double
        /// A field's edge, at 3:1.
        var edge: Double
        /// Chips and fields: this much of `sunken(_:)` over what they sit on.
        var sunken: Double
        /// Soft badges (softOn).
        var soft: Double
        var success: String
        var warning: String
        var danger: String
        var focus: String
        var ring: String
    }

    /// Where each tone starts: a washed page's (Theme.Washed), firmed up only where your color
    /// needs it.
    static func tones(_ mode: Mode) -> TextTones {
        mode == .night
            ? TextTones(ink: "#f4efe4", strong: "#ffffff", muted: 0.84, faint: 0.76, edge: 0.56, sunken: 0.18, soft: 0.5, success: "#99dab3", warning: "#f3c484", danger: "#f8c1b9", focus: "#d5c8ed", ring: "#f28b7d")
            : TextTones(ink: "#211d18", strong: "#000000", muted: 0.84, faint: 0.78, edge: 0.7, sunken: 0.06, soft: 0.14, success: "#205336", warning: "#663f09", danger: "#901c13", focus: "#513f80", ring: "#8a540c")
    }

    /// The text there over a color you picked: the usual tones, or pure white or black and firmer
    /// grays on a middling color. Nil for every other backdrop, which keeps Theme.Washed.
    static func textTones(_ theme: PageTheme, _ place: Place) -> TextTones? {
        guard let (surface, mode) = ground(theme, place) else { return nil }
        let (soft, sink) = shares(surface, mode)
        let surfaces = [surface, mix(surface, sunken(mode).color, sink)]
        let start = tones(mode)
        let ink = surfaces.allSatisfy { contrast(start.ink, $0) >= 7 } ? start.ink : start.strong
        func share(_ from: Double, _ needed: Double) -> Double {
            var step = Int((from * 100).rounded())
            while step < 100, surfaces.contains(where: { contrast(mix($0, ink, Double(step) / 100), $0) < needed }) { step = min(100, step + 2) }
            return Double(step) / 100
        }
        func status(_ c: String) -> String { fitAccent(c, mode, surfaces, soft: soft) }
        return TextTones(
            ink: ink,
            strong: start.strong,
            muted: share(start.muted, minContrast),
            faint: share(start.faint, minContrast),
            edge: share(start.edge, 3),
            sunken: sink,
            soft: soft,
            success: status(start.success),
            warning: status(start.warning),
            danger: status(start.danger),
            focus: fitAccent(start.focus, mode, surfaces, min: 3),
            ring: fitAccent(start.ring, mode, surfaces, min: 3)
        )
    }

    struct ResolvedAccent: Equatable {
        let night: String
        let paper: String
        /// Straight on the page of a color you picked, in both modes; `night` and `paper` are
        /// then for its cards. Nil for every other backdrop.
        var page: String?
        /// What you picked, for "we lightened it a little" (nil for presets).
        let picked: String?
    }

    /// The accent to draw with in each mode, or nil for Cream on the app's own backdrop and
    /// cards (nothing changes). Presets keep their tones unless the backdrop's or the cards'
    /// color would make them hard to read.
    static func resolveAccent(_ theme: PageTheme) -> ResolvedAccent? {
        let custom = theme.accent == .custom ? theme.accentColor : nil
        if theme.accent == .custom, custom == nil { return nil }
        if theme.accent == .cream, !isWashed(theme) { return nil }
        func fitted(_ place: Place) -> String {
            guard let (surface, mode) = ground(theme, place) else {
                let mode: Mode = place == .paper ? .paper : .night
                return fitAccent(accentTone(theme, mode), mode, accentSurfaces(theme, mode))
            }
            let (soft, sink) = shares(surface, mode)
            let surfaces = [mode == .night ? accentInkNight : accentInkPaper, surface, mix(surface, sunken(mode).color, sink)]
            return fitAccent(accentTone(theme, mode), mode, surfaces, soft: soft)
        }
        return ResolvedAccent(night: fitted(.night), paper: fitted(.paper), page: trueColor(theme) == nil ? nil : fitted(.page), picked: custom)
    }

    /// True when anything differs from the app's own look.
    static func isCustomized(_ theme: PageTheme) -> Bool {
        theme.backdrop != .glow || theme.accent != .cream || theme.font != .serif || theme.cards != .match
    }

    /// Which preset a theme matches, or nil when it's your own mix. Cards are picked apart from
    /// presets, so they don't count.
    static func preset(for theme: PageTheme) -> Preset? {
        presets.first { $0.backdrop == theme.backdrop && $0.accent == theme.accent && $0.font == theme.font }
    }
}

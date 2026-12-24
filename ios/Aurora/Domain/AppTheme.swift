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
    static let bgPaper = "#f5f0e8"
    static let raisedNight = "#1b1816"
    static let raisedPaper = "#fffdf9"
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
        .cream: ("#f0b768", "#a24b26"),
        .rose: ("#ec8d82", "#a63f37"),
        .amber: ("#edb055", "#8a5510"),
        .sage: ("#93c4a0", "#3b6849"),
        .sky: ("#86b8e2", "#2c5c85"),
        .lilac: ("#b7a2e3", "#5c4791"),
    ]

    /// The color stops of each washing backdrop (Aurora and Book cover keep the app's own glow).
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

    /// A theme's backdrop colors, or nil for Aurora and Book cover (the app's own glow).
    static func washStops(_ theme: PageTheme) -> [String]? {
        if theme.backdrop == .custom { return theme.backdropColor.map(customStops) }
        return backdropStops[theme.backdrop]
    }

    /// The colors the page itself is drawn from: a custom backdrop skips the lighter tint, which
    /// turns gray once it's dark enough to read on.
    static func pageStops(_ theme: PageTheme) -> [String]? {
        guard theme.backdrop == .custom else { return washStops(theme) }
        return theme.backdropColor.map { [$0, mix($0, "#000000", 0.12), mix($0, "#000000", 0.35)] }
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

    /// A washed page's plain background and raised panels (menus), where the gradient doesn't reach.
    static func washPlain(_ stops: [String], _ mode: Mode) -> (bg: String, raised: String) {
        let bg = washColors(stops, mode)[1]
        return (bg, mode == .night ? hardestSurface(bg, mode) : raisedPaper)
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
    /// lighter shade instead, so the back still shows. `stops` is nil on the app's own page. The same as shelfBackColor in src/domain/app-theme.ts.
    static func shelfBackColor(_ stops: [String]?, _ mode: Mode) -> String {
        guard let stops, let first = stops.first else { return mode == .night ? ownShelfBackNight : ownShelfBackPaper }
        var back = "#000000"
        for step in 50...100 {
            back = mix(first, "#000000", Double(step) / 100)
            if mode == .paper { back = mix(back, "#ffffff", 0.15) }
            if contrast(shelfBackInk, back) >= 7 { break }
        }
        let page = washColors(stops, mode)[1]
        guard mode == .night, contrast(back, page) < 1.25 else { return back }
        // As much lighter than the page as the faintest text on a back still reads at.
        var lift = 14
        repeat {
            back = mix(page, "#ffffff", Double(lift) / 100)
            lift -= 1
        } while lift >= 0 && contrast(mix(back, shelfBackInk, shelfBackFaint), back) < minContrast
        return back
    }

    /// What the Color shelf back is drawn in: tied to the Cards setting. Cards with a color of
    /// their own lend it: the cards' own fill where that is dark enough (Night, mostly), and a
    /// deeper shade of their color where cards are pale (Paper). See-through cards show the
    /// page, so the back is the page's, as it is when the cards' color is the page's own,
    /// which would hide the back. The same as shelfColorBack in src/domain/app-theme.ts.
    static func shelfColorBack(_ theme: PageTheme, _ mode: Mode) -> String {
        let stops = pageStops(theme)
        let fromPage = shelfBackColor(stops, mode)
        guard let tone = cardTone(theme, mode), var back = cardFill(theme, mode) else { return fromPage }
        var step = 0
        while step <= 100, contrast(shelfBackInk, back) < 7 {
            back = mix(tone, "#000000", Double(step) / 100)
            step += 1
        }
        let page = stops.map { washColors($0, mode)[1] } ?? (mode == .night ? bgNight : bgPaper)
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

    /// The color cards are filled with in this mode, as strong as text allows, or nil when
    /// they're see-through.
    static func cardFill(_ theme: PageTheme, _ mode: Mode) -> String? {
        guard let tone = cardTone(theme, mode) else { return nil }
        return theme.cards == .plain ? tone : washColors([tone], mode)[0]
    }

    /// True when text needs the firmer tones (Theme.Washed): the page or its cards are filled
    /// with a color.
    static func isWashed(_ theme: PageTheme) -> Bool {
        washStops(theme) != nil || theme.cards == .accent || (theme.cards == .custom && theme.cardColor != nil)
    }

    /// Everything accent-colored text or an accent button can sit on, in this mode.
    static func accentSurfaces(_ mode: Mode, _ stops: [String]?, _ card: String? = nil) -> [String] {
        let pages = washColors(stops ?? [], mode) + (card.map { [$0] } ?? [])
        return [ownPlain(mode).raised, mode == .night ? accentInkNight : accentInkPaper] + pages.map { hardestSurface($0, mode) }
    }

    /// `color` made readable on `surfaces`: same hue, lightness stepped lighter (Night) or
    /// darker (Paper) one percent at a time until it reaches 4.5:1 on all of them.
    static func fitAccent(_ color: String, _ mode: Mode, _ surfaces: [String]) -> String {
        func worst(_ c: String) -> Double { surfaces.map { contrast(c, $0) }.min() ?? 21 }
        let (h, s, start) = toHsl(color)
        var l = start
        var out = color
        var i = 0
        while i < 100, worst(out) < minContrast {
            l = max(0, min(1, l + (mode == .night ? 0.01 : -0.01)))
            out = fromHsl(h, s, l)
            i += 1
        }
        return out
    }

    struct ResolvedAccent: Equatable {
        let night: String
        let paper: String
        /// What you picked, for "we lightened it a little" (nil for presets).
        let picked: String?
    }

    /// The accent to draw with in each mode, or nil for Cream on the app's own backdrop and
    /// cards (nothing changes). Presets keep their tones unless the backdrop's or the cards'
    /// color would make them hard to read.
    static func resolveAccent(_ theme: PageTheme) -> ResolvedAccent? {
        let stops = pageStops(theme)
        let custom = theme.accent == .custom ? theme.accentColor : nil
        if theme.accent == .custom, custom == nil { return nil }
        if theme.accent == .cream, !isWashed(theme) { return nil }
        return ResolvedAccent(
            night: fitAccent(accentTone(theme, .night), .night, accentSurfaces(.night, stops, cardFill(theme, .night))),
            paper: fitAccent(accentTone(theme, .paper), .paper, accentSurfaces(.paper, stops, cardFill(theme, .paper))),
            picked: custom
        )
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

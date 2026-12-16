import Foundation

/// Your theme across the whole app (thread "Carry profile themes across the app", 2026-12-16).
///
/// The theme you pick for your profile (presets, or any accent and backdrop color you like)
/// also colors your own Home, Library, Social and You, unless you switch that off. Friends
/// still see it only on your profile. The reader keeps its own Paper and Night.
///
/// Readability: whatever accent you pick, the app keeps its hue and nudges its lightness
/// (lighter on Night, darker on Paper) until it reads at 4.5:1 on every surface it can sit
/// on, including the backdrop's wash. Colors that already pass are used exactly as picked.
///
/// Mirrors src/domain/app-theme.ts line for line; src/domain/app-theme.test.ts checks that the
/// numbers here match and AppThemeTests.swift checks both pick the same colors.
enum AppTheme {
    enum Mode { case night, paper }

    /// How strongly a backdrop's colors wash over the page, before Settings > Appearance scales it.
    static let washNight = 0.3
    static let washPaper = 0.15
    static func washOpacity(_ mode: Mode) -> Double { mode == .night ? washNight : washPaper }

    /// The page, and what text and buttons sit on, in each mode (same as Theme.swift).
    static let bgNight = "#0e0c0b"
    static let bgPaper = "#f5f0e8"
    static let raisedNight = "#1b1816"
    static let raisedPaper = "#fffdf9"
    /// Text on a button filled with the accent.
    static let accentInkNight = "#1d1611"
    static let accentInkPaper = "#fffaf5"
    /// Night's sunken fill (chips, fields), the lightest thing accent text sits on.
    static let nightSunkenAlpha = 0.07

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

    /// Everything accent-colored text or an accent button can sit on, in this mode.
    static func accentSurfaces(_ mode: Mode, _ stops: [String]?) -> [String] {
        var out = mode == .night ? [raisedNight, accentInkNight] : [raisedPaper, accentInkPaper]
        for stop in stops ?? [] {
            let washed = mix(mode == .night ? bgNight : bgPaper, stop, washOpacity(mode))
            out.append(mode == .night ? mix(washed, "#ffffff", nightSunkenAlpha) : washed)
        }
        return out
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

    /// The accent to draw with in each mode, or nil for Cream on the app's own backdrop
    /// (nothing changes). Presets keep their tones unless the backdrop's wash would make them
    /// hard to read.
    static func resolveAccent(_ theme: PageTheme) -> ResolvedAccent? {
        let stops = washStops(theme)
        let custom = theme.accent == .custom ? theme.accentColor : nil
        if theme.accent == .custom, custom == nil { return nil }
        if theme.accent == .cream, stops == nil { return nil }
        guard let base = custom.map({ (night: $0, paper: $0) }) ?? presetAccents[theme.accent] else { return nil }
        return ResolvedAccent(
            night: fitAccent(base.night, .night, accentSurfaces(.night, stops)),
            paper: fitAccent(base.paper, .paper, accentSurfaces(.paper, stops)),
            picked: custom
        )
    }

    /// True when anything differs from the app's own look.
    static func isCustomized(_ theme: PageTheme) -> Bool {
        theme.backdrop != .glow || theme.accent != .cream || theme.font != .serif
    }

    /// Which preset a theme matches, or nil when it's your own mix.
    static func preset(for theme: PageTheme) -> Preset? {
        presets.first { $0.backdrop == theme.backdrop && $0.accent == theme.accent && $0.font == theme.font }
    }
}

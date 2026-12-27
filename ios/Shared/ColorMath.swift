import Foundation

/// Color arithmetic, in one place: reading and writing "#rrggbb", mixing, how light a color is,
/// and whether text can be read on another. Themes, spines, the reader and the widgets all use
/// it. The website's is `src/domain/color.ts`, with the same numbers.
enum ColorMath {
    /// How light a color looks, 0 (black) to 1 (white), as WCAG counts it. Channels 0 to 1.
    static func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
        func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// WCAG contrast of two luminances: 1 (the same) to 21 (black on white). Text needs 4.5.
    static func contrast(_ a: Double, _ b: Double) -> Double {
        (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// A color as the website's rules count it: 0 to 255 a channel.
    struct RGB: Equatable {
        var r: Double, g: Double, b: Double

        init(_ r: Double, _ g: Double, _ b: Double) { (self.r, self.g, self.b) = (r, g, b) }

        /// Nil for anything that isn't exactly "#rrggbb".
        init?(_ hex: String) {
            guard hex.count == 7, hex.hasPrefix("#"), let n = Int(hex.dropFirst(), radix: 16) else { return nil }
            self.init(Double(n >> 16 & 255), Double(n >> 8 & 255), Double(n & 255))
        }

        /// Hue in degrees, saturation and lightness 0 to 1.
        init(hue h: Double, _ s: Double, _ l: Double) {
            let c = (1 - abs(2 * l - 1)) * s
            let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
            let m = l - c / 2
            let (r, g, b) = h < 60 ? (c, x, 0) : h < 120 ? (x, c, 0) : h < 180 ? (0, c, x) : h < 240 ? (0, x, c) : h < 300 ? (x, 0, c) : (c, 0, x)
            self = RGB((r + m) * 255, (g + m) * 255, (b + m) * 255).rounded
        }

        var hsl: (h: Double, s: Double, l: Double) {
            let (r, g, b) = (self.r / 255, self.g / 255, self.b / 255)
            let top = max(r, g, b), low = min(r, g, b)
            let l = (top + low) / 2, d = top - low
            guard d > 0 else { return (0, 0, l) }
            let h = top == r ? ((g - b) / d + 6).truncatingRemainder(dividingBy: 6) : top == g ? (b - r) / d + 2 : (r - g) / d + 4
            return (h * 60, d / (1 - abs(2 * l - 1)), l)
        }

        var hex: String {
            func byte(_ v: Double) -> Int { Int(min(255, max(0, v)).rounded()) }
            return String(format: "#%02x%02x%02x", byte(r), byte(g), byte(b))
        }

        var rounded: RGB { RGB(r.rounded(), g.rounded(), b.rounded()) }
        /// How colorful: 0 for grays, 1 for a pure hue.
        var chroma: Double { (max(r, g, b) - min(r, g, b)) / 255 }
        var luminance: Double { ColorMath.luminance(r / 255, g / 255, b / 255) }

        func contrast(_ other: RGB) -> Double { ColorMath.contrast(luminance, other.luminance) }
        /// This color with `t` (0 to 1) of `other` in it.
        func mixed(_ other: RGB, _ t: Double) -> RGB { RGB(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t) }
    }
}

import Foundation

/// Colours for the bookshelf widget's spines: which colour a cover "is", how that colour is toned
/// to sit on the shelf, and what colour its title is lettered in. Plain numbers, no UIKit, so the
/// app, the widgets and the tests share it.
enum SpineColour {
    /// Red, green and blue, each 0 to 1 (sRGB).
    struct RGB: Equatable {
        var r: Double
        var g: Double
        var b: Double

        init(_ r: Double, _ g: Double, _ b: Double) {
            (self.r, self.g, self.b) = (r, g, b)
        }

        /// "#RRGGBB", else nil.
        init?(hex: String?) {
            guard let hex, hex.hasPrefix("#"), hex.count == 7, let v = Int(hex.dropFirst(), radix: 16) else { return nil }
            self.init(Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
        }

        var hex: String {
            func byte(_ x: Double) -> Int { Int((min(1, max(0, x)) * 255).rounded()) }
            return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
        }

        /// How light the colour is to the eye, 0 (black) to 1 (white): WCAG relative luminance.
        var luminance: Double {
            func linear(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        }

        /// Hue 0 to 1, saturation and brightness 0 to 1.
        var hsb: (h: Double, s: Double, b: Double) {
            let high = max(r, g, b), low = min(r, g, b), span = high - low
            guard span > 0 else { return (0, 0, high) }
            var h: Double
            if high == r {
                h = (g - b) / span
            } else if high == g {
                h = 2 + (b - r) / span
            } else {
                h = 4 + (r - g) / span
            }
            h /= 6
            if h < 0 { h += 1 }
            return (h, span / high, high)
        }

        init(h: Double, s: Double, b: Double) {
            let sector = (h - floor(h)) * 6
            let i = Int(sector) % 6
            let f = sector - floor(sector)
            let p = b * (1 - s), q = b * (1 - s * f), t = b * (1 - s * (1 - f))
            switch i {
            case 0: self.init(b, t, p)
            case 1: self.init(q, b, p)
            case 2: self.init(p, b, t)
            case 3: self.init(p, q, b)
            case 4: self.init(t, p, b)
            default: self.init(b, p, q)
            }
        }

        func mixed(with other: RGB, _ amount: Double) -> RGB {
            RGB(r + (other.r - r) * amount, g + (other.g - g) * amount, b + (other.b - b) * amount)
        }

        /// WCAG contrast against another colour, 1 (none) to 21.
        func contrast(with other: RGB) -> Double {
            let a = luminance, b = other.luminance
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }
    }

    // MARK: The cover's colour

    /// A pixel counts as a colour (not black, white or grey) from this saturation and brightness.
    private static let colourFrom = (saturation: 0.22, brightness: 0.18)
    /// A colour wins over the cover's black, white or grey once it fills this share of the cover.
    private static let colourShare = 0.08

    /// The colour a cover reads as: its biggest patch of one colour, as "#RRGGBB". The average of
    /// a cover is nearly always a muddy brown or grey, so a shelf of averages looks all alike.
    /// Covers that are mostly black, white or grey with no patch of colour give that neutral.
    /// - Parameter rgba: pixels as R, G, B, A bytes; see-through pixels are skipped.
    static func dominant(rgba: [UInt8]) -> String? {
        struct Bin {
            var weight = 0.0, count = 0, r = 0.0, g = 0.0, b = 0.0
            mutating func add(_ p: RGB, _ w: Double) {
                weight += w
                count += 1
                r += p.r * w
                g += p.g * w
                b += p.b * w
            }
            var mean: RGB { RGB(r / weight, g / weight, b / weight) }
        }
        // Twelve hues of 30 degrees (reds kept together across 0), then dark, mid and light neutrals.
        var colours = [Bin](repeating: Bin(), count: 12)
        var neutrals = [Bin](repeating: Bin(), count: 3)
        var total = 0
        var i = 0
        while i + 3 < rgba.count {
            defer { i += 4 }
            guard rgba[i + 3] >= 128 else { continue }
            let pixel = RGB(Double(rgba[i]) / 255, Double(rgba[i + 1]) / 255, Double(rgba[i + 2]) / 255)
            let (h, s, v) = pixel.hsb
            total += 1
            if s >= colourFrom.saturation, v >= colourFrom.brightness {
                let bin = Int(((h * 360 + 15).truncatingRemainder(dividingBy: 360)) / 30) % 12
                // Vivid pixels count for more, so the colour comes out clean, not greyed.
                colours[bin].add(pixel, 0.3 + s * v)
            } else {
                neutrals[v < 0.3 ? 0 : (v > 0.75 ? 2 : 1)].add(pixel, 1)
            }
        }
        guard total > 0 else { return nil }
        if let best = colours.max(by: { $0.weight < $1.weight }), Double(best.count) / Double(total) >= colourShare {
            return best.mean.hex
        }
        if let best = neutrals.max(by: { $0.count < $1.count }), best.count > 0 { return best.mean.hex }
        return colours.max(by: { $0.weight < $1.weight }).flatMap { $0.count > 0 ? $0.mean.hex : nil }
    }

    // MARK: On the shelf

    /// The colour toned for the shelf: never so dark it sinks into the shelf's shadow, never so
    /// bright or so vivid it glares. Hues stay as they are.
    static func shelf(_ colour: RGB) -> RGB {
        let (h, s, v) = colour.hsb
        if s < 0.15 {
            // Blacks, greys and whites: charcoal to cream, warmed a touch like cloth and paper.
            let tone = min(0.84, max(0.26, v))
            return RGB(tone, tone * 0.97, tone * 0.92)
        }
        return RGB(h: h, s: min(0.72, max(0.32, s)), b: min(0.78, max(0.36, v)))
    }

    // MARK: Lettering

    private static let cream = RGB(0.96, 0.89, 0.76)
    private static let umber = RGB(0.13, 0.09, 0.07)
    /// The contrast the lettering aims for: enough to read at spine size, well short of stark.
    static let letteringContrast = 3.6
    /// The most the spine's colour gives way to cream or umber, so some of it always shows through.
    private static let letteringLimit = 0.86

    /// The colour a title is lettered in on a spine of this colour: the spine's own colour, lifted
    /// toward cream or sunk toward umber (whichever reads better on it), only as far as it takes
    /// to read. It looks stamped into the cloth rather than printed in white on top.
    static func lettering(on spine: RGB) -> RGB {
        let toward = umber.contrast(with: spine) > cream.contrast(with: spine) ? umber : cream
        var amount = 0.3
        var ink = spine.mixed(with: toward, amount)
        while ink.contrast(with: spine) < letteringContrast, amount < letteringLimit - 0.001 {
            amount += 0.04
            ink = spine.mixed(with: toward, amount)
        }
        return ink
    }
}

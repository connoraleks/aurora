import Foundation

/// Book spines for the bookcase's Spines view: every book that isn't being read stands spine
/// out. Thickness from its pages, a slightly different height per title, its cover's colors
/// (toned when it's drawn, see `paint`), and a type style and a binding that fit its genre
/// (SpineBindings.swift). Books of one series share a binding and a height. Every size is a share of the shelf's height (the
/// tallest a spine can be). Mirrors src/domain/spines.ts, which spines.test.ts checks this
/// file against; the colors themselves are worked out by the website and kept in
/// cover_palettes (see SpineColors). Shared with the widgets, whose Year bookshelf draws the
/// same spines a size smaller (WidgetSpines).
enum Spines {
    struct Palette: Equatable, Hashable, Codable {
        let base: String
        let accent: String
        let ink: String
    }

    enum Style: String, CaseIterable {
        case engraved, tech, condensed, poster, heavy, bookish, rounded, plain
    }

    struct TypeStyle {
        /// Shown in capitals, a little spaced.
        let upper: Bool
        /// How big the title is set, against the plain style.
        let scale: Double
        /// The bundled face (PostScript name); nil = the system serif.
        let font: String?
    }

    struct Layout: Equatable {
        struct Title: Equatable {
            let box: Rect
            /// One line, or two when that sets it bigger.
            let lines: [String]
            let size: Double
        }

        struct Author: Equatable {
            let box: Rect
            let text: String
            let size: Double
            /// Set level, in the title's face (between raised bands).
            let across: Bool
        }

        let width: Double
        let height: Double
        let style: Style
        let binding: Binding
        let marks: [Mark]
        let title: Title
        /// The surname, or nil when it would crowd the title.
        let author: Author?
    }

    // MARK: Size

    static let defaultPages = 320
    static let minWidth = 0.11
    static let maxWidth = 0.36
    static let thicken = 1.35
    static let minHeight = 0.86

    /// The page count a spine is drawn from: the reader's copy, else the catalog's.
    static func pages(_ copy: Int?, _ catalog: Int?) -> Int {
        for p in [copy, catalog] { if let p, p > 0 { return min(p, 5000) } }
        return defaultPages
    }

    static func width(pages: Int) -> Double {
        let inches = Double(pages) / 444 + 0.06
        return round4(min(maxWidth, max(minWidth, inches / 8.25 * thicken)))
    }

    static func height(title: String) -> Double {
        round4(minHeight + (1 - minHeight) * hash(title))
    }

    /// FNV-1a over the title's UTF-16 code units, as 0…1 (JavaScript's charCodeAt).
    static func hash(_ title: String) -> Double {
        var h: UInt32 = 2166136261
        for unit in title.utf16 {
            h ^= UInt32(unit)
            h = h &* 16777619
        }
        return Double(h) / 4294967295
    }

    // MARK: Type

    static let types: [Style: TypeStyle] = [
        .engraved: TypeStyle(upper: true, scale: 0.9, font: "Cinzel-Bold"),
        .tech: TypeStyle(upper: true, scale: 0.82, font: "Exo2-Bold"),
        .condensed: TypeStyle(upper: true, scale: 1, font: "Oswald-SemiBold"),
        .poster: TypeStyle(upper: true, scale: 1.15, font: "BebasNeue-Regular"),
        .heavy: TypeStyle(upper: true, scale: 1, font: "Anton-Regular"),
        .bookish: TypeStyle(upper: false, scale: 0.85, font: "LibreBaskerville-Bold"),
        .rounded: TypeStyle(upper: false, scale: 0.95, font: "Fredoka-SemiBold"),
        .plain: TypeStyle(upper: false, scale: 0.9, font: nil),
    ]

    static let genreStyles: [String: Style] = [
        "fantasy": .engraved, "historical-fiction": .engraved, "religion": .engraved,
        "science-fiction": .tech, "science": .tech,
        "horror": .condensed, "true-crime": .condensed, "mystery": .condensed,
        "thriller": .poster, "young-adult": .poster, "adventure": .poster, "business": .poster,
        "dystopian": .heavy,
        "classics": .bookish, "literary-fiction": .bookish, "poetry": .bookish, "history": .bookish, "biography": .bookish,
        "memoir": .bookish, "philosophy": .bookish, "short-stories": .bookish, "politics": .bookish, "plays": .bookish,
        "humor": .rounded, "children": .rounded, "cooking": .rounded, "graphic-novels": .rounded, "self-help": .rounded,
    ]

    static func style(genre: String?) -> Style {
        genre.flatMap { genreStyles[$0] } ?? .plain
    }

    // MARK: Layout

    static let authorMinWidth = 0.17
    static let capsTracking = 0.04
    static let authorTracking = 0.08
    static let lineHeight = 1.12
    static let oneLine = 0.62
    static let twoLineGain = 1.12
    static let titleSmall = 0.042
    static let titleGood = 0.05
    static let titleMin = 0.028
    static let authorSize = 0.047
    static let authorMaxLength = 0.25
    static let authorMin = 0.03
    static let authorCost = 0.68

    /// Curly apostrophes drawn straight, spaces tidied.
    static func text(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{2018}", with: "'").replacingOccurrences(of: "\u{2019}", with: "'")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func surname(_ author: String?) -> String? {
        let words = text((author ?? "").replacingOccurrences(of: ".", with: ". ")).split(separator: " ")
        return words.last.map(String.init)
    }

    /// A title split in two at the space nearest its middle (by UTF-16 length, as the website does).
    static func split(_ title: String) -> (String, String)? {
        let units = Array(title.utf16)
        let mid = Double(units.count) / 2
        var best = -1
        for (i, u) in units.enumerated() where u == 32 {
            if best < 0 || abs(Double(i) - mid) < abs(Double(best) - mid) { best = i }
        }
        guard best >= 0 else { return nil }
        let first = String(decoding: units[..<best], as: UTF16.self)
        let second = String(decoding: units[(best + 1)...], as: UTF16.self)
        return (first, second)
    }

    /// The main title, without a subtitle or a series note.
    static func mainTitle(_ title: String) -> String {
        var short = title
        for mark in [": ", " (", " [", " - ", " \u{2013} ", " \u{2014} "] {
            if let cut = short.range(of: mark) { short = String(short[..<cut.lowerBound]) }
        }
        short = short.trimmingCharacters(in: .whitespacesAndNewlines)
        return short.isEmpty ? title.trimmingCharacters(in: .whitespacesAndNewlines) : short
    }

    /// How long a line runs at type size 1, from the faces' own letter widths. No style = the author's.
    static func textLength(_ text: String, _ style: Style?) -> Double {
        let upper = style.map { types[$0]!.upper } ?? true
        let tracking = style == nil ? authorTracking : upper ? capsTracking : 0
        let widths = advances[style?.rawValue ?? "author"]!
        var sum = 0.0
        for letter in (upper ? text.uppercased() : text).decomposedStringWithCanonicalMapping.unicodeScalars {
            switch letter.properties.generalCategory {
            case .nonspacingMark, .spacingMark, .enclosingMark: continue
            default: break
            }
            let i = Int(letter.value) - 32
            // A letter the table doesn't have: Chinese, Japanese and Korean are square, others average.
            let width = widths.indices.contains(i) ? widths[i] : letter.value >= 0x2E80 ? 1050 : 640
            sum += Double(width) / 1000 + tracking
        }
        return sum
    }

    /// A title as big as it goes in its box: on one line, or on two when that's clearly bigger.
    static func fitTitle(_ title: String, _ style: Style, _ box: Rect, _ most: Double) -> (lines: [String], size: Double) {
        let scale = types[style]!.scale
        func fits(_ line: String) -> Double { box.h / max(0.01, textLength(line, style)) }
        let one = min(most * scale, box.w * oneLine * max(1, scale), fits(title))
        if let parts = split(title) {
            let two = min(most * scale * 0.86, box.w / (2 * lineHeight), fits(parts.0), fits(parts.1))
            if two > one * twoLineGain { return ([parts.0, parts.1], two) }
        }
        return ([title], one)
    }

    /// - Parameter series: the key of the series it's in (SeriesShelf.key), so its books match.
    static func layout(title rawTitle: String, author rawAuthor: String?, pages: Int, genre: String?, series: String? = nil) -> Layout {
        let key = series.flatMap { $0.isEmpty ? nil : $0 } ?? rawTitle
        let width = width(pages: pages)
        let height = height(title: key)
        let style = style(genre: genre)
        let binding = binding(genre: genre, key: key)
        let t = text(rawTitle)
        let full = t.isEmpty ? "Untitled" : t

        func set(_ author: Double) -> (frame: Frame, title: (lines: [String], size: Double)) {
            let frame = frame(binding, width: width, height: height, author: author)
            var title = fitTitle(full, style, frame.title, frame.titleMax)
            if title.size < titleSmall {
                let short = fitTitle(mainTitle(full), style, frame.title, frame.titleMax)
                if short.size > title.size { title = short }
            }
            return (frame, title)
        }

        var drawn = set(0)
        var author: Layout.Author?
        if width >= authorMinWidth, let name = surname(rawAuthor) {
            // Between raised bands the author is set across the spine, in the title's own face.
            let across = binding == .bands
            let long = textLength(name, across ? style : nil)
            let withAuthor = set(across ? 1 : min(authorMaxLength, long * authorSize + 0.01))
            let box = withAuthor.frame.author!
            let size = min(authorSize, across ? box.h * 0.8 : width * 0.42, (across ? box.w : box.h) / long)
            // A jacket is made to carry its author, so there the title gives up more.
            let least = binding == .jacket ? authorCost * 0.75 : authorCost
            if size >= authorMin, withAuthor.title.size >= min(drawn.title.size * 0.95, max(titleGood, drawn.title.size * least)) {
                drawn = withAuthor
                author = Layout.Author(box: round4(box), text: name, size: round4(size), across: across)
            }
        }
        return Layout(width: width, height: height, style: style, binding: binding,
                      marks: drawn.frame.marks.map { Mark(kind: $0.kind, box: round4($0.box)) },
                      title: Layout.Title(box: round4(drawn.frame.title), lines: drawn.title.lines, size: round4(max(drawn.title.size, titleMin))),
                      author: author)
    }

    private static func round4(_ b: Rect) -> Rect { Rect(x: round4(b.x), y: round4(b.y), w: round4(b.w), h: round4(b.h)) }

    // MARK: Colors

    /// Stand-in cloths for a spine whose cover colors aren't known yet, picked by its title.
    static let cloths: [Palette] = [
        Palette(base: "#2f3e5c", accent: "#c9a45c", ink: "#f4ebdd"),
        Palette(base: "#6b2630", accent: "#e2c08d", ink: "#f4ebdd"),
        Palette(base: "#2e4a3a", accent: "#d8c49a", ink: "#f4ebdd"),
        Palette(base: "#d9cdb4", accent: "#7a3b2e", ink: "#1b1a1f"),
        Palette(base: "#3a3340", accent: "#b9a2d0", ink: "#f4ebdd"),
        Palette(base: "#8a5a2b", accent: "#f0d9a8", ink: "#f4ebdd"),
        Palette(base: "#c4d3d6", accent: "#2f5560", ink: "#1b1a1f"),
        Palette(base: "#1f2429", accent: "#d06a4e", ink: "#f4ebdd"),
    ]

    static func fallback(title: String) -> Palette {
        cloths[Int(hash(title) * Double(cloths.count)) % cloths.count]
    }

    /// A palette from the website, checked: three #rrggbb colors, else nil.
    static func checked(_ p: Palette) -> Palette? {
        let ok = [p.base, p.accent, p.ink].allSatisfy { $0.range(of: #"^#[0-9a-fA-F]{6}$"#, options: .regularExpression) != nil }
        return ok ? Palette(base: p.base.lowercased(), accent: p.accent.lowercased(), ink: p.ink.lowercased()) : nil
    }

    /// What a spine is painted with: its palette, toned, and the colors that follow from it.
    struct Paint: Equatable {
        let base: String
        let accent: String
        let ink: String
        /// A block of the accent color that lettering stands on, and that lettering.
        let plate: String
        let plateInk: String
        /// A pasted title label and its lettering.
        let paper: String
        let paperInk: String
    }

    /// A palette as it would come off a press: no pure black cloth, no colors only a screen can
    /// show. A black cover becomes a very dark cloth leaning to its accent; vivid ones are calmed.
    /// The lettering still reads at 4.5:1 on whatever it stands on. Mirrors spinePaint on the website.
    static func paint(_ palette: Palette) -> Paint {
        let cover = RGB(palette.base) ?? RGB(128, 128, 128), vivid = RGB(palette.accent) ?? cover
        var (h, s, l) = cover.hsl
        if l < 0.13 {
            if cover.chroma < 0.06, vivid.chroma > 0.2 {
                h = vivid.hsl.0
                s = 0.1
            }
            s = min(s, 0.26)
            l = 0.085 + l * 0.5
        } else {
            s = min(s, l > 0.3 && l < 0.7 ? 0.62 : 0.7)
            if l > 0.93 { l = 0.91 }
            if cover.chroma > 0.7 {
                l = min(l, 0.36)
                s = min(s, 0.56)
            }
        }
        var base = RGB(hue: h, s, l)
        let dark = RGB.light.contrast(base) >= RGB.dark.contrast(base)
        let toward = dark ? RGB.light : RGB.dark

        func calm(_ c: RGB) -> RGB {
            guard c.chroma > 0.55 else { return c }
            let (h, s, l) = c.hsl
            return RGB(hue: h, min(s, 0.66), min(0.68, max(l, 0.5)))
        }
        var accent = calm(vivid)
        let ink = (palette.ink == palette.accent ? accent : RGB(palette.ink) ?? toward).untilReads(on: base, toward: toward)
        // A cloth in between light and dark carries neither, so it gives way.
        for _ in 0 ..< 20 where ink.contrast(base) < 4.5 { base = base.mixed(dark ? .black : .white, 0.06).rounded }
        if accent.contrast(base) < 1.9 { accent = accent.mixed(toward, 0.35).rounded }

        let plateInk = RGB.ink.contrast(accent) >= RGB.cream.contrast(accent) ? RGB.ink : .cream
        let plate = accent.untilReads(on: plateInk, toward: plateInk == .ink ? .white : .black)
        let paper = (base.luminance > 0.3 ? base.mixed(.black, 0.72) : RGB.paper.mixed(accent, 0.1)).rounded
        let paperInk = RGB.ink.contrast(paper) >= RGB.cream.contrast(paper) ? RGB.ink : .cream
        return Paint(base: base.hex, accent: accent.hex, ink: ink.hex, plate: plate.hex, plateInk: plateInk.hex, paper: paper.hex, paperInk: paperInk.hex)
    }

    /// A color as the website's rules count it: 0 to 255 a channel.
    private struct RGB: Equatable {
        var r: Double, g: Double, b: Double

        static let black = RGB(0, 0, 0), white = RGB(255, 255, 255)
        static let light = RGB(250, 243, 230), dark = RGB(20, 18, 22)
        static let cream = RGB("#f4ebdd")!, ink = RGB("#1b1a1f")!, paper = RGB("#efe3c8")!

        init(_ r: Double, _ g: Double, _ b: Double) { (self.r, self.g, self.b) = (r, g, b) }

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

        var hsl: (Double, Double, Double) {
            let (r, g, b) = (self.r / 255, self.g / 255, self.b / 255)
            let top = max(r, g, b), low = min(r, g, b)
            let l = (top + low) / 2, d = top - low
            guard d > 0 else { return (0, 0, l) }
            let h = top == r ? ((g - b) / d + 6).truncatingRemainder(dividingBy: 6) : top == g ? (b - r) / d + 2 : (r - g) / d + 4
            return (h * 60, d / (1 - abs(2 * l - 1)), l)
        }

        var hex: String { String(format: "#%02x%02x%02x", Int(r.rounded()), Int(g.rounded()), Int(b.rounded())) }
        var rounded: RGB { RGB(r.rounded(), g.rounded(), b.rounded()) }
        var chroma: Double { (max(r, g, b) - min(r, g, b)) / 255 }

        var luminance: Double {
            func channel(_ v: Double) -> Double {
                let s = v / 255
                return s <= 0.03928 ? s / 12.92 : pow((s + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
        }

        func contrast(_ other: RGB) -> Double {
            let (a, b) = (luminance, other.luminance)
            return (max(a, b) + 0.05) / (min(a, b) + 0.05)
        }

        func mixed(_ other: RGB, _ t: Double) -> RGB { RGB(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t) }

        /// Mixed toward `target` a little at a time until it stands out from `other` enough to read.
        func untilReads(on other: RGB, toward target: RGB) -> RGB {
            var c = self
            for _ in 0 ..< 40 where c.contrast(other) < 4.6 { c = c.mixed(target, 0.12).rounded }
            return c
        }
    }

    private static func round4(_ v: Double) -> Double { (v * 10000).rounded() / 10000 }
}

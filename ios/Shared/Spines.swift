import Foundation

/// Book spines for the bookcase's Spines view: every book that isn't being read stands spine
/// out. Thickness from its pages, a slightly different height per title, its cover's colors
/// and a type style that fits its genre. Every size is a share of the shelf's height (the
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
        /// A letter's average advance, as a share of the type size.
        let advance: Double
        /// The bundled face (PostScript name); nil = the system serif.
        let font: String?
    }

    struct Layout: Equatable {
        let width: Double
        let height: Double
        let style: Style
        let lines: [String]
        let titleSize: Double
        let author: String?
        let authorSize: Double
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
        .engraved: TypeStyle(upper: true, scale: 0.9, advance: 0.78, font: "Cinzel-Bold"),
        .tech: TypeStyle(upper: true, scale: 0.82, advance: 0.7, font: "Exo2-Bold"),
        .condensed: TypeStyle(upper: true, scale: 1, advance: 0.52, font: "Oswald-SemiBold"),
        .poster: TypeStyle(upper: true, scale: 1.15, advance: 0.44, font: "BebasNeue-Regular"),
        .heavy: TypeStyle(upper: true, scale: 1, advance: 0.52, font: "Anton-Regular"),
        .bookish: TypeStyle(upper: false, scale: 0.85, advance: 0.56, font: "LibreBaskerville-Bold"),
        .rounded: TypeStyle(upper: false, scale: 0.95, advance: 0.53, font: "Fredoka-SemiBold"),
        .plain: TypeStyle(upper: false, scale: 0.9, advance: 0.52, font: nil),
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

    /// The two accent bands near the top: where, and how strong.
    static let bands: [(top: Double, opacity: Double)] = [(0.047, 0.9), (0.073, 0.5)]
    static let bandHeight = 0.013
    static let titleTop = 0.107
    static let titleBottom = 0.027
    static let authorMinWidth = 0.18
    static let twoLineMinWidth = 0.2
    static let titleMax = 0.09
    static let titleMin = 0.05
    static let lineHeight = 1.18
    static let authorMin = 0.043
    static let authorMax = 0.05
    static let authorAdvance = 0.72
    static let authorPad = 0.1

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

    static func layout(title rawTitle: String, author rawAuthor: String?, pages: Int, genre: String?) -> Layout {
        let width = width(pages: pages)
        let height = height(title: rawTitle)
        let style = style(genre: genre)
        let type = types[style]!
        let t = text(rawTitle)
        let title = t.isEmpty ? "Untitled" : t

        var author = width >= authorMinWidth ? surname(rawAuthor) : nil
        let authorSize = round4(min(authorMax, max(authorMin, width * 0.3)))
        var authorRoom = author.map { Double($0.utf16.count) * authorAdvance * authorSize + authorPad } ?? 0
        if author != nil, authorRoom > height * 0.45 {
            author = nil
            authorRoom = 0
        }
        let room = height - titleTop - titleBottom - authorRoom
        let biggest = min(width * 0.5, titleMax) * type.scale
        func fit(_ s: String) -> Double { room / (Double(max(1, s.utf16.count)) * type.advance) }

        let one = min(biggest, fit(title))
        var lines = [title]
        var size = one
        if one < max(titleMin, width * 0.3), width >= twoLineMinWidth, let two = split(title) {
            let across = width * 0.86 / (2 * lineHeight)
            let both = min(width * 0.34 * type.scale, across, fit(two.0), fit(two.1))
            if both > one {
                lines = [two.0, two.1]
                size = both
            }
        }
        return Layout(width: width, height: height, style: style, lines: lines, titleSize: round4(max(size, titleMin * 0.8)),
                      author: author, authorSize: authorSize)
    }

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

    private static func round4(_ v: Double) -> Double { (v * 10000).rounded() / 10000 }
}

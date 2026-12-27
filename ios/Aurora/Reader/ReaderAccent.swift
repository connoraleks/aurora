import ReaderKit
import UIKit

/// Your theme's accent on a book's page: the highlights you make, the text you are selecting,
/// and the marks that follow a voice or point at your place. The page keeps its own Paper,
/// Sepia or Night, so the accent is fitted to that page, not to the app's screens. In the app's
/// own look it is the app's accent: amber on dark pages, terracotta on light ones.
@MainActor
enum ReaderAccent {
    /// Solid, for small marks: the bar beside a line, the ends of a selection, dotted underlines.
    static func mark(on page: ReaderTheme, theme: PageTheme? = AppThemeStore.shared.theme) -> UIColor {
        UIColor(hex: markHex(on: page, theme: theme))
    }

    /// Behind highlighted words, as strong on the page for every accent.
    static func highlight(on page: ReaderTheme, theme: PageTheme? = AppThemeStore.shared.theme) -> UIColor {
        let wash = highlightWash(on: page, theme: theme)
        return UIColor(hex: wash.color, alpha: wash.alpha)
    }

    static func markHex(on page: ReaderTheme, theme: PageTheme?) -> String {
        let key = Key(tone: AppTheme.accentTone(theme ?? PageTheme(), page.isDark ? .night : .paper), page: page)
        if let known = marks[key] { return known }
        let mark = AppTheme.fitAccent(key.tone, page.isDark ? .night : .paper, [hex(page.background)])
        marks[key] = mark
        return mark
    }

    /// The accent's hue, as light or as dark as it takes to stand out from the page by `standsOut`.
    /// Text on it then keeps all of its contrast but that much, whatever color you picked. A
    /// ready-made theme's Night tone gives the hue on light pages too: the app's own is amber
    /// there and terracotta on Paper, and amber looks like a highlighter on both.
    static func highlightWash(on page: ReaderTheme, theme: PageTheme?) -> (color: String, alpha: Double) {
        let key = Key(tone: AppTheme.accentTone(theme ?? PageTheme(), .night), page: page)
        let alpha = page.isDark ? 0.6 : 0.55
        if let known = washes[key] { return (known, alpha) }
        let paper = hex(page.background)
        let (h, s, _) = AppTheme.toHsl(key.tone)
        var color = key.tone
        for step in 5 ... 95 {
            let l = Double(step) / 100
            color = AppTheme.fromHsl(h, s, page.isDark ? l : 1 - l)
            if AppTheme.contrast(AppTheme.mix(paper, color, alpha), paper) >= standsOut(page) { break }
        }
        washes[key] = color
        return (color, alpha)
    }

    /// How far a highlight stands out from the page (a contrast ratio): about as far as the five
    /// fixed colors do.
    static func standsOut(_ page: ReaderTheme) -> Double { page.isDark ? 2.3 : 1.35 }

    static func hex(_ color: RGBA) -> String { AppTheme.toHex([color.r * 255, color.g * 255, color.b * 255]) }

    /// Worked out once for each accent and page: they are asked for on every word read along.
    private struct Key: Hashable {
        let tone: String
        let page: ReaderTheme
    }

    private static var marks: [Key: String] = [:]
    private static var washes: [Key: String] = [:]
}

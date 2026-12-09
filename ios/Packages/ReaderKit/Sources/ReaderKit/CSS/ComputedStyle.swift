import Foundation

public enum TextAlign: Hashable { case start, center, end, justify }
public enum Display: Hashable { case block, inline, listItem, none, table, tableRow, tableCell }
public enum ListStyle: Hashable { case none, disc, circle, square, decimal, lowerAlpha, upperAlpha, lowerRoman, upperRoman }
public enum VerticalAlign: Hashable { case baseline, sup, sub }
public enum TextTransform: Hashable { case none, uppercase, lowercase, capitalize }

/// The resolved style of one element: what the cascade produced, in points.
public struct ComputedStyle: Hashable {
    public var fontFamilies: [String]
    public var fontSize: Double
    public var fontWeight: Int
    public var italic: Bool
    public var smallCaps: Bool
    /// Multiple of the font size; nil means "normal".
    public var lineHeight: Double?
    public var textAlign: TextAlign
    public var textIndent: Double
    public var marginTop: Double
    public var marginBottom: Double
    public var marginLeft: Double
    public var marginRight: Double
    public var paddingLeft: Double
    public var paddingRight: Double
    public var paddingTop: Double
    public var paddingBottom: Double
    /// `min-height`, in points; 0 when unset.
    public var minHeight: Double
    public var letterSpacing: Double
    public var textTransform: TextTransform
    public var underline: Bool
    public var strikethrough: Bool
    public var color: RGBA?
    public var backgroundColor: RGBA?
    public var display: Display
    public var listStyle: ListStyle
    public var breakBefore: Bool
    public var breakAfter: Bool
    public var verticalAlign: VerticalAlign
    public var width: CSSLength?
    public var height: CSSLength?
    /// `white-space: pre` and friends.
    public var preservesWhitespace: Bool

    public static let root = ComputedStyle(
        fontFamilies: ["serif"], fontSize: 16, fontWeight: 400, italic: false, smallCaps: false, lineHeight: nil,
        textAlign: .start, textIndent: 0, marginTop: 0, marginBottom: 0, marginLeft: 0, marginRight: 0,
        paddingLeft: 0, paddingRight: 0, paddingTop: 0, paddingBottom: 0, minHeight: 0, letterSpacing: 0, textTransform: .none, underline: false, strikethrough: false,
        color: nil, backgroundColor: nil, display: .block, listStyle: .none, breakBefore: false, breakAfter: false,
        verticalAlign: .baseline, width: nil, height: nil, preservesWhitespace: false
    )

    /// What a child starts from: inherited properties kept, the rest reset.
    func inheritedByChild() -> ComputedStyle {
        var child = self
        child.marginTop = 0
        child.marginBottom = 0
        child.marginLeft = 0
        child.marginRight = 0
        child.paddingLeft = 0
        child.paddingRight = 0
        child.paddingTop = 0
        child.paddingBottom = 0
        child.minHeight = 0
        child.backgroundColor = nil
        child.display = .inline
        child.breakBefore = false
        child.breakAfter = false
        child.verticalAlign = .baseline
        child.width = nil
        child.height = nil
        return child
    }
}

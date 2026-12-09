import Foundation

#if canImport(UIKit)
import UIKit
public typealias PlatformFont = UIFont
public typealias PlatformColor = UIColor
public typealias PlatformImage = UIImage
public typealias PlatformFontDescriptor = UIFontDescriptor
#else
import AppKit
public typealias PlatformFont = NSFont
public typealias PlatformColor = NSColor
public typealias PlatformImage = NSImage
public typealias PlatformFontDescriptor = NSFontDescriptor
#endif

/// A colour as plain numbers, so styles stay `Hashable` and platform-free.
public struct RGBA: Hashable, Codable {
    public var r: Double
    public var g: Double
    public var b: Double
    public var a: Double

    public init(r: Double, g: Double, b: Double, a: Double = 1) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public init(hex: UInt32, alpha: Double = 1) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
        a = alpha
    }

    /// Relative luminance, 0 (black) to 1 (white).
    public var luminance: Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }

    /// `self` moved `amount` (0–1) of the way towards `other`.
    public func mixed(with other: RGBA, amount: Double) -> RGBA {
        RGBA(r: r + (other.r - r) * amount, g: g + (other.g - g) * amount, b: b + (other.b - b) * amount, a: a)
    }

    public var platformColor: PlatformColor {
        #if canImport(UIKit)
        return UIColor(red: r, green: g, blue: b, alpha: a)
        #else
        return NSColor(srgbRed: r, green: g, blue: b, alpha: a)
        #endif
    }
}

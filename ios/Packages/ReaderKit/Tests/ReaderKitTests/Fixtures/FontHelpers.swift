import Foundation
@testable import ReaderKit
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

func isItalic(_ font: PlatformFont) -> Bool {
    #if canImport(UIKit)
    return font.fontDescriptor.symbolicTraits.contains(.traitItalic)
    #else
    return font.fontDescriptor.symbolicTraits.contains(.italic)
    #endif
}

func isBold(_ font: PlatformFont) -> Bool {
    #if canImport(UIKit)
    return font.fontDescriptor.symbolicTraits.contains(.traitBold)
    #else
    return font.fontDescriptor.symbolicTraits.contains(.bold)
    #endif
}

/// A plain one-colour bitmap of the given size, in points.
func solidImage(size: CGSize) -> PlatformImage {
    #if canImport(UIKit)
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { context in
        UIColor.gray.setFill()
        context.fill(CGRect(origin: .zero, size: size))
    }
    #else
    let image = NSImage(size: size)
    image.lockFocus()
    NSColor.gray.setFill()
    NSRect(origin: .zero, size: size).fill()
    image.unlockFocus()
    return image
    #endif
}

func typesetter(_ style: TextStyle = TextStyle(), theme: ReaderTheme = .paper, images: ImageProvider? = nil) -> Typesetter {
    Typesetter(style: style, theme: theme, fonts: FontRegistry(document: nil), images: images)
}

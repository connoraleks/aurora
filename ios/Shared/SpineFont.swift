import SwiftUI
import UIKit

/// The lettering of each spine style: a bundled face (the app and the widget extension each carry
/// it and list it under UIAppFonts), or the system serif.
extension Spines {
    static func font(_ style: Style, size: CGFloat) -> Font {
        if let name = types[style]?.font { return .custom(name, fixedSize: size) }
        return .system(size: size, weight: .semibold, design: .serif)
    }

    /// The same face for measuring.
    static func uiFont(_ style: Style, size: CGFloat) -> UIFont {
        if let name = types[style]?.font, let font = UIFont(name: name, size: size) { return font }
        let system = UIFont.systemFont(ofSize: size, weight: .semibold)
        return system.fontDescriptor.withDesign(.serif).map { UIFont(descriptor: $0, size: size) } ?? system
    }

    /// The space added between letters: a little for the styles set in capitals.
    static func tracking(_ style: Style, size: CGFloat) -> CGFloat {
        types[style]?.upper == true ? size * capsTracking : 0
    }

    /// How long a line of lettering runs, in points.
    static func length(_ text: String, style: Style, size: CGFloat) -> CGFloat {
        let shown = types[style]?.upper == true ? text.uppercased() : text
        let line = NSAttributedString(string: shown, attributes: [.font: uiFont(style, size: size), .kern: tracking(style, size: size)])
        return line.size().width.rounded(.up)
    }
}

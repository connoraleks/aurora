import SwiftUI
import UIKit

/// Aurora's design tokens, mirrored from the web app's `src/app/globals.css`
/// ("Paper" light and "Night" dark). Views use these names, never raw colours.
enum Theme {
    static let bg = dynamic(light: 0xF7F3EC, dark: 0x14121A)
    static let surface = dynamic(light: 0xFFFDF9, dark: 0x1C1924)
    static let surfaceSunken = dynamic(light: 0xF0EADF, dark: 0x110F16)
    static let line = dynamic(light: 0xE4DACB, dark: 0x2F2A3A)
    static let ink = dynamic(light: 0x211D18, dark: 0xF1ECE4)
    static let inkMuted = dynamic(light: 0x6B6156, dark: 0xB3AA9E)
    static let inkFaint = dynamic(light: 0x9A8F82, dark: 0x7D7469)
    static let accent = dynamic(light: 0xB4532A, dark: 0xE8A44A)
    static let accentInk = dynamic(light: 0xFFFAF5, dark: 0x1C1408)
    static let accentSoft = dynamic(light: 0xF6E4D9, dark: 0x3A2A17)
    static let danger = dynamic(light: 0xB42318, dark: 0xF28B7D)

    /// The brand gradient, used for the wordmark and progress.
    static let aurora = LinearGradient(
        colors: [Color(hex: 0xE8A44A), Color(hex: 0xD9645A), Color(hex: 0x7B5EA7)],
        startPoint: .leading,
        endPoint: .trailing
    )

    /// Display type: the system serif (New York) stands in for the web's Fraunces.
    static func display(_ size: CGFloat, weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(UIColor(hex: hex))
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

/// A thin progress bar in the aurora gradient.
struct AuroraProgressBar: View {
    var fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.surfaceSunken)
                Capsule()
                    .fill(Theme.aurora)
                    .frame(width: max(0, min(1, fraction)) * geo.size.width)
            }
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int((fraction * 100).rounded())) percent")
    }
}

/// The primary filled button style.
struct AuroraButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .foregroundStyle(Theme.accentInk)
            .background(Theme.accent.opacity(configuration.isPressed ? 0.85 : 1))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .opacity(isEnabled ? 1 : 0.5)
    }
}

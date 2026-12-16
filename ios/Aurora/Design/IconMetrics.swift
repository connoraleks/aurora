import SwiftUI

/// Standard or large icons across the app's own chrome (Settings > Appearance > Icon size,
/// saved on the account as `user_settings.icon_size`, so the website matches). The device
/// keeps a copy under `IconSize.storageKey` (`AppearancePrefs.store`), read through the
/// environment, so a change applies live without a relaunch. Launching with
/// `-iconSize large|standard` overrides that copy, for screenshots.
enum IconSize: String, CaseIterable, Identifiable {
    case standard, large

    static let storageKey = "iconSize"
    var id: Self { self }

    /// The same words as the website (src/domain/settings.ts LABELS.icon_size).
    var label: String {
        switch self {
        case .standard: "Standard"
        case .large: "Large"
        }
    }
}

/// Every icon size in the app's own chrome, in one place: the tab rail on the iPhone Duo,
/// its sheets' close button, the bell and gear drawn in a page (Home's brand row), and the
/// glyphs of our toolbar buttons. Read it with `@Environment(\.iconMetrics)`.
///
/// The buttons iOS draws in a navigation bar, or in the Duo's side column, keep the system's
/// capsule and spacing whatever the size: only the glyph inside follows `toolbarGlyph`.
/// The ordinary iPhone tab bar is the system's and doesn't change.
struct IconMetrics: Equatable {
    let size: IconSize

    static let standard = IconMetrics(.standard)
    static let large = IconMetrics(.large)

    init(_ size: IconSize) { self.size = size }

    private var isLarge: Bool { size == .large }

    // MARK: Bell and gear drawn in a page

    /// The glyph of an icon button that sits in the page (Home's bell and gear).
    var inPageGlyph: CGFloat { isLarge ? 22 : 18 }
    /// Its square tap target (44pt at least; standard was 42 before the icon size setting).
    var inPageTarget: CGFloat { isLarge ? 46 : 44 }

    // MARK: Toolbar buttons (navigation bar, the Duo's side column)

    /// The glyph inside a system toolbar button; nil leaves the system's own size.
    var toolbarGlyph: CGFloat? { isLarge ? 21 : nil }

    // MARK: The Duo's tab rail (and the close button that matches it)

    /// One tab of the slim rail, icon and label.
    var railTab: CGFloat { isLarge ? 58 : 50 }
    /// The shortest a tab may get when the rail makes room for the column's toolbar:
    /// still a full touch target.
    var railTabMinimum: CGFloat { 44 }
    /// Between the rail's capsule and its tabs.
    var railPadding: CGFloat { 4 }
    /// The slim rail's capsule (the folded Duo's column gives it 72pt).
    var railWidth: CGFloat { isLarge ? 66 : 60 }
    var railIcon: CGFloat { isLarge ? 23 : 19 }
    var railIconFrame: CGFloat { isLarge ? 26 : 22 }
    var railLabel: CGFloat { isLarge ? 11.5 : 10 }
    var railIconLabelSpacing: CGFloat { 2 }

    /// The sheets' close capsule in the Duo's column: as tall as a rail tab, its word sized to match.
    var closeHeight: CGFloat { isLarge ? 56 : 48 }
    /// Large only; standard keeps `.body`, as the top bar's Done does.
    var closeFont: CGFloat { isLarge ? 20 : 17 }

    /// Every tap target these metrics set, for checking none drops under 44pt.
    var targets: [CGFloat] { [inPageTarget, railTabMinimum, railTab, closeHeight] }
}

extension EnvironmentValues {
    @Entry var iconMetrics = IconMetrics.standard
}

extension View {
    /// Toolbar glyph at the chosen icon size; untouched at standard.
    func toolbarGlyph() -> some View { modifier(ToolbarGlyph()) }

    /// Reads the stored icon size and hands it down. Once, at the root of the window.
    func iconSizeFromSettings() -> some View { modifier(IconSizeSource()) }
}

private struct ToolbarGlyph: ViewModifier {
    @Environment(\.iconMetrics) private var metrics

    func body(content: Content) -> some View {
        if let size = metrics.toolbarGlyph {
            content.font(.system(size: size, weight: .regular))
        } else {
            content
        }
    }
}

private struct IconSizeSource: ViewModifier {
    @AppStorage(IconSize.storageKey) private var size: IconSize = .standard

    func body(content: Content) -> some View {
        content.environment(\.iconMetrics, IconMetrics(size))
    }
}

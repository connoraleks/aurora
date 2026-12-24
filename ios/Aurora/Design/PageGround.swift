import SwiftUI
import UIKit

// What a view sits on, when the page is a color you picked yourself (Customize your page > Theme >
// Backdrop). That page shows the color exactly, so the color decides whether its text is light or
// dark, while cards and what sits like a card (menus, bars, the Duo's side column) stay Night or
// Paper (AppTheme.textMode, AppTheme.Place; `.true-color` in globals.css).
//
// Backgrounds call `onPage`, and everything filled like a card calls `onCard`. Shared pieces do
// it for you: ambientBackground, themedForm, pageThemed; glassPanel, Section, Chip, the pill
// buttons, floatingBar, readerGlass. Something new filled with Theme.surface, .surfaceRaised or
// .frost needs `onCard()` after its background. Over every other backdrop both do nothing.
//
// The trait below doesn't pass into a sheet, a toolbar, or a page pushed from this one, so each
// screen and sheet calls `onPage` for itself (the shared pieces above do), and the windows carry
// it for toolbars (AppearancePrefs.applyToWindows).

/// Straight on the page, or on a card. A trait, so Theme's colors can tell the two apart where
/// both have light text.
struct OnPageTrait: UITraitDefinition {
    static let defaultValue = false
    static let affectsColorAppearance = true
}

private struct OnPageKey: UITraitBridgedEnvironmentKey {
    static let defaultValue = false
    static func read(from traits: UITraitCollection) -> Bool { traits[OnPageTrait.self] }
    static func write(to traits: inout UIMutableTraits, value: Bool) { traits[OnPageTrait.self] = value }
}

private struct PageSideKey: EnvironmentKey {
    static let defaultValue: ColorScheme? = nil
}

private struct CardSchemeKey: EnvironmentKey {
    static let defaultValue: ColorScheme? = nil
}

extension EnvironmentValues {
    /// Straight on a page of a color you picked.
    var isOnPage: Bool {
        get { self[OnPageKey.self] }
        set { self[OnPageKey.self] = newValue }
    }

    /// Whether text on that page is light (dark) or dark (light); nil on every other page.
    var pageSide: ColorScheme? {
        get { self[PageSideKey.self] }
        set { self[PageSideKey.self] = newValue }
    }

    /// Night or Paper as you picked it, or the reader's own inside a reader: what cards follow.
    var cardScheme: ColorScheme? {
        get { self[CardSchemeKey.self] }
        set { self[CardSchemeKey.self] = newValue }
    }
}

/// The scheme of a card here, for views that set it themselves.
struct SchemeOnCard: DynamicProperty {
    @Environment(\.pageSide) private var pageSide
    @Environment(\.cardScheme) private var cardScheme
    @Environment(\.colorScheme) private var colorScheme

    var value: ColorScheme { (pageSide == nil ? nil : cardScheme) ?? colorScheme }
}

private struct OnPage: ViewModifier {
    let side: ColorScheme?
    private let card = SchemeOnCard()

    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, side ?? card.value)
            .environment(\.pageSide, side)
            .environment(\.isOnPage, side != nil)
    }
}

private struct OnCard: ViewModifier {
    private let card = SchemeOnCard()

    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, card.value)
            .environment(\.isOnPage, false)
    }
}

/// The system's tab bar over a page of a color you picked: Night or Paper, like a card.
private struct TabBarOnCard: ViewModifier {
    @Environment(\.pageSide) private var pageSide
    @Environment(\.cardScheme) private var cardScheme

    func body(content: Content) -> some View {
        content.toolbarColorScheme(pageSide == nil ? nil : cardScheme, for: .tabBar)
    }
}

/// A chip or button that is a card only while it isn't picked: picked, it is filled with the
/// accent of what it sits on.
struct OnCardWhen: ViewModifier {
    let filled: Bool
    private let card = SchemeOnCard()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isOnPage) private var isOnPage

    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, filled ? card.value : scheme)
            .environment(\.isOnPage, filled ? false : isOnPage)
    }
}

extension View {
    /// Text here is straight on your app's page.
    func onPage() -> some View { modifier(OnPage(side: AppThemeStore.shared.side)) }

    /// Text here is straight on a page with this side (a profile's; nil when it isn't a color
    /// somebody picked).
    func onPage(side: ColorScheme?) -> some View { modifier(OnPage(side: side)) }

    /// Text here is on a card: Night or Paper, whatever the page's color.
    func onCard() -> some View { modifier(OnCard()) }

    /// On each tab's page, for the system's tab bar under it.
    func tabBarOnCard() -> some View { modifier(TabBarOnCard()) }

    /// For a reader: what floats over its page is Night when that page is dark, else Paper.
    func onReaderPage(isDark: Bool) -> some View {
        let scheme: ColorScheme = isDark ? .dark : .light
        return onCard().environment(\.cardScheme, scheme).environment(\.colorScheme, scheme).environment(\.insideReader, true)
    }
}

private struct InsideReaderKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// In a reader or a sheet over one, whose window is light or dark like the book's page.
    var insideReader: Bool {
        get { self[InsideReaderKey.self] }
        set { self[InsideReaderKey.self] = newValue }
    }
}

extension AppTheme.Mode {
    var scheme: ColorScheme { self == .night ? .dark : .light }
}

/// Text, fields and status colors on a page of a color you picked and on its cards. Each is one
/// color that knows where it is drawn.
struct PageText {
    let ink: Color
    let inkMuted: Color
    let inkFaint: Color
    let fieldEdge: Color
    let surfaceSunken: Color
    let success: Color
    let successSoft: Color
    let danger: Color
    /// `inkFaint` for UIKit's search box, which is always straight on the page.
    let searchHint: UIColor

    init?(_ theme: PageTheme) {
        guard let page = AppTheme.textTones(theme, .page), let night = AppTheme.textTones(theme, .night),
              let paper = AppTheme.textTones(theme, .paper), let side = AppTheme.ground(theme, .page)?.mode else { return nil }
        func placed(_ pick: (AppTheme.TextTones, AppTheme.Mode) -> UIColor) -> Color {
            Color(Theme.placed(page: pick(page, side), night: pick(night, .night), paper: pick(paper, .paper)))
        }
        ink = placed { t, _ in UIColor(hex: t.ink) }
        inkMuted = placed { t, _ in UIColor(hex: t.ink, alpha: t.muted) }
        inkFaint = placed { t, _ in UIColor(hex: t.ink, alpha: t.faint) }
        fieldEdge = placed { t, _ in UIColor(hex: t.ink, alpha: t.edge) }
        surfaceSunken = placed { t, mode in UIColor(hex: AppTheme.sunken(mode).color, alpha: t.sunken) }
        success = placed { t, _ in UIColor(hex: t.success) }
        successSoft = placed { t, mode in UIColor(hex: AppTheme.softColor(t.success, mode), alpha: t.soft) }
        danger = placed { t, _ in UIColor(hex: t.danger) }
        searchHint = UIColor(hex: page.ink, alpha: page.faint)
    }
}

extension Theme {
    /// `page` straight on the page, and `night` or `paper` on a card.
    static func placed(page: UIColor, night: UIColor, paper: UIColor) -> UIColor {
        UIColor { traits in
            if traits[OnPageTrait.self] { return page }
            return traits.userInterfaceStyle == .dark ? night : paper
        }
    }
}

/// The device's own Light or Dark, for "Match device": the app's windows wear the page's side,
/// so a view's own color scheme can't tell.
@MainActor @Observable
final class DeviceScheme {
    static let shared = DeviceScheme()

    private(set) var current = FollowsAppTheme.deviceScheme
    @ObservationIgnored private var watched: Set<ObjectIdentifier> = []

    /// Keeps `current` right while the app is open (Dark Mode turning on at sunset).
    func watch() {
        refresh()
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes where watched.insert(ObjectIdentifier(scene)).inserted {
            scene.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (scene: UIWindowScene, _: UITraitCollection) in
                let scheme: ColorScheme = scene.traitCollection.userInterfaceStyle == .dark ? .dark : .light
                if DeviceScheme.shared.current != scheme { DeviceScheme.shared.current = scheme }
            }
        }
    }

    func refresh() {
        let scheme = FollowsAppTheme.deviceScheme
        if current != scheme { current = scheme }
    }
}

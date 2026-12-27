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

/// Set by `onCard`. A form's rows need it: once the form itself says it is on the page, a row that
/// takes that back is ignored when its colors are drawn (iOS 17 to 27, though the environment
/// reads right), while a value nothing above the form has set gets through. So `onPage` clears
/// this only where it is set, never above a form.
struct OnCardTrait: UITraitDefinition {
    static let defaultValue = false
    static let affectsColorAppearance = true
}

private struct OnCardKey: UITraitBridgedEnvironmentKey {
    static let defaultValue = false
    static func read(from traits: UITraitCollection) -> Bool { traits[OnCardTrait.self] }
    static func write(to traits: inout UIMutableTraits, value: Bool) { traits[OnCardTrait.self] = value }
}

/// Over a book's page, or in a sheet over one. A trait, so your theme's Paper colors can show its
/// own hue beside a light page, where the app's warm cream leaves only beige (AppTheme.readerPaper).
/// Set by `onReaderPage` and, because a trait doesn't pass into a sheet, by `sheetClose`: how deep
/// it is there (the page 1, a sheet over it 2, a sheet over that 3), 0 outside a reader. A number,
/// because SwiftUI skips setting what the environment above already says, though the sheet's
/// colors never got it: `true` again left the club's comment sheets cream.
struct ReaderPageTrait: UITraitDefinition {
    static let defaultValue = 0
    static let affectsColorAppearance = true
}

private struct ReaderPageKey: UITraitBridgedEnvironmentKey {
    static let defaultValue = 0
    static func read(from traits: UITraitCollection) -> Int { traits[ReaderPageTrait.self] }
    static func write(to traits: inout UIMutableTraits, value: Int) { traits[ReaderPageTrait.self] = value }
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

    /// `ReaderPageTrait`: which colors to draw with. `insideReader` is the one to ask in a view.
    var readerTone: Int {
        get { self[ReaderPageKey.self] }
        set { self[ReaderPageKey.self] = newValue }
    }

    fileprivate var isOnCard: Bool {
        get { self[OnCardKey.self] }
        set { self[OnCardKey.self] = newValue }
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
    @Environment(\.insideReader) private var insideReader

    var value: ColorScheme { (pageSide == nil ? nil : cardScheme) ?? colorScheme }

    /// `color` as it is on a card here, for what the system draws itself with the page's traits.
    /// Says it is on a card outright: what an environment leaves out comes from the traits in use.
    func fixed(_ color: Color) -> Color {
        var here = EnvironmentValues()
        here.colorScheme = value
        here.isOnPage = false
        here.isOnCard = true
        here.readerTone = insideReader ? 1 : 0
        return Color(color.resolve(in: here))
    }
}

private struct OnPage: ViewModifier {
    let side: ColorScheme?
    private let card = SchemeOnCard()

    func body(content: Content) -> some View {
        content
            .modifier(OffCard())
            .environment(\.colorScheme, side ?? card.value)
            .environment(\.pageSide, side)
            .environment(\.isOnPage, side != nil)
    }
}

/// A page drawn on a card (the preview in Customize your page).
private struct OffCard: ViewModifier {
    @Environment(\.isOnCard) private var isOnCard

    func body(content: Content) -> some View {
        if isOnCard { content.environment(\.isOnCard, false) } else { content }
    }
}

private struct OnCard: ViewModifier {
    private let card = SchemeOnCard()

    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, card.value)
            .environment(\.isOnPage, false)
            .environment(\.isOnCard, true)
    }
}

/// The system's tab bar over a page of a color you picked: Night or Paper, like a card. Before
/// iOS 26 its frosting keeps the page's side whatever it is told, so its icons do too.
private struct TabBarOnCard: ViewModifier {
    @Environment(\.pageSide) private var pageSide
    @Environment(\.cardScheme) private var cardScheme

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.toolbarColorScheme(pageSide == nil ? nil : cardScheme, for: .tabBar)
        } else {
            content
        }
    }
}

/// A chip or button that is a card only while it isn't picked: picked, it is filled with the
/// accent of what it sits on.
struct OnCardWhen: ViewModifier {
    let filled: Bool
    private let card = SchemeOnCard()
    @Environment(\.colorScheme) private var scheme
    @Environment(\.isOnPage) private var isOnPage
    @Environment(\.isOnCard) private var isOnCard

    func body(content: Content) -> some View {
        content
            .environment(\.colorScheme, filled ? card.value : scheme)
            .environment(\.isOnPage, filled ? false : isOnPage)
            .environment(\.isOnCard, filled || isOnCard)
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
        return onCard().environment(\.cardScheme, scheme).environment(\.colorScheme, scheme)
            .environment(\.readerDepth, 1).environment(\.readerTone, 1)
    }
}

private struct ReaderDepthKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    /// In a reader or a sheet over one, whose window is light or dark like the book's page.
    var insideReader: Bool { readerDepth > 0 }

    /// 1 on a reader's page, one more in each sheet over it, 0 elsewhere. It passes into sheets,
    /// which `readerTone` doesn't.
    var readerDepth: Int {
        get { self[ReaderDepthKey.self] }
        set { self[ReaderDepthKey.self] = newValue }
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
            if traits[OnPageTrait.self], !traits[OnCardTrait.self] { return page }
            return traits.userInterfaceStyle == .dark ? night : paper
        }
    }

    /// `color`, but `reader` over a book's light page and in the sheets over it (ReaderPageTrait).
    static func inReader(_ color: UIColor, reader: UIColor?) -> Color {
        guard let reader else { return Color(color) }
        return Color(UIColor { traits in
            traits[ReaderPageTrait.self] > 0 && traits.userInterfaceStyle != .dark ? reader : color.resolvedColor(with: traits)
        })
    }
}

extension View {
    /// The icons of a form's rows in the cards' accent: the list draws them itself, in the page's.
    func rowIconsOnCard() -> some View { modifier(RowIconsOnCard()) }
}

private struct RowIconsOnCard: ViewModifier {
    @Environment(\.pageSide) private var pageSide
    private let card = SchemeOnCard()

    func body(content: Content) -> some View {
        content.listItemTint(pageSide == nil ? nil : .fixed(card.fixed(Theme.accent)))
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

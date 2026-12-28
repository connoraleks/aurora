import os
import SwiftUI

/// The buttons at the top right of each tab's first screen: the bell, the gear, and the
/// tab's own buttons, from one place so every tab orders and styles them alike.
///
/// - In a top bar (ordinary iPhones, the Duo unfolded upright, iPad) they read left to
///   right: the tab's own buttons, then the bell, then the gear at the far right.
/// - In the iPhone Duo's side column (folded, unfolded sideways, half open), where iOS
///   stacks them top to bottom, the bell and the gear come first on every tab, then the
///   tab's own buttons, so the two that every tab shares sit in the same place.
///
/// The rule: in the Duo's side column a tab root puts at most one button of its own under
/// the bell and gear. Search's round button under the rail took the room a fourth used to
/// have, and with a Live Activity in the column (which pushes every button about 60pt down)
/// four buttons ran into the rail. Library's (+, Filter and View) sit on the page
/// on every size, and Friends has none (Search finds people), so today every tab root reads
/// bell, gear; the one place under them is for the arrow back to the tab whose link led here
/// (TabReturn). Elsewhere (a top bar) a tab root could keep up to two of its own.
///
/// Each button also reports where it ends in the column (`columnToolbarMeasured`), so the
/// tab rail below can make room when a Live Activity pushes the column's buttons down.
struct TabRootToolbar<TabButtons: ToolbarContent, Gear: View>: ToolbarContent {
    let column: Bool
    let bell: () -> Void
    @ViewBuilder let gear: () -> Gear
    @ToolbarContentBuilder let tabButtons: () -> TabButtons
    @Environment(\.tabBack) private var back

    var body: some ToolbarContent {
        // A link on another tab led here: the arrow back to it, where a page has its Back.
        if let back {
            ToolbarItem(placement: .topBarLeading) {
                TabBackButton(back: back).columnToolbarMeasured("back")
            }
        }
        if column {
            shared
            tabButtons()
        } else {
            tabButtons()
            shared
        }
    }

    @ToolbarContentBuilder private var shared: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            NotificationBell(inToolbar: true, action: bell)
                .columnToolbarMeasured("bell")
        }
        ToolbarItem(placement: .topBarTrailing) {
            gear().columnToolbarMeasured("gear")
        }
    }
}

extension TabRootToolbar where Gear == SettingsToolbarGear {
    /// With the usual gear: Settings.
    init(column: Bool, bell: @escaping () -> Void, settings: @escaping () -> Void,
         @ToolbarContentBuilder tabButtons: @escaping () -> TabButtons) {
        self.init(column: column, bell: bell, gear: { SettingsToolbarGear(action: settings) }, tabButtons: tabButtons)
    }
}

extension TabRootToolbar where TabButtons == EmptyToolbarContent, Gear == SettingsToolbarGear {
    /// Just the bell and the gear (Home, Social).
    init(column: Bool, bell: @escaping () -> Void, settings: @escaping () -> Void) {
        let none: () -> EmptyToolbarContent = { EmptyToolbarContent() }
        self.init(column: column, bell: bell, gear: { SettingsToolbarGear(action: settings) }, tabButtons: none)
    }
}

/// No buttons of the tab's own.
struct EmptyToolbarContent: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarTrailing) {}
    }
}

/// The gear in a toolbar: Settings.
struct SettingsToolbarGear: View {
    let action: () -> Void

    var body: some View {
        // The image carries the color: on a toolbar button's own label the tint wins and
        // the gear came out gold beside the ink buttons.
        Button(action: action) {
            Image(systemName: "gearshape").foregroundStyle(Theme.ink).toolbarGlyph()
        }
        .accessibilityLabel("Settings")
    }
}

// MARK: Where the column's buttons end

extension EnvironmentValues {
    /// The window's status bar is a column down the right edge (the iPhone Duo folded,
    /// unfolded sideways or half open), so toolbar buttons stack in it and our rail draws
    /// the tabs. Set by MainTabView.
    @Entry var usesSideColumn = false
    /// Which tab this screen belongs to, for `columnToolbarMeasured`.
    @Entry var columnToolbarTab: MainTabView.Tab?
}

/// Where each tab's toolbar buttons end in the Duo's side column, in window coordinates.
///
/// One way only: buttons report here and the tab rail reads it; nothing in a toolbar reads
/// the rail, so the rail changing size can't move the buttons and start a loop. Values are
/// whole points, and an unchanged value isn't written again.
@Observable final class ColumnToolbarMetrics {
    private var bottoms: [MainTabView.Tab: [String: CGFloat]] = [:]

    /// The lowest button's bottom edge on this tab, or nil when it has none in the column.
    func bottom(for tab: MainTabView.Tab) -> CGFloat? {
        bottoms[tab]?.values.max()
    }

    func report(_ id: String, tab: MainTabView.Tab, bottom: CGFloat) {
        let value = bottom.rounded()
        guard bottoms[tab]?[id] != value else { return }
        bottoms[tab, default: [:]][id] = value
        #if DEBUG
        Self.log.debug("column toolbar \(String(describing: tab), privacy: .public) \(id, privacy: .public) ends at \(value)")
        #endif
    }

    func remove(_ id: String, tab: MainTabView.Tab) {
        guard bottoms[tab]?[id] != nil else { return }
        bottoms[tab]?[id] = nil
    }

    #if DEBUG
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "aurora", category: "fold")
    #endif
}

extension View {
    /// For every toolbar button that can sit in the Duo's side column: gives it your theme's
    /// color, like the tab rail under it, and reports where it ends, so the rail can keep clear
    /// of it. Does nothing where there's no column.
    func columnToolbarMeasured(_ id: String) -> some View {
        // The color goes outside: inside, iOS sometimes joined the bell and gear into one pill.
        modifier(ColumnToolbarMeasured(id: id)).modifier(ColumnButtonTint())
    }
}

private struct ColumnToolbarMeasured: ViewModifier {
    let id: String
    @Environment(\.usesSideColumn) private var column
    @Environment(\.columnToolbarTab) private var tab
    @Environment(ColumnToolbarMetrics.self) private var metrics: ColumnToolbarMetrics?

    func body(content: Content) -> some View {
        if column, let tab, let metrics {
            content
                .onGeometryChange(for: CGFloat.self) { proxy in
                    // The button's glass reaches past its label; see `glassBelowLabel`.
                    (proxy.frame(in: .global).maxY + ColumnToolbarLayout.glassBelowLabel).rounded()
                } action: { bottom in
                    metrics.report(id, tab: tab, bottom: bottom)
                }
                .onDisappear { metrics.remove(id, tab: tab) }
        } else {
            content
        }
    }
}

// MARK: The column's buttons in your theme's color

/// The color of the Duo's side column buttons: the tab rail's (`RailGlass`). Nil leaves them
/// iOS's own glass: without a theme, where there's no column, and in a sheet, whose bar
/// buttons stay in its top bar.
private struct ColumnButtonColor: DynamicProperty {
    @Environment(\.usesSideColumn) private var column
    @Environment(\.sheetClose) private var sheet

    private let card = SchemeOnCard()

    var color: Color? { column && sheet == nil ? AppThemeStore.shared.barTint : nil }

    /// The same for the buttons UIKit fills, in the window's light or dark: on a color you picked
    /// that is the page's, so this is the cards' own.
    var fill: Color? {
        AppThemeStore.shared.shownSide == nil ? color : color.map(card.fixed)
    }
}

/// iOS draws a toolbar button's glass itself, so the color goes in through the button's style.
/// `.borderedProminent` there is still that glass, tinted; `.glassProminent` skips menus.
private struct ColumnButtonTint: ViewModifier {
    private let themed = ColumnButtonColor()

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *), let color = themed.fill {
            content.buttonStyle(.borderedProminent).tint(color).onCard()
        } else {
            content
        }
    }
}

/// For a column button's symbol that is otherwise the accent color: ink on the theme's color,
/// like the symbols of the buttons around it.
private struct ColumnGlyphInk: ViewModifier {
    private let themed = ColumnButtonColor()

    func body(content: Content) -> some View {
        if themed.color != nil { content.foregroundStyle(Theme.ink) } else { content }
    }
}

/// For what's in a column button's menu: the button's color reaches its symbols too, where it's
/// too dark to read, so they take the accent color back.
private struct ColumnMenuItems: ViewModifier {
    private let themed = ColumnButtonColor()
    @Environment(\.pageTheme) private var pageTheme

    func body(content: Content) -> some View {
        if themed.color != nil { content.tint(pageTheme?.tint ?? Theme.accent) } else { content }
    }
}

extension View {
    func columnMenuItems() -> some View { modifier(ColumnMenuItems()) }

    func columnGlyph() -> some View { modifier(ColumnGlyphInk()) }

    /// The Back button of this page, in the same color as the column's other buttons.
    /// `ambientBackground` and `pageThemed` add it, so pages don't have to.
    func columnBackButton() -> some View { modifier(ColumnBackButton()) }
}

private struct ColumnBackButton: ViewModifier {
    private let themed = ColumnButtonColor()

    func body(content: Content) -> some View {
        content.background {
            if #available(iOS 26.0, *) {
                BackButtonTint(color: themed.fill.map { UIColor($0) })
                    .frame(width: 0, height: 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// iOS makes the Back button itself, from the page underneath: this finds that page and gives
/// it a tinted one. It's still iOS's own button, so the swipe back and the long press stay.
@available(iOS 26.0, *)
private struct BackButtonTint: UIViewControllerRepresentable {
    let color: UIColor?

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.color = color
        controller.apply()
    }

    /// Ours, so it can be told from one the page underneath set itself.
    final class TintedBack: UIBarButtonItem {}

    final class Controller: UIViewController {
        var color: UIColor?
        private var watch: (item: UINavigationItem, token: NSKeyValueObservation)?

        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            apply()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            watch = nil
        }

        /// The page this one was pushed from, or nil on a tab's first screen.
        private var pageUnder: UINavigationItem? {
            guard let pages = navigationController?.viewControllers else { return nil }
            var page: UIViewController = self
            while let parent = page.parent, parent !== navigationController { page = parent }
            guard let at = pages.firstIndex(of: page), at > 0 else { return nil }
            return pages[at - 1].navigationItem
        }

        func apply() {
            guard let item = pageUnder else { return }
            guard let color else {
                watch = nil
                if item.backBarButtonItem is TintedBack { item.backBarButtonItem = nil }
                return
            }
            if let ours = item.backBarButtonItem as? TintedBack {
                if ours.tintColor != color { ours.tintColor = color }
            } else {
                let back = TintedBack(title: item.title, style: .prominent, target: nil, action: nil)
                back.tintColor = color
                item.backBarButtonItem = back
            }
            // SwiftUI clears it when the page underneath updates (Social, on its first load).
            if watch?.item !== item {
                watch = (item, item.observe(\.backBarButtonItem) { [weak self] item, _ in
                    MainActor.assumeIsolated {
                        if item.backBarButtonItem == nil { self?.apply() }
                    }
                })
            }
        }
    }
}

enum ColumnToolbarLayout {
    /// How far the column's glass capsule reaches below the last button's label, measured
    /// on the Duo (iOS 27): the + label ends at 372pt and the capsule at 378pt.
    static let glassBelowLabel: CGFloat = 6

    #if DEBUG
    /// DEBUG `-columnToolbarOffset 60`: treats the column's buttons as ending that much lower,
    /// standing in for a Live Activity, which pushes the status items about 60pt down and
    /// the buttons with them (the simulator can't show one).
    static let debugOffset: CGFloat = CGFloat(UserDefaults.standard.double(forKey: "columnToolbarOffset"))
    #else
    static let debugOffset: CGFloat = 0
    #endif
}

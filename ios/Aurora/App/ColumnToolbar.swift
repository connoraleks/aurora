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
/// four buttons ran into the rail. Library's two (options and +) sit on the page there, in
/// its count row, and Friends has none (Search finds people), so today every tab root's
/// column reads bell, gear. Elsewhere (a top bar) a tab root keeps up to two of its own.
///
/// Each button also reports where it ends in the column (`columnToolbarMeasured`), so the
/// tab rail below can make room when a Live Activity pushes the column's buttons down.
struct TabRootToolbar<TabButtons: ToolbarContent, Gear: View>: ToolbarContent {
    let column: Bool
    let bell: () -> Void
    @ViewBuilder let gear: () -> Gear
    @ToolbarContentBuilder let tabButtons: () -> TabButtons

    var body: some ToolbarContent {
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
    /// Reports where this toolbar button ends in the Duo's side column, so the tab rail can
    /// keep clear of it. Does nothing where there's no column.
    func columnToolbarMeasured(_ id: String) -> some View {
        modifier(ColumnToolbarMeasured(id: id))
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

// MARK: Library's buttons

/// Library's own buttons, beside the bell and gear.
enum LibraryToolbarItem: Equatable {
    /// Sort, filter and covers or list, plus the Shelves section.
    case options
    /// Find, import, select, new shelf.
    case add
}

/// What the options menu's Shelves section offers.
enum ShelfMenuAction: Equatable {
    case edit, arrange, delete
}

enum LibraryToolbarPlan {
    /// Library's own buttons: options (books only) and +. The shelf's actions live in the
    /// options menu's Shelves section, so there's no separate shelf menu.
    static func items(booksMode: Bool) -> [LibraryToolbarItem] {
        booksMode ? [.options, .add] : [.add]
    }

    /// The ones in the toolbar: all of them in a top bar, none in the Duo's side column,
    /// where only the bell and the gear sit above the rail and Search's button.
    static func toolbarItems(booksMode: Bool, column: Bool) -> [LibraryToolbarItem] {
        column ? [] : items(booksMode: booksMode)
    }

    /// The ones on the page instead, beside Share in the count row (the Duo's side column).
    static func pageItems(booksMode: Bool, column: Bool) -> [LibraryToolbarItem] {
        column && booksMode ? items(booksMode: true) : []
    }

    /// The Shelves section: Arrange with more than one shelf, Edit and Delete for the
    /// selected one. Empty means no section.
    static func shelfActions(shelfSelected: Bool, shelfCount: Int) -> [ShelfMenuAction] {
        var actions: [ShelfMenuAction] = []
        if shelfSelected { actions.append(.edit) }
        if shelfCount > 1 { actions.append(.arrange) }
        if shelfSelected { actions.append(.delete) }
        return actions
    }
}

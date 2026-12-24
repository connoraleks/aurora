import SwiftUI

/// The tab bar for an iPhone whose status bar sits in a column down the right edge (the
/// iPhone Duo folded, or unfolded sideways). There iOS draws its tab bar as a small
/// icon-only pill at the foot of that column; this rail uses the column's height instead:
/// Home, Library, Social and You top to bottom, each with its label, anchored toward
/// the bottom where the thumb is.
enum DuoTabRailLayout {
    /// The trailing inset from which the status bar is a side column (it's 84pt on the
    /// Duo; ordinary iPhones in landscape have about 59 on the notch side, but they also
    /// have a leading inset, so `applies` checks that too).
    static let minimumColumn: CGFloat = 70

    static func applies(insets: EdgeInsets) -> Bool {
        UIDevice.current.userInterfaceIdiom == .phone
            && insets.trailing >= minimumColumn
            && insets.leading < 20
    }

    /// Where the status items (camera, clock, signal) end, measured on the Duo: about
    /// 160pt down when folded (upright window), about 110pt unfolded sideways.
    static func statusBottom(size: CGSize) -> CGFloat {
        size.height > size.width ? 160 : 110
    }

    /// The most of the free height the rail may take (the `tall` style fills it).
    static let fraction: CGFloat = 0.66

    /// How the rail is drawn.
    /// - `slim` (default): sized to its tabs, 50pt each, in a 60pt-wide capsule centred in
    ///   the column; about 208pt tall for four tabs.
    /// - `compact`: sized to its tabs at the earlier 56pt each, as wide as the column allows
    ///   (72pt); about 236pt.
    /// - `tall`: the first version, stretched to two thirds of the column.
    enum Style: String { case slim, compact, tall }

    /// How the slim rail's tabs are sized right now.
    struct Fit: Equatable {
        /// One tab's height.
        var tabHeight: CGFloat
        /// Between the capsule and the tabs.
        var padding: CGFloat
        /// Icon and label; false is icon only.
        var showsLabels: Bool

        /// The rail at standard icons, untouched.
        static var slim: Fit { natural(.standard) }

        /// The rail untouched at these icon sizes.
        static func natural(_ m: IconMetrics) -> Fit {
            Fit(tabHeight: m.railTab, padding: m.railPadding, showsLabels: true)
        }

        func height(tabs: Int) -> CGFloat { CGFloat(tabs) * tabHeight + 2 * padding }
    }

    /// How far left of the column's middle iOS centers the clock and the column's toolbar
    /// capsule (measured: 6pt on the Duo, folded and unfolded sideways). The rail and the
    /// sheets' close button sit on that line too, so the column reads as one stack.
    static let systemCenterShift: CGFloat = 6

    /// The clear space kept between the column's toolbar buttons and the rail.
    static let toolbarGap: CGFloat = 8

    /// The slim rail, or as little less of it as keeps it `toolbarGap` below the column's
    /// toolbar buttons (they end at `toolbarBottom`, from the top of the window; nil when
    /// the screen has none): first shorter tabs, down to `railTabMinimum` with their labels,
    /// then icons only with no padding. The rail's foot stays at `railBottom`.
    static func fit(toolbarBottom: CGFloat?, railBottom: CGFloat, tabs: Int, metrics m: IconMetrics = .standard) -> Fit {
        let slim = Fit.natural(m)
        guard let toolbarBottom, tabs > 0 else { return slim }
        let room = railBottom - toolbarBottom - toolbarGap
        if room >= slim.height(tabs: tabs) { return slim }
        let labelled = ((room - 2 * m.railPadding) / CGFloat(tabs)).rounded(.down)
        if labelled >= m.railTabMinimum {
            return Fit(tabHeight: labelled, padding: m.railPadding, showsLabels: true)
        }
        // Icons only and no padding, still full touch targets: the least the rail can be.
        return Fit(tabHeight: m.railTabMinimum, padding: 0, showsLabels: false)
    }

    /// Search's own round button under the rail (iOS draws Search apart at the end of its
    /// tab bar): as wide as the slim rail, so the two line up.
    static func searchButtonSide(metrics m: IconMetrics) -> CGFloat { m.railWidth }
    static let searchButtonGap: CGFloat = 8

    /// DEBUG `-tabRailStyle slim|compact|tall`, for comparing them in screenshots.
    static var style: Style {
        #if DEBUG
        if let raw = UserDefaults.standard.string(forKey: "tabRailStyle"), let style = Style(rawValue: raw) {
            return style
        }
        #endif
        return .slim
    }
}

struct DuoTabRail: View {
    struct Item: Identifiable {
        let tab: MainTabView.Tab
        let title: String
        let systemImage: String
        var badge: Int = 0
        /// Drawn in place of the symbol (your profile photo on You).
        var image: UIImage? = nil
        var id: MainTabView.Tab { tab }
    }

    let items: [Item]
    @Binding var selection: MainTabView.Tab
    /// The column's width and the height the rail may take.
    let width: CGFloat
    let height: CGFloat
    /// A tap on the tab that's already showing (back to its first screen).
    var onReselect: (MainTabView.Tab) -> Void = { _ in }
    /// The slim rail's size, made smaller when the column's toolbar needs the room.
    var fit = DuoTabRailLayout.Fit.slim
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.iconMetrics) private var metrics

    private let style = DuoTabRailLayout.style

    private var slim: Bool { style == .slim }

    var body: some View {
        let count = CGFloat(max(items.count, 1))
        let padding: CGFloat = slim ? fit.padding : 6
        // `height` is only a ceiling, except in the tall style, which fills it.
        let fitted = min(slim ? fit.tabHeight : 56, (height - 2 * padding) / count)
        let itemHeight = style == .tall ? max(56, (height - 2 * padding) / count) : fitted
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                button(item, index: index, height: itemHeight)
            }
        }
        .padding(padding)
        .frame(width: slim ? min(width, metrics.railWidth) : width)
        .modifier(RailGlass())
        // Centred in the space the column gives it.
        .frame(width: width)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tab bar")
        .animation(reduceMotion ? nil : .snappy, value: fit)
    }

    private func button(_ item: Item, index: Int, height: CGFloat) -> some View {
        let selected = selection == item.tab
        return Button {
            if selected { onReselect(item.tab) } else { selection = item.tab }
        } label: {
            let m = metrics
            VStack(spacing: slim ? m.railIconLabelSpacing : 4) {
                icon(item, selected: selected)
                    .frame(height: slim ? m.railIconFrame : 26)
                    .overlay(alignment: .topTrailing) {
                        if item.badge > 0 {
                            Text(item.badge > 99 ? "99+" : "\(item.badge)")
                                .font(.caption2.weight(.bold)).monospacedDigit()
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .frame(minWidth: 18, minHeight: 18)
                                .background(Capsule().fill(Color.red))
                                // On the icon's top-right corner.
                                .offset(x: slim ? 11 : 12, y: slim ? -7 : -6)
                        }
                    }
                if !slim || fit.showsLabels {
                    Text(item.title)
                        .font(slim ? .system(size: m.railLabel, weight: .semibold) : .caption2.weight(.semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(slim ? 0.8 : 0.7)
                }
            }
            .foregroundStyle(selected ? Theme.accent : Theme.ink)
            .frame(maxWidth: .infinity, minHeight: height)
            .background {
                if selected {
                    Capsule().fill(Theme.accent.opacity(0.18))
                        // With no padding left in the rail, the first and last tab's
                        // highlight would stick out past its round ends.
                        .padding(slim && fit.padding == 0 ? 5 : 0)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityValue(item.badge > 0 ? "\(item.badge) new" : "")
        .accessibilityHint("Tab, \(index + 1) of \(items.count)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        // The rail keeps its text small (it caps Dynamic Type at Large), so at the larger
        // accessibility sizes a long press shows the tab big in the middle of the screen,
        // as the system tab bar does.
        .accessibilityShowsLargeContentViewer {
            Label(item.title, systemImage: item.systemImage)
        }
    }
}

extension DuoTabRail {
    /// The tab's symbol, or its picture (your photo) at the size the symbol would take.
    @ViewBuilder fileprivate func icon(_ item: Item, selected: Bool) -> some View {
        if let image = item.image {
            let side = min(slim ? metrics.railIconFrame : 26, (slim ? metrics.railIcon : 21) + 6)
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .frame(width: side, height: side)
                .accessibilityHidden(true)
        } else {
            Image(systemName: item.systemImage)
                .font(.system(size: slim ? metrics.railIcon : 21, weight: .medium))
                .symbolVariant(selected ? .fill : .none)
        }
    }
}

/// Search under the Duo's rail: a round glass button of its own, lit like a rail tab when
/// Search is showing.
struct DuoSearchButton: View {
    let selected: Bool
    let side: CGFloat
    let action: () -> Void
    @Environment(\.iconMetrics) private var metrics

    var body: some View {
        Button(action: action) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: metrics.railIcon, weight: .semibold))
                .foregroundStyle(selected ? Theme.accent : Theme.ink)
                .frame(width: side, height: side)
                .background {
                    if selected { Circle().fill(Theme.accent.opacity(0.18)) }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .modifier(RailGlass())
        .accessibilityLabel("Search")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// The system tab bar's glass on iOS 26 and later, a thin material before that (also the
/// sheets' close button in the Duo's column, SheetClose.swift).
struct RailGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular.interactive(), in: .capsule)
        } else {
            content
                .background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.line))
        }
    }
}

/// Taps on the tab that's already showing, when our own rail draws the tabs (the system
/// tab bar does this by itself): each section clears its navigation path when its count
/// changes.
@Observable final class TabReselect {
    private(set) var counts: [MainTabView.Tab: Int] = [:]
    func reselect(_ tab: MainTabView.Tab) { counts[tab, default: 0] += 1 }
    func count(_ tab: MainTabView.Tab) -> Int { counts[tab] ?? 0 }
}

extension View {
    /// Back to the section's first screen when its tab is tapped again on the rail.
    func popsToRoot(on tab: MainTabView.Tab, path: Binding<NavigationPath>) -> some View {
        modifier(PopToRoot(tab: tab, path: path))
    }
}

private struct PopToRoot: ViewModifier {
    let tab: MainTabView.Tab
    @Binding var path: NavigationPath
    @Environment(TabReselect.self) private var reselect: TabReselect?

    func body(content: Content) -> some View {
        content.onChange(of: reselect?.count(tab) ?? 0) { _, _ in
            if !path.isEmpty { path = NavigationPath() }
        }
    }
}

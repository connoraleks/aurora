import SwiftUI
import UIKit
import WidgetKit

/// Every Home Screen widget side by side, so the same theme choice can be compared from one to the
/// next and with the app. Part of scripts/render-widgets.sh; not in any Xcode target.
enum ThemeSheets {
    @MainActor static func render(to out: URL) throws {
        for (name, sheet) in [("themes-follow", AnyView(FollowSheet())), ("themes-choices", AnyView(ChoicesSheet())), ("themes-defaults", AnyView(DefaultsSheet()))] {
            try WidgetPreviews.png(sheet, scale: 2).write(to: out.appendingPathComponent("\(name).png"))
        }
    }

    /// The sample reader with today's three rings.
    static let snapshot: WidgetSnapshot = {
        var s = Samples.reader
        s.rings = [
            .init(key: "today", label: "Today", value: 14, target: 20, caption: "14 of 20 pages"),
            .init(key: "week", label: "This week", value: 4, target: 5, caption: "4 of 5 days"),
            .init(key: "streak", label: "Streak", value: 12, target: 14, caption: "12 of 14 days"),
        ]
        return s
    }()

    static func entry(_ backdrop: WidgetBackdrop, _ theme: WidgetAppTheme? = nil) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: snapshot, backdrop: backdrop, theme: theme)
    }

    static let small = Sizes.large.small, medium = Sizes.large.medium
}

/// A widget as the Home Screen shows it: its background with the soft light iOS lays over it
/// (`ShelfWall.sheen`), then its words.
private struct Tile<Words: View, Back: View>: View {
    let size: CGSize
    var padding: CGFloat = 16
    @ViewBuilder let words: Words
    @ViewBuilder let back: Back

    var body: some View {
        words
            .padding(padding)
            .frame(width: size.width, height: size.height)
            .background {
                ZStack {
                    back
                    LinearGradient(colors: [.white.opacity(ShelfWall.sheen.top), .white.opacity(ShelfWall.sheen.bottom)], startPoint: .top, endPoint: .bottom)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct ContinueTile: View {
    let entry: SnapshotEntry
    var body: some View {
        Tile(size: ThemeSheets.medium) {
            ContinueReadingView(entry: entry, size: .systemMedium).environment(\.widgetPalette, entry.palette)
        } back: {
            BackdropView(backdrop: entry.backdrop, book: entry.book, theme: entry.theme)
        }
    }
}

private struct StatsTile: View {
    let entry: SnapshotEntry
    var body: some View {
        Tile(size: ThemeSheets.medium) {
            BookStatsView(entry: entry, size: .systemMedium).environment(\.widgetPalette, entry.palette)
        } back: {
            BackdropView(backdrop: entry.backdrop, book: entry.book, theme: entry.theme)
        }
    }
}

private struct CoverMediumTile: View {
    let entry: SnapshotEntry
    var body: some View {
        Tile(size: ThemeSheets.medium, padding: 0) {
            CoverWidgetView(entry: entry, size: .systemMedium).environment(\.widgetPalette, entry.palette)
        } back: {
            CoverWidgetBackground(entry: entry, size: .systemMedium)
        }
    }
}

private struct ShelfTile: View {
    let entry: SnapshotEntry
    let setup: ShelfSetup
    var body: some View {
        Tile(size: ThemeSheets.medium) {
            YearShelfView(entry: entry, size: .systemMedium, setup: setup)
        } back: {
            YearShelfBackground(background: setup.backdrop, deepens: setup.deepens, book: entry.snapshot?.reading.first, theme: entry.theme)
        }
    }
}

private struct RingsTile: View {
    let entry: SnapshotEntry
    var body: some View {
        Tile(size: ThemeSheets.small) { TodayRingsView(entry: entry).environment(\.widgetPalette, entry.palette) } back: { StatsBackdropView(entry: entry) }
    }
}

private struct GoalTile: View {
    let entry: SnapshotEntry
    var body: some View {
        Tile(size: ThemeSheets.small) { ReadingGoalView(entry: entry).environment(\.widgetPalette, entry.palette) } back: { StatsBackdropView(entry: entry) }
    }
}

/// The app's own page and accent in this theme, for comparison.
private struct AppSwatch: View {
    let page: [String]
    let ink: String
    let accent: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("In the app").font(.system(size: 17, weight: .semibold, design: .serif)).foregroundStyle(Color(hex: ink) ?? .white)
            Capsule().fill(Color(hex: accent) ?? .white).frame(height: 6)
            Spacer()
        }
        .padding(16)
        .frame(width: ThemeSheets.small.width, height: ThemeSheets.small.height)
        .background(LinearGradient(colors: page.compactMap { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

private struct Titled<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
            content
        }
    }
}

private struct Missing: View {
    let size: CGSize
    var body: some View {
        Text("Not offered").font(.system(size: 14)).foregroundStyle(.white.opacity(0.7))
            .frame(width: size.width, height: size.height)
            .overlay { RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(.white.opacity(0.3), style: StrokeStyle(lineWidth: 1, dash: [5, 5])) }
    }
}

private let wall = Color(red: 0.34, green: 0.36, blue: 0.4)

/// Following your theme, on each widget that can, beside the app's page in the same theme.
private struct FollowSheet: View {
    /// The app's page colors as AppTheme.pageColors gives them on Night (a picked color is drawn as it is).
    private let themes: [(name: String, page: [String], ink: String, accent: String, theme: WidgetAppTheme)] = [
        ("Teal you picked", ["#005871", "#005871"], "#f4efe4", "#c1fffe", .previewTeal),
        ("Cream you picked", ["#f5e6c8", "#f5e6c8"], "#211d18", "#853e1f", .previewCream),
        ("Rainy window", ["#374550", "#25323f", "#3d454c"], "#f4efe4", "#afd0ec", .previewRain),
        ("Sunset", ["#573d24", "#6b342f", "#603554"], "#f4efe4", "#f4bdb7", .previewSunset),
        ("Night sky", ["#302f53", "#181a3a", "#0f1127", "#2f2653"], "#f4efe4", "#c0aee7", .previewNightSky),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            ForEach(themes, id: \.name) { item in
                let entry = ThemeSheets.entry(.theme, item.theme)
                HStack(alignment: .top, spacing: 20) {
                    Titled(title: item.name) { AppSwatch(page: item.page, ink: item.ink, accent: item.accent) }
                    Titled(title: "Continue reading") { ContinueTile(entry: entry) }
                    Titled(title: "Book and stats") { StatsTile(entry: entry) }
                    Titled(title: "Cover") { CoverMediumTile(entry: entry) }
                    Titled(title: "Bookshelf, app theme") { ShelfTile(entry: entry, setup: ShelfSetup(style: .themeAccent, background: .theme)) }
                    Titled(title: "Bookshelf, main color") { ShelfTile(entry: entry, setup: ShelfSetup(style: .themeAccent, background: .themeMain)) }
                    Titled(title: "Today's rings") { RingsTile(entry: entry) }
                    Titled(title: "Reading goal") { GoalTile(entry: entry) }
                }
            }
        }
        .padding(32)
        .background(wall)
    }
}

/// The backgrounds that share an idea, on each widget that offers one.
private struct ChoicesSheet: View {
    private let rows: [(name: String, backdrop: WidgetBackdrop, shelf: ShelfBackground, cover: Bool, stats: Bool)] = [
        ("Glass", .clear, .smoked, false, true), ("Night", .night, .night, false, true), ("Cover, muted", .softCover, .softCover, false, false), ("Cover", .cover, .cover, true, false),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 26) {
            ForEach(rows, id: \.name) { row in
                let entry = ThemeSheets.entry(row.backdrop)
                HStack(alignment: .top, spacing: 20) {
                    Titled(title: "\(row.name): Continue reading") { ContinueTile(entry: entry) }
                    Titled(title: "Book and stats") { StatsTile(entry: entry) }
                    Titled(title: "Bookshelf") { ShelfTile(entry: entry, setup: ShelfSetup(style: .oak, background: row.shelf)) }
                    Titled(title: "Cover") { if row.cover { CoverMediumTile(entry: entry) } else { Missing(size: ThemeSheets.medium) } }
                    Titled(title: "Today's rings") { if row.stats { RingsTile(entry: entry) } else { Missing(size: ThemeSheets.small) } }
                    Titled(title: "Reading goal") { if row.stats { GoalTile(entry: entry) } else { Missing(size: ThemeSheets.small) } }
                }
            }
        }
        .padding(32)
        .background(wall)
    }
}

/// Each widget as it's added, before Edit Widget, for somebody with a teal theme.
private struct DefaultsSheet: View {
    var body: some View {
        let plain = ThemeSheets.entry(.cover), themed = ThemeSheets.entry(.theme, .previewTeal)
        HStack(alignment: .top, spacing: 20) {
            Titled(title: "In the app") { AppSwatch(page: ["#005871", "#005871"], ink: "#f4efe4", accent: "#c1fffe") }
            Titled(title: "Continue reading") { ContinueTile(entry: plain) }
            Titled(title: "Book and stats") { StatsTile(entry: plain) }
            Titled(title: "Cover") { CoverMediumTile(entry: themed) }
            Titled(title: "Bookshelf") { ShelfTile(entry: plain, setup: ShelfSetup()) }
            Titled(title: "Today's rings") { RingsTile(entry: plain) }
            Titled(title: "Reading goal") { GoalTile(entry: plain) }
        }
        .padding(32)
        .background(wall)
    }
}

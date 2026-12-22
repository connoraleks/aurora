import CoreText
import SwiftUI
import UIKit
import WidgetKit

/// Draws the Book and stats and Year bookshelf widgets at every size into PNGs, for a look
/// without Xcode's canvas or a phone. Built from the widget extension's own sources and run on a simulator by
/// scripts/render-widgets.sh; not part of any Xcode target.
@main
enum WidgetPreviews {
    @MainActor static func main() throws {
        // The spines' faces: a tool has no Info.plist to list them in.
        if let fonts = CommandLine.arguments.dropFirst(2).first {
            let folder = URL(fileURLWithPath: fonts, isDirectory: true)
            for file in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where file.pathExtension == "ttf" {
                CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
            }
        }
        let path = CommandLine.arguments.dropFirst().first ?? NSTemporaryDirectory() + "aurora-widget-previews"
        let out = URL(fileURLWithPath: path, isDirectory: true)
        let covers = out.appendingPathComponent("covers", isDirectory: true)
        try FileManager.default.createDirectory(at: covers, withIntermediateDirectories: true)
        for cover in FakeCover.all {
            try png(cover.frame(width: 360, height: 540), scale: 1).write(to: covers.appendingPathComponent(cover.file))
        }
        WidgetStore.coversOverride = covers

        let reader = SnapshotEntry(date: Date(), snapshot: Samples.reader)
        let listener = SnapshotEntry(date: Date(), snapshot: Samples.listener)
        let fresh = SnapshotEntry(date: Date(), snapshot: Samples.fresh)

        // The Home Screen sizes of a large iPhone, then of the smallest one (tightest fit).
        for (name, sizes) in [("large-phone", Sizes.large), ("small-phone", Sizes.small)] {
            let sheet = Sheet(sizes: sizes, reader: reader, listener: listener, fresh: fresh)
            try png(sheet, scale: 3).write(to: out.appendingPathComponent("book-stats-\(name).png"))
        }
        for (name, family, size) in [("small", WidgetFamily.systemSmall, Sizes.large.small), ("medium", .systemMedium, Sizes.large.medium),
                                     ("large", .systemLarge, Sizes.large.large)] {
            try png(HomeWidget(entry: reader, family: family, size: size), scale: 3).write(to: out.appendingPathComponent("book-stats-\(name).png"))
        }
        // First: it paints the cover art the glass shelf draws behind it.
        try CoverPreviews.render(to: out, covers: covers)
        for (name, sizes) in [("large-phone", Sizes.large), ("small-phone", Sizes.small)] {
            try png(ShelfSheet(sizes: sizes), scale: 3).write(to: out.appendingPathComponent("year-shelf-\(name).png"))
            for (suffix, style) in [("glass", ShelfStyle.glass), ("glass-clear", .glassClear), ("glass-night", .glassNight), ("glass-soft", .glassSoft)] {
                try png(ShelfSheet(sizes: sizes, style: style), scale: 3).write(to: out.appendingPathComponent("year-shelf-\(suffix)-\(name).png"))
            }
            try png(ShelfThemeSheet(sizes: sizes), scale: 3).write(to: out.appendingPathComponent("year-shelf-my-theme-\(name).png"))
        }
        // The four backgrounds of Book and stats and Continue reading, side by side.
        try png(BackdropSheet(sizes: Sizes.large, reader: reader), scale: 3).write(to: out.appendingPathComponent("backgrounds.png"))
        // "My theme" in a few app themes, beside the app's own look.
        for (name, sizes) in [("large-phone", Sizes.large), ("small-phone", Sizes.small)] {
            try png(ThemeSheet(sizes: sizes, reader: reader), scale: 3).write(to: out.appendingPathComponent("my-theme-\(name).png"))
        }
        print("Wrote previews to \(out.path)")
    }

    @MainActor static func png(_ view: some View, scale: CGFloat) throws -> Data {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = scale
        guard let data = renderer.uiImage?.pngData() else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}

struct Sizes {
    let small: CGSize
    let medium: CGSize
    let large: CGSize
    let lock: CGSize

    static let large = Sizes(small: .init(width: 170, height: 170), medium: .init(width: 364, height: 170),
                             large: .init(width: 364, height: 382), lock: .init(width: 172, height: 76))
    static let small = Sizes(small: .init(width: 141, height: 141), medium: .init(width: 292, height: 141),
                             large: .init(width: 292, height: 311), lock: .init(width: 160, height: 72))
}

/// One Home Screen widget as iOS frames it: its background, 16pt margins, rounded corners.
struct HomeWidget: View {
    let entry: SnapshotEntry
    let family: WidgetFamily
    let size: CGSize

    var body: some View {
        BookStatsView(entry: entry, size: family)
            .environment(\.widgetPalette, entry.palette)
            .padding(16)
            .frame(width: size.width, height: size.height)
            .background(BackdropView(backdrop: entry.backdrop, book: entry.book, theme: entry.theme))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// A Lock Screen widget: white on the wallpaper, no background of its own.
struct LockWidget: View {
    let entry: SnapshotEntry
    let family: WidgetFamily
    let size: CGSize

    var body: some View {
        BookStatsView(entry: entry, size: family)
            .foregroundStyle(.white)
            .tint(.white)
            .frame(width: family == .accessoryInline ? 260 : size.width, height: family == .accessoryInline ? 22 : size.height, alignment: .leading)
    }
}

/// The Year bookshelf as iOS frames it.
struct ShelfWidget: View {
    let entry: SnapshotEntry
    let family: WidgetFamily
    let size: CGSize
    var style: ShelfStyle = .cozy

    var body: some View {
        YearShelfView(entry: entry, size: family, style: style)
            .padding(16)
            .frame(width: size.width, height: size.height)
            .background(YearShelfBackground(style: style, book: entry.snapshot?.reading.first, theme: entry.theme))
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

/// Glass, my theme: medium and large in a few app themes.
struct ShelfThemeSheet: View {
    let sizes: Sizes

    var body: some View {
        let themes: [(String, WidgetAppTheme?)] = [("No theme", nil), ("Night sky", .previewNightSky), ("Sunset", .previewSunset),
                                                   ("Meadow", .previewMeadow), ("Custom", .previewCustom)]
        HStack(alignment: .top, spacing: 24) {
            ForEach(themes, id: \.0) { name, theme in
                let entry = SnapshotEntry(date: Date(), snapshot: Samples.reader).with(backdrop: .theme, theme: theme)
                VStack(alignment: .leading, spacing: 16) {
                    Text(name.uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.6))
                    ShelfWidget(entry: entry, family: .systemMedium, size: sizes.medium, style: .glassTheme)
                    ShelfWidget(entry: entry, family: .systemLarge, size: sizes.large, style: .glassTheme)
                }
            }
        }
        .padding(32)
        .background(
            LinearGradient(colors: [Color(red: 0.16, green: 0.13, blue: 0.22), Color(red: 0.05, green: 0.06, blue: 0.1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }
}

/// The Year bookshelf: a full year, and a year that has just begun.
struct ShelfSheet: View {
    let sizes: Sizes
    var style: ShelfStyle = .cozy

    /// Reading a long possessive title, the hardest case for the leaning book's spine.
    private var reading: WidgetSnapshot {
        var reading = Samples.reader
        reading.reading = [.init(id: UUID(), bookId: UUID(), title: "The Butcher's Masquerade", authors: ["Matt Dinniman"], percent: 72,
                                 remaining: nil, finishText: nil, coverFile: style.isGlass ? "ember.png" : nil, format: "audiobook",
                                 totalSeconds: 90000, pageCount: 720, tint: style.isGlass ? "#C4512A" : "#3FA34D", genre: "fantasy",
                                 spinePalette: .init(base: "#040603", accent: "#26f307", ink: "#26f307"))]
        return reading
    }

    var body: some View {
        let full = SnapshotEntry(date: Date(), snapshot: reading)
        let early = SnapshotEntry(date: Date(), snapshot: Samples.earlyYear)
        VStack(alignment: .leading, spacing: 28) {
            labelled("Medium") { ShelfWidget(entry: full, family: .systemMedium, size: sizes.medium, style: style) }
            labelled("Large") { ShelfWidget(entry: full, family: .systemLarge, size: sizes.large, style: style) }
            labelled("Medium, early in the year") { ShelfWidget(entry: early, family: .systemMedium, size: sizes.medium, style: style) }
        }
        .padding(32)
        .background(
            LinearGradient(colors: [Color(red: 0.16, green: 0.13, blue: 0.22), Color(red: 0.05, green: 0.06, blue: 0.1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }

    private func labelled(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(.white.opacity(0.6))
            content()
        }
    }
}

/// Book and stats on each background a widget can pick in Edit Widget.
struct BackdropSheet: View {
    let sizes: Sizes
    let reader: SnapshotEntry

    var body: some View {
        HStack(alignment: .top, spacing: 24) {
            ForEach([(WidgetBackdrop.clear, "Clear"), (.night, "Night"), (.softCover, "Soft cover"), (.cover, "Cover color")], id: \.0) { backdrop, name in
                let entry = reader.with(backdrop: backdrop)
                VStack(alignment: .leading, spacing: 16) {
                    Text(name.uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.6))
                    HomeWidget(entry: entry, family: .systemMedium, size: sizes.medium)
                    HomeWidget(entry: entry, family: .systemLarge, size: sizes.large)
                }
            }
        }
        .padding(32)
        .background(
            LinearGradient(colors: [Color(red: 0.2, green: 0.31, blue: 0.42), Color(red: 0.04, green: 0.07, blue: 0.13)],
                           startPoint: .top, endPoint: .bottom)
        )
    }
}

extension SnapshotEntry {
    func with(backdrop: WidgetBackdrop, theme: WidgetAppTheme? = nil) -> SnapshotEntry {
        var entry = self
        entry.backdrop = backdrop
        entry.theme = theme
        return entry
    }
}

/// Book and stats on "My theme" with a few app themes: the app's own look (no theme), Night sky,
/// Sunset, Meadow and a custom pick. Small, medium and large of each.
struct ThemeSheet: View {
    let sizes: Sizes
    let reader: SnapshotEntry

    var body: some View {
        let themes: [(String, WidgetAppTheme?)] = [("No theme", nil), ("Night sky", .previewNightSky), ("Sunset", .previewSunset),
                                                   ("Meadow", .previewMeadow), ("Custom", .previewCustom)]
        HStack(alignment: .top, spacing: 24) {
            ForEach(themes, id: \.0) { name, theme in
                let entry = reader.with(backdrop: .theme, theme: theme)
                VStack(alignment: .leading, spacing: 16) {
                    Text(name.uppercased())
                        .font(.system(size: 10, weight: .semibold))
                        .tracking(1.2)
                        .foregroundStyle(.white.opacity(0.6))
                    HomeWidget(entry: entry, family: .systemSmall, size: sizes.small)
                    HomeWidget(entry: entry, family: .systemMedium, size: sizes.medium)
                    HomeWidget(entry: entry, family: .systemLarge, size: sizes.large)
                }
            }
        }
        .padding(32)
        .background(
            LinearGradient(colors: [Color(red: 0.2, green: 0.31, blue: 0.42), Color(red: 0.04, green: 0.07, blue: 0.13)],
                           startPoint: .top, endPoint: .bottom)
        )
    }
}

struct Sheet: View {
    let sizes: Sizes
    let reader: SnapshotEntry
    let listener: SnapshotEntry
    let fresh: SnapshotEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            HStack(alignment: .top, spacing: 24) {
                labelled("Small") { HomeWidget(entry: reader, family: .systemSmall, size: sizes.small) }
                labelled("Medium") { HomeWidget(entry: reader, family: .systemMedium, size: sizes.medium) }
            }
            HStack(alignment: .top, spacing: 24) {
                labelled("Large") { HomeWidget(entry: reader, family: .systemLarge, size: sizes.large) }
                VStack(alignment: .leading, spacing: 24) {
                    labelled("Lock Screen") { LockWidget(entry: reader, family: .accessoryRectangular, size: sizes.lock) }
                    labelled("Lock Screen, above the clock") { LockWidget(entry: reader, family: .accessoryInline, size: sizes.lock) }
                    labelled("Lock Screen, audiobook") { LockWidget(entry: listener, family: .accessoryRectangular, size: sizes.lock) }
                }
            }
            HStack(alignment: .top, spacing: 24) {
                labelled("Audiobook week, streak needs today") { HomeWidget(entry: listener, family: .systemSmall, size: sizes.small) }
                labelled("Long title, no yearly goal") { HomeWidget(entry: listener, family: .systemMedium, size: sizes.medium) }
            }
            HStack(alignment: .top, spacing: 24) {
                labelled("Large, audiobook") { HomeWidget(entry: listener, family: .systemLarge, size: sizes.large) }
                VStack(alignment: .leading, spacing: 24) {
                    labelled("Nothing being read") { HomeWidget(entry: fresh, family: .systemSmall, size: sizes.small) }
                }
            }
            labelled("Nothing being read") { HomeWidget(entry: fresh, family: .systemMedium, size: sizes.medium) }
        }
        .padding(32)
        .background(
            LinearGradient(colors: [Color(red: 0.16, green: 0.13, blue: 0.22), Color(red: 0.05, green: 0.06, blue: 0.1)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }

    private func labelled(_ title: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased())
                .font(.system(size: 10, weight: .semibold))
                .tracking(1.2)
                .foregroundStyle(.white.opacity(0.6))
            content()
        }
    }
}

/// A made-up cover, so the previews show the cover-tinted background as a real book does.
struct FakeCover: View {
    let file: String
    let title: String
    let author: String
    let colors: [Color]

    static let all = [
        FakeCover(file: "saltwater.png", title: "Saltwater\nHymns", author: "Ada Okafor",
                  colors: [Color(red: 0.07, green: 0.36, blue: 0.45), Color(red: 0.93, green: 0.56, blue: 0.33)]),
        FakeCover(file: "quiet.png", title: "The Long\nQuiet", author: "M. Hale",
                  colors: [Color(red: 0.32, green: 0.2, blue: 0.5), Color(red: 0.08, green: 0.09, blue: 0.2)]),
    ]

    var body: some View {
        ZStack {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
            Circle().fill(.white.opacity(0.16)).frame(width: 240, height: 240).offset(x: 90, y: -110)
            Circle().stroke(.white.opacity(0.28), lineWidth: 3).frame(width: 320, height: 320).offset(x: -100, y: 190)
            VStack(alignment: .leading) {
                Text(title).font(.system(size: 50, weight: .bold, design: .serif))
                Spacer()
                Text(author.uppercased()).font(.system(size: 17, weight: .semibold)).tracking(3)
            }
            .foregroundStyle(.white)
            .padding(30)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

enum Samples {
    private static func day(_ offset: Int) -> String {
        let start = Calendar.current.startOfDay(for: Date())
        return WidgetSnapshot.Streak.dayFormatter.string(from: Calendar.current.date(byAdding: .day, value: offset, to: start) ?? start)
    }

    private static func days(pages: [Int], minutes: [Int]) -> [WidgetSnapshot.Day] {
        zip(pages, minutes).enumerated().map { i, amount in
            .init(date: day(i - 6), pages: amount.0, seconds: amount.1 * 60, percent: 0)
        }
    }

    /// A paper reader mid-streak with a yearly goal.
    static let reader = WidgetSnapshot(
        reading: [
            .init(id: UUID(), bookId: UUID(), title: "Saltwater Hymns", authors: ["Ada Okafor"], percent: 41,
                  remaining: "200 pages left", finishText: "Done by Saturday at your pace", coverFile: "saltwater.png",
                  format: "physical", totalPages: 340),
        ],
        goal: .init(year: Calendar.current.component(.year, from: Date()), target: 28, finished: 22, paceText: "Right on track"),
        streak: .init(current: 12, atRisk: false, day: day(0), longest: 30),
        updatedAt: Date(),
        finished: spines,
        days: days(pages: [22, 0, 35, 18, 41, 9, 14], minutes: [0, 25, 0, 0, 20, 0, 0])
    )

    /// A year of finished books with the spine colors the website works out from their covers (as
    /// in the app's `-showcaseSpines`): short and long titles, thin and thick, dark and pale covers.
    private static let books: [(String, String, Int, String, String, String, String)] = [
        ("Red Rising", "Pierce Brown", 442, "fantasy", "#171313", "#ca3635", "#f4ebdd"),
        ("The Waste Lands", "Stephen King", 566, "fantasy", "#0b0b0e", "#951f31", "#f4ebdd"),
        ("Roadside Picnic", "Arkady Strugatsky", 170, "science-fiction", "#819986", "#0a0d0e", "#0a0d0e"),
        ("Carl’s Doomsday Scenario", "Matt Dinniman", 384, "fantasy", "#14070b", "#fe01dc", "#fe01dc"),
        ("The Dungeon Anarchist’s Cookbook", "Matt Dinniman", 544, "fantasy", "#1c100e", "#e1ca10", "#e1ca10"),
        ("1984", "George Orwell", 368, "dystopian", "#ce0101", "#e5b9b3", "#f4ebdd"),
        ("The Fall of Hyperion", "Dan Simmons", 561, "science-fiction", "#110f0f", "#c78f1f", "#c78f1f"),
        ("Animal Farm", "George Orwell", 128, "politics", "#382726", "#a38b66", "#f4ebdd"),
        ("The Time Machine", "H. G. Wells", 120, "science-fiction", "#3498ac", "#213639", "#1b1a1f"),
        ("The Gate of the Feral Gods", "Matt Dinniman", 600, "fantasy", "#010101", "#f1f703", "#f1f703"),
        ("A Short Stay in Hell", "Steven L. Peck", 104, "fantasy", "#ae9b84", "#4e4139", "#1b1a1f"),
        ("The Hitchhiker's Guide to the Galaxy", "Douglas Adams", 216, "humor", "#251b47", "#c9dade", "#c9dade"),
        ("The Shining", "Stephen King", 497, "horror", "#406f66", "#fafae7", "#f4ebdd"),
        ("Annihilation", "Jeff Vandermeer", 195, "thriller", "#fbeec9", "#0d0908", "#0d0908"),
        ("11/22/63", "Stephen King", 849, "fantasy", "#c7b38e", "#cf292d", "#1b1a1f"),
        ("To Kill a Mockingbird", "Harper Lee", 323, "classics", "#1f0e0f", "#676e5d", "#f4ebdd"),
        ("The Three-Body Problem", "Liu Cixin", 472, "science-fiction", "#1d3e7b", "#92b143", "#f4ebdd"),
        ("The Lightning Thief", "Rick Riordan", 377, "fantasy", "#212a21", "#b8cdae", "#b8cdae"),
        ("It", "Stephen King", 1184, "horror", "#e1e1dc", "#82130b", "#82130b"),
        ("The Gunslinger", "Stephen King", 255, "fantasy", "#39190e", "#d57f2b", "#d57f2b"),
    ]

    /// Then two whose colors aren't known: one with its cover's main color, one with nothing.
    static let spines: [WidgetSnapshot.Spine] = books.map {
        .init(title: $0.0, tint: nil, author: $0.1, pages: $0.2, genre: $0.3, palette: .init(base: $0.4, accent: $0.5, ink: $0.6))
    } + [
        .init(title: "Tress of the Emerald Sea", tint: "#1E6B52", author: "Brandon Sanderson", pages: 369, genre: "fantasy"),
        .init(title: "Fern Country", tint: nil),
    ]

    /// Three books in, with most of the goal still to go.
    static let earlyYear = WidgetSnapshot(
        reading: reader.reading,
        goal: .init(year: Calendar.current.component(.year, from: Date()), target: 24, finished: 3, paceText: "Right on track"),
        streak: .init(current: 4, atRisk: false, day: day(0), longest: 9),
        updatedAt: Date(),
        finished: Array(spines.prefix(3))
    )

    /// An audiobook listener who hasn't read today, with a long title and no yearly goal.
    static let listener = WidgetSnapshot(
        reading: [
            .init(id: UUID(), bookId: UUID(), title: "The Long Quiet of the Northern Lighthouse Keepers", authors: ["M. Hale", "Jordan Abernathy-Whitcombe"],
                  percent: 64, remaining: "2h 10m left", finishText: "Could finish tomorrow", coverFile: "quiet.png",
                  format: "audiobook", totalSeconds: 36000),
        ],
        goal: nil,
        streak: .init(current: 5, atRisk: false, day: day(-1), longest: 5),
        updatedAt: Date(),
        days: days(pages: [0, 0, 0, 0, 0, 0, 0], minutes: [45, 30, 0, 65, 40, 55, 0])
    )

    /// Signed in with stats, but nothing on the Reading shelf.
    static let fresh = WidgetSnapshot(
        reading: [],
        goal: .init(year: Calendar.current.component(.year, from: Date()), target: 12, finished: 3, paceText: "9 to go, 18 days left."),
        streak: .init(current: 0, atRisk: false, day: day(0), longest: 9),
        updatedAt: Date(),
        days: days(pages: [0, 0, 12, 0, 0, 0, 0], minutes: [0, 0, 0, 0, 0, 0, 0])
    )
}

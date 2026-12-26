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
        for (i, book) in Samples.spines.enumerated() {
            try png(SpineCover(book: book, pattern: i % 4).frame(width: 260, height: 390), scale: 1).write(to: covers.appendingPathComponent(Samples.coverFile(i)))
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
        // Every setting of the Bookshelf widget: which books, their order, covers, the shelf, the background, the heading.
        for (name, sizes) in [("large-phone", Sizes.large), ("small-phone", Sizes.small)] {
            try png(ShelfSettingsSheet(sizes: sizes), scale: 3).write(to: out.appendingPathComponent("bookshelf-settings-\(name).png"))
            try png(ShelfLooksSheet(sizes: sizes), scale: 3).write(to: out.appendingPathComponent("bookshelf-looks-\(name).png"))
            try png(ShelfThemeColorsSheet(sizes: sizes), scale: 3).write(to: out.appendingPathComponent("bookshelf-theme-\(name).png"))
            try png(ShelfBackgroundsSheet(sizes: sizes), scale: 3).write(to: out.appendingPathComponent("bookshelf-backgrounds-\(name).png"))
        }
        // The four backgrounds of Book and stats and Continue reading, side by side.
        try png(BackdropSheet(sizes: Sizes.large, reader: reader), scale: 3).write(to: out.appendingPathComponent("backgrounds.png"))
        // "My theme" in a few app themes, beside the app's own look.
        for (name, sizes) in [("large-phone", Sizes.large), ("small-phone", Sizes.small)] {
            try png(ThemeSheet(sizes: sizes, reader: reader), scale: 3).write(to: out.appendingPathComponent("my-theme-\(name).png"))
        }
        // Every widget side by side, to compare what the same choice looks like on each.
        try ThemeSheets.render(to: out)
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

/// The Bookshelf as iOS frames it.
struct ShelfWidget: View {
    let entry: SnapshotEntry
    let family: WidgetFamily
    let size: CGSize
    var setup = ShelfSetup()

    var body: some View {
        YearShelfView(entry: entry, size: family, setup: setup)
            .padding(16)
            .frame(width: size.width, height: size.height)
            .background(YearShelfBackground(background: setup.backdrop(on: entry.theme), deepens: setup.deepens, book: entry.snapshot?.reading.first, theme: entry.theme))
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
                    ShelfWidget(entry: entry, family: .systemMedium, size: sizes.medium, setup: ShelfSetup(style: .glassTheme))
                    ShelfWidget(entry: entry, family: .systemLarge, size: sizes.large, setup: ShelfSetup(style: .glassTheme))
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

/// The Bookshelf as it starts out: a full year, and a year that has just begun.
struct ShelfSheet: View {
    let sizes: Sizes
    var style: ShelfStyle = .cozy

    /// Reading a long possessive title, the hardest case for the leaning book's spine.
    private var reading: WidgetSnapshot {
        var reading = Samples.reader
        reading.reading = [.init(id: UUID(), bookId: UUID(), title: "The Butcher's Masquerade", authors: ["Matt Dinniman"], percent: 72,
                                 remaining: nil, finishText: nil, coverFile: style.isGlass ? "ember.png" : nil, format: "audiobook",
                                 totalSeconds: 90000, pageCount: 720, tint: style.isGlass ? "#C4512A" : "#3FA34D", genre: "fantasy",
                                 spinePalette: .init(base: "#040603", accent: "#26f307", ink: "#26f307"), seriesKey: "dungeoncrawlercarl")]
        return reading
    }

    var body: some View {
        let full = SnapshotEntry(date: Date(), snapshot: reading)
        let early = SnapshotEntry(date: Date(), snapshot: Samples.earlyYear)
        VStack(alignment: .leading, spacing: 28) {
            labelled("Medium") { ShelfWidget(entry: full, family: .systemMedium, size: sizes.medium, setup: ShelfSetup(style: style)) }
            labelled("Large") { ShelfWidget(entry: full, family: .systemLarge, size: sizes.large, setup: ShelfSetup(style: style)) }
            labelled("Medium, early in the year") { ShelfWidget(entry: early, family: .systemMedium, size: sizes.medium, setup: ShelfSetup(style: style)) }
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

/// A heading over a preview.
private struct Labelled<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
            content
        }
    }
}

private let wallpaper = LinearGradient(colors: [Color(red: 0.2, green: 0.31, blue: 0.42), Color(red: 0.04, green: 0.07, blue: 0.13)],
                                       startPoint: .top, endPoint: .bottom)

/// What Edit Widget changes on the Bookshelf, one setting at a time.
struct ShelfSettingsSheet: View {
    let sizes: Sizes

    var body: some View {
        let entry = SnapshotEntry(date: Date(), snapshot: Samples.shelves)
        let shelf = { (title: String, setup: ShelfSetup) in
            Labelled(title: title) { ShelfWidget(entry: entry, family: .systemMedium, size: sizes.medium, setup: setup) }
        }
        let big = { (title: String, setup: ShelfSetup) in
            Labelled(title: title) { ShelfWidget(entry: entry, family: .systemLarge, size: sizes.large, setup: setup) }
        }
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 24) {
                shelf("Books: Finished this year (as today)", ShelfSetup())
                shelf("Books: My favorites", ShelfSetup(shelf: WidgetSnapshot.ShelfID.favorites))
                shelf("Books: Want to read", ShelfSetup(shelf: WidgetSnapshot.ShelfID.wantToRead))
                shelf("Books: one of your own shelves", ShelfSetup(shelf: "cozy"))
                shelf("Books: Reading now, as covers", ShelfSetup(shelf: WidgetSnapshot.ShelfID.reading, faces: .covers))
            }
            VStack(alignment: .leading, spacing: 24) {
                shelf("Show: Covers", ShelfSetup(faces: .covers))
                shelf("Order: Color", ShelfSetup(order: .color))
                shelf("Order: Series", ShelfSetup(order: .series))
                shelf("Custom title", ShelfSetup(title: "My 2026 reads"))
                shelf("No title, no count", ShelfSetup(faces: .covers, showsTitle: false, showsCount: false))
            }
            VStack(alignment: .leading, spacing: 24) {
                big("All the books I've read, by color", ShelfSetup(shelf: WidgetSnapshot.ShelfID.read, order: .color))
                big("The same, as covers", ShelfSetup(shelf: WidgetSnapshot.ShelfID.read, order: .color, faces: .covers))
                shelf("A shelf that was removed", ShelfSetup(shelf: "gone", style: .oak))
            }
        }
        .padding(32)
        .background(wallpaper)
    }
}

/// Medium bookshelves under their settings, `columns` to a row.
private struct ShelfGrid: View {
    let sizes: Sizes
    let columns: Int
    var theme: WidgetAppTheme? = .previewSunset
    let items: [(title: String, snapshot: WidgetSnapshot, setup: ShelfSetup)]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            ForEach(Array(stride(from: 0, to: items.count, by: columns)), id: \.self) { first in
                HStack(alignment: .top, spacing: 24) {
                    ForEach(first ..< min(first + columns, items.count), id: \.self) { i in
                        Labelled(title: items[i].title) {
                            ShelfWidget(entry: SnapshotEntry(date: Date(), snapshot: items[i].snapshot, backdrop: .theme, theme: theme),
                                        family: .systemMedium, size: sizes.medium, setup: items[i].setup)
                        }
                    }
                }
            }
        }
    }
}

/// What the Shelf setting offers, each on the background that goes with it, then a few shelves and
/// backgrounds picked apart from each other, and the switch for the goal's outlines.
struct ShelfLooksSheet: View {
    let sizes: Sizes

    var body: some View {
        let shelves: [(ShelfStyle, String)] = [(.cozy, "Walnut (as today)"), (.oak, "Oak"), (.white, "White"), (.black, "Black"), (.blush, "Blush"),
                                               (.mustard, "Mustard yellow"), (.terracotta, "Terracotta"), (.sage, "Sage green"), (.blue, "Midnight blue"),
                                               (.burgundy, "Burgundy"), (.plum, "Plum"), (.glassClear, "Glass"), (.plain, "No shelf")]
        let mixes: [(String, ShelfSetup)] = [
            ("Walnut on Cream", ShelfSetup(style: .cozy, background: .cream)), ("White on Midnight blue", ShelfSetup(style: .white, background: .blue)),
            ("Black on Blush", ShelfSetup(style: .black, background: .blush)), ("Glass on Pale gray", ShelfSetup(style: .glassClear, background: .gray)),
            ("Oak on your book's cover", ShelfSetup(faces: .covers, style: .oak, background: .cover)), ("Glass on Cream, covers", ShelfSetup(faces: .covers, style: .glassClear, background: .cream)),
            ("No shelf on Plum, covers", ShelfSetup(faces: .covers, style: .plain, background: .plum)), ("White on Blush, covers", ShelfSetup(faces: .covers, style: .white, background: .blush)),
        ]
        VStack(alignment: .leading, spacing: 40) {
            ShelfGrid(sizes: sizes, columns: 4, items: shelves.map { ("Shelf: \($0.1)", Samples.shelves, ShelfSetup(style: $0.0)) })
            ShelfGrid(sizes: sizes, columns: 4, items: mixes.map { ($0.0, Samples.shelves, $0.1) })
            ShelfGrid(sizes: sizes, columns: 4, items: [
                ("Goal outlines on, Walnut", Samples.earlyYear, ShelfSetup()), ("Goal outlines on, Glass on Cream", Samples.earlyYear, ShelfSetup(style: .glassClear, background: .cream)),
                ("Goal outlines on, Black on Blush", Samples.earlyYear, ShelfSetup(style: .black, background: .blush)), ("Goal outlines off", Samples.earlyYear, ShelfSetup(showsOutlines: false)),
            ])
        }
        .padding(32)
        .background(wallpaper)
    }
}

/// The shelf and background that follow your app theme: a blue one with a yellow accent, then a few
/// of the app's own.
struct ShelfThemeColorsSheet: View {
    let sizes: Sizes

    var body: some View {
        let blueYellow = WidgetAppTheme(backdrop: .wash, wash: ShelfWall.painted("#2f5fb3").map { [$0.top, $0.bottom] } ?? [], mainColor: "#2f5fb3", accentColor: "#f2c14e")
        let accentShelf = ShelfSetup(style: .themeAccent), mainShelf = ShelfSetup(style: .themeMain)
        VStack(alignment: .leading, spacing: 24) {
            ShelfGrid(sizes: sizes, columns: 4, theme: blueYellow, items: [
                ("Blue and yellow theme: accent shelf", Samples.shelves, accentShelf), ("Main color shelf", Samples.shelves, mainShelf),
                ("Accent shelf, covers", Samples.shelves, ShelfSetup(faces: .covers, style: .themeAccent)),
                ("Accent shelf, goal outlines", Samples.earlyYear, accentShelf),
                ("Main color shelf on My app theme", Samples.shelves, ShelfSetup(style: .themeMain, background: .theme)),
                ("Accent shelf on Black", Samples.shelves, ShelfSetup(style: .themeAccent, background: .black)),
                ("Glass on My app theme", Samples.shelves, ShelfSetup(style: .glassClear, background: .theme)),
                ("White on the accent", Samples.shelves, ShelfSetup(style: .white, background: .themeAccent)),
            ])
            ForEach([("Sunset", WidgetAppTheme.previewSunset), ("Meadow", .previewMeadow), ("Custom teal and blue", .previewCustom)], id: \.0) { name, theme in
                ShelfGrid(sizes: sizes, columns: 4, theme: theme, items: [
                    ("\(name): accent shelf", Samples.shelves, accentShelf), ("\(name): main color shelf", Samples.shelves, mainShelf),
                    ("\(name): accent shelf, app theme behind", Samples.shelves, ShelfSetup(style: .themeAccent, background: .theme)),
                    ("\(name): accent shelf, covers", Samples.shelves, ShelfSetup(faces: .covers, style: .themeAccent)),
                ])
            }
            ShelfGrid(sizes: sizes, columns: 4, theme: nil, items: [
                ("No theme: accent shelf", Samples.shelves, accentShelf), ("No theme: main color shelf", Samples.shelves, mainShelf),
            ])
        }
        .padding(32)
        .background(wallpaper)
    }
}

/// Every background behind the same oak shelf.
struct ShelfBackgroundsSheet: View {
    let sizes: Sizes

    var body: some View {
        let backgrounds: [(ShelfBackground, String)] = [
            (.brown, "Dark brown"), (.black, "Black"), (.cream, "Cream"), (.gray, "Pale gray"), (.blush, "Blush"),
            (.mustard, "Mustard yellow"), (.terracotta, "Terracotta"), (.sage, "Sage green"), (.blue, "Midnight blue"),
            (.burgundy, "Burgundy"), (.plum, "Plum"), (.smoked, "Smoked glass"), (.night, "Night glow"), (.cover, "Your book's cover"),
            (.softCover, "Your book's cover, muted"), (.theme, "My app theme (Sunset)"),
        ]
        ShelfGrid(sizes: sizes, columns: 4, items: backgrounds.map { ("Background: \($0.1)", Samples.shelves, ShelfSetup(style: .oak, background: $0.0)) } + [
            // The hardest one for the heading.
            ("Your book's cover, a white one", Samples.whiteCover, ShelfSetup(style: .oak, background: .cover)),
            ("The same on Glass", Samples.whiteCover, ShelfSetup(style: .glassClear, background: .cover)),
        ])
            .padding(32)
            .background(wallpaper)
    }
}

/// A made-up cover in a sample book's spine colors.
struct SpineCover: View {
    let book: WidgetSnapshot.Spine
    let pattern: Int

    var body: some View {
        let palette = WidgetSpines.palette(book.palette, tint: book.tint, title: book.title)
        let accent = Color(hex: palette.accent) ?? .white
        ZStack {
            Color(hex: palette.base) ?? .gray
            switch pattern {
            case 0: Circle().fill(accent.opacity(0.85)).frame(width: 150).offset(x: 20, y: 70)
            case 1: Rectangle().fill(accent.opacity(0.8)).frame(height: 90).offset(y: 120)
            case 2: Rectangle().strokeBorder(accent, lineWidth: 5).padding(14)
            default: Ellipse().fill(accent.opacity(0.7)).frame(width: 340, height: 200).offset(y: 190)
            }
            Text(WidgetSnapshot.spineTitle(book.title))
                .font(Spines.font(Spines.style(genre: book.genre), size: 36))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.5)
                .foregroundStyle(Color(hex: palette.ink) ?? .white)
                .padding(26)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .clipped()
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

    /// The series some are in and their number there, for shelving by series; a series' spines match.
    private static let series: [String: (String, Double)] = [
        "Red Rising": ("redrising", 1), "The Gunslinger": ("darktower", 1), "The Waste Lands": ("darktower", 3),
        "Carl’s Doomsday Scenario": ("dungeoncrawlercarl", 2), "The Dungeon Anarchist’s Cookbook": ("dungeoncrawlercarl", 3),
        "The Gate of the Feral Gods": ("dungeoncrawlercarl", 4), "The Fall of Hyperion": ("hyperioncantos", 2),
        "The Three-Body Problem": ("remembranceofearthspast", 1), "The Lightning Thief": ("percyjackson", 1),
    ]

    /// Then two whose colors aren't known: one with its cover's main color, one with nothing.
    static let spines: [WidgetSnapshot.Spine] = books.map {
        .init(title: $0.0, tint: nil, author: $0.1, pages: $0.2, genre: $0.3, palette: .init(base: $0.4, accent: $0.5, ink: $0.6),
              series: series[$0.0]?.0, seriesPlace: series[$0.0]?.1)
    } + [
        .init(title: "Tress of the Emerald Sea", tint: "#1E6B52", author: "Brandon Sanderson", pages: 369, genre: "fantasy"),
        .init(title: "Fern Country", tint: nil),
    ]

    static func coverFile(_ i: Int) -> String { "spine-\(i).png" }

    /// The same reader with every shelf the Bookshelf widget can show.
    static let shelves: WidgetSnapshot = {
        let books = spines.enumerated().map { i, spine in
            var book = spine
            book.id = UUID()
            // The last two have no cover: their titles stand in.
            book.coverFile = i < spines.count - 2 ? coverFile(i) : nil
            book.finishedOn = String(format: "2026-%02d-10", i / 2 + 1)
            return book
        }
        var all = reader
        all.finished = books
        // Everything read: the year's books twice over, so the large shelf is full.
        all.shelfBooks = books
        all.shelves = [
            .init(id: WidgetSnapshot.ShelfID.read, name: "", count: 143, books: Array(books.indices) + Array(books.indices)),
            .init(id: WidgetSnapshot.ShelfID.favorites, name: "", count: 7, books: [6, 1, 12, 14, 17, 9, 0]),
            .init(id: WidgetSnapshot.ShelfID.reading, name: "", count: 4, books: [16, 3, 8]),
            .init(id: WidgetSnapshot.ShelfID.wantToRead, name: "", count: 41, books: [18, 5, 11, 20, 2, 15, 13, 7, 10, 4, 19, 0, 1, 6]),
            .init(id: "cozy", name: "Cozy fantasy", count: 5, books: [20, 11, 17, 21, 8]),
        ]
        return all
    }()

    /// The same, reading a book with a white cover.
    static let whiteCover: WidgetSnapshot = {
        var all = shelves
        all.reading = [.init(id: UUID(), bookId: UUID(), title: "It", authors: ["Stephen King"], percent: 40, remaining: nil, finishText: nil,
                             coverFile: books.firstIndex { $0.0 == "It" }.map(coverFile), format: "physical", pageCount: 1184, genre: "horror",
                             spinePalette: .init(base: "#e1e1dc", accent: "#82130b", ink: "#82130b"))]
        return all
    }()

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

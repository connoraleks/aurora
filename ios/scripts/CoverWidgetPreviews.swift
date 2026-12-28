import SwiftUI
import UIKit
import WidgetKit

/// The Cover widget at the iPhone Duo's sizes: tall and large unfolded, large, medium and small
/// folded. Part of scripts/render-widgets.sh; not in any Xcode target.
enum CoverPreviews {
    /// Unfolded sizes are measured off a photo of the Duo's Home Screen (not documented by Apple).
    static let tall = CGSize(width: 329, height: 544)
    static let unfoldedLarge = CGSize(width: 329, height: 345)

    @MainActor static func render(to out: URL, covers: URL) throws {
        for art in PaintedCover.all {
            try WidgetPreviews.png(art.frame(width: 720, height: 1080), scale: 1).write(to: covers.appendingPathComponent(art.file))
        }
        for art in ShapedCover.all {
            try WidgetPreviews.png(art.frame(width: art.size.width, height: art.size.height), scale: 1).write(to: covers.appendingPathComponent(art.file))
        }
        try WidgetPreviews.png(CoverShapesSheet(), scale: 2).write(to: out.appendingPathComponent("cover-shapes.png"))
        try WidgetPreviews.png(CoverSheet(), scale: 3).write(to: out.appendingPathComponent("cover-duo.png"))
        try WidgetPreviews.png(CoverStatesSheet(), scale: 3).write(to: out.appendingPathComponent("cover-books.png"))
        // At 2x: its seven themes are wider than the renderer can draw (8192 px) at 3x.
        try WidgetPreviews.png(CoverThemeSheet(), scale: 2).write(to: out.appendingPathComponent("cover-my-theme.png"))
    }
}

/// One Cover widget as iOS frames it: the art behind, rounded corners, no margins.
struct CoverTile: View {
    let entry: SnapshotEntry
    let family: WidgetFamily
    let size: CGSize

    var body: some View {
        ZStack {
            CoverWidgetBackground(entry: entry, size: family)
            CoverWidgetView(entry: entry, size: family)
                .environment(\.widgetPalette, entry.palette)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .environment(\.colorScheme, .dark)
    }
}

private struct CoverSheet: View {
    private let ember = SnapshotEntry(date: Date(), snapshot: CoverSamples.ember)

    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            HStack(alignment: .top, spacing: 30) {
                labelled("Unfolded · tall") { CoverTile(entry: ember, family: .systemLarge, size: CoverPreviews.tall) }
                labelled("Unfolded · large") { CoverTile(entry: ember, family: .systemLarge, size: CoverPreviews.unfoldedLarge) }
                labelled("Folded · large") { CoverTile(entry: ember, family: .systemLarge, size: Sizes.large.large) }
            }
            HStack(alignment: .top, spacing: 30) {
                labelled("Folded · medium") { CoverTile(entry: ember, family: .systemMedium, size: Sizes.large.medium) }
                labelled("Small") { CoverTile(entry: ember, family: .systemSmall, size: Sizes.large.small) }
                labelled("Small, smallest iPhone") { CoverTile(entry: ember, family: .systemSmall, size: Sizes.small.small) }
            }
        }
        .padding(32)
        .background(previewBackdrop)
    }
}

private struct CoverStatesSheet: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 30) {
            HStack(alignment: .top, spacing: 30) {
                labelled("No series or chapters: pages") {
                    CoverTile(entry: SnapshotEntry(date: Date(), snapshot: CoverSamples.paper), family: .systemLarge, size: CoverPreviews.tall)
                }
                labelled("Audiobook with Audible chapters") {
                    CoverTile(entry: SnapshotEntry(date: Date(), snapshot: CoverSamples.listener), family: .systemLarge, size: CoverPreviews.tall)
                }
                labelled("No cover art, long title") {
                    CoverTile(entry: SnapshotEntry(date: Date(), snapshot: CoverSamples.noArt), family: .systemLarge, size: CoverPreviews.tall)
                }
            }
            HStack(alignment: .top, spacing: 30) {
                labelled("Medium, audiobook") {
                    CoverTile(entry: SnapshotEntry(date: Date(), snapshot: CoverSamples.listener), family: .systemMedium, size: Sizes.large.medium)
                }
                labelled("Nothing being read") {
                    CoverTile(entry: SnapshotEntry(date: Date(), snapshot: Samples.fresh), family: .systemMedium, size: Sizes.large.medium)
                }
            }
        }
        .padding(32)
        .background(previewBackdrop)
    }
}

/// Covers of every shape at the sizes that show the whole cover: each one's gold frame must be
/// complete, and the sideways title readable from its first letter to its last.
private struct CoverShapesSheet: View {
    var body: some View {
        HStack(alignment: .top, spacing: 30) {
            ForEach(ShapedCover.all, id: \.file) { art in
                let entry = SnapshotEntry(date: Date(), snapshot: CoverSamples.shaped(art)).with(backdrop: .theme, theme: .previewRain)
                labelled(art.name) {
                    VStack(alignment: .leading, spacing: 24) {
                        CoverTile(entry: entry, family: .systemLarge, size: CoverPreviews.tall)
                        CoverTile(entry: entry, family: .systemLarge, size: CoverPreviews.unfoldedLarge)
                        CoverTile(entry: entry, family: .systemLarge, size: Sizes.small.large)
                    }
                }
            }
        }
        .padding(32)
        .background(previewBackdrop)
    }
}

/// A made-up cover of any shape, framed at its very edge so any cropping shows.
struct ShapedCover: View {
    let name: String
    let file: String
    let title: String
    let size: CGSize
    let paper: Color

    static let all = [
        ShapedCover(name: "Sideways title", file: "sideways.png", title: "Golden Son", size: CGSize(width: 720, height: 1094), paper: Color(red: 0.05, green: 0.04, blue: 0.04)),
        ShapedCover(name: "Pale cover, long title", file: "pale.png", title: "The Butcher's Masquerade: Dungeon Crawler Carl Book 5", size: CGSize(width: 720, height: 1080), paper: Color(red: 0.95, green: 0.93, blue: 0.88)),
        ShapedCover(name: "Tall comic", file: "comic.png", title: "Night Parade", size: CGSize(width: 700, height: 1140), paper: Color(red: 0.55, green: 0.1, blue: 0.14)),
        ShapedCover(name: "Square audiobook", file: "square.png", title: "The Long Quiet", size: CGSize(width: 900, height: 900), paper: Color(red: 0.12, green: 0.25, blue: 0.42)),
        ShapedCover(name: "Wraparound scan", file: "wraparound.png", title: "The Maze", size: CGSize(width: 1100, height: 780), paper: Color(red: 0.1, green: 0.3, blue: 0.2)),
    ]

    var body: some View {
        ZStack {
            paper
            Circle().fill(LinearGradient(colors: [.orange, .red], startPoint: .bottom, endPoint: .top)).frame(width: 300, height: 300).offset(x: 130, y: -120)
        }
        .frame(width: size.width, height: size.height)
        // Overlays, so the title, laid out as wide as the cover is tall, can't stretch the frame past the edge.
        .overlay {
            Text(title.uppercased())
                .font(.system(size: 110, weight: .bold, design: .serif))
                .minimumScaleFactor(0.2)
                .lineLimit(1)
                .foregroundStyle(Color(red: 0.93, green: 0.73, blue: 0.3))
                .frame(width: size.height - 90)
                .rotationEffect(.degrees(-90))
                .fixedSize()
                .offset(x: -size.width / 2 + 120)
        }
        .overlay { Rectangle().strokeBorder(Color(red: 0.93, green: 0.73, blue: 0.3), lineWidth: 14) }
        .clipped()
    }
}

/// Colors: Cover (the book's own) beside My theme in a few app themes, with the Bookshelf on the
/// same theme at the bottom: the two should match.
private struct CoverThemeSheet: View {
    var body: some View {
        let ember = SnapshotEntry(date: Date(), snapshot: CoverSamples.ember)
        let neon = SnapshotEntry(date: Date(), snapshot: CoverSamples.neon)
        let themes: [(String, WidgetAppTheme?)] = [("Cover colors", nil), ("Night sky", .previewNightSky), ("Sunset", .previewSunset),
                                                   ("Meadow", .previewMeadow), ("Custom", .previewCustom),
                                                   ("Teal you picked", .previewTeal), ("Cream you picked", .previewCream)]
        HStack(alignment: .top, spacing: 30) {
            ForEach(themes, id: \.0) { name, theme in
                let entry = ember.with(backdrop: theme == nil ? .cover : .theme, theme: theme)
                let loud = neon.with(backdrop: theme == nil ? .cover : .theme, theme: theme)
                labelled(name) {
                    VStack(alignment: .leading, spacing: 24) {
                        CoverTile(entry: entry, family: .systemLarge, size: CoverPreviews.tall)
                        CoverTile(entry: loud, family: .systemLarge, size: CoverPreviews.tall)
                        CoverTile(entry: loud, family: .systemMedium, size: Sizes.large.medium)
                        CoverTile(entry: loud, family: .systemSmall, size: Sizes.large.small)
                        if theme != nil {
                            ShelfWidget(entry: SnapshotEntry(date: Date(), snapshot: Samples.shelves, backdrop: .theme, theme: theme), family: .systemMedium,
                                        size: Sizes.large.medium, setup: ShelfSetup(style: .themeAccent, background: .theme))
                        }
                    }
                }
            }
        }
        .padding(32)
        .background(previewBackdrop)
    }
}

private var previewBackdrop: some View {
    LinearGradient(colors: [Color(red: 0.16, green: 0.13, blue: 0.22), Color(red: 0.05, green: 0.06, blue: 0.1)],
                   startPoint: .topLeading, endPoint: .bottomTrailing)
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

/// Made-up cover art with a picture on it, so the previews show art filling the tile.
struct PaintedCover: View {
    let file: String
    let title: String
    let sky: [Color]
    let ground: Color

    static let all = [
        PaintedCover(file: "ember.png", title: "EMBER CROWN",
                     sky: [Color(red: 0.16, green: 0.06, blue: 0.11), Color(red: 0.72, green: 0.2, blue: 0.12), Color(red: 0.94, green: 0.54, blue: 0.16), Color(red: 1, green: 0.82, blue: 0.48)],
                     ground: Color(red: 0.13, green: 0.04, blue: 0.04)),
        PaintedCover(file: "lighthouse.png", title: "THE LONG QUIET",
                     sky: [Color(red: 0.08, green: 0.06, blue: 0.18), Color(red: 0.29, green: 0.23, blue: 0.54), Color(red: 0.6, green: 0.49, blue: 0.79)],
                     ground: Color(red: 0.1, green: 0.07, blue: 0.22)),
        // A loud neon cover, the hardest case for My theme's panel.
        PaintedCover(file: "neon.png", title: "NEON PARADE",
                     sky: [Color(red: 0.02, green: 0.05, blue: 0.02), Color(red: 0.25, green: 0.95, blue: 0.2), Color(red: 0.85, green: 1, blue: 0.3)],
                     ground: Color(red: 0.03, green: 0.2, blue: 0.05)),
        PaintedCover(file: "sea.png", title: "SALTWATER HYMNS",
                     sky: [Color(red: 0.07, green: 0.23, blue: 0.27), Color(red: 0.18, green: 0.49, blue: 0.52), Color(red: 0.91, green: 0.6, blue: 0.36)],
                     ground: Color(red: 0.04, green: 0.17, blue: 0.2)),
    ]

    var body: some View {
        ZStack {
            LinearGradient(colors: sky, startPoint: .top, endPoint: .bottom)
            Circle()
                .fill(RadialGradient(colors: [.white.opacity(0.75), .clear], center: .center, startRadius: 0, endRadius: 260))
                .frame(width: 520, height: 520)
                .offset(y: 120)
            // A tower on a ridge.
            Rectangle().fill(ground).frame(width: 54, height: 520).offset(y: 120)
            Rectangle().fill(ground).frame(width: 120, height: 18).offset(y: -40)
            Mountains().fill(ground.opacity(0.85)).frame(height: 360).frame(maxHeight: .infinity, alignment: .bottom)
            Mountains(shift: 0.3).fill(ground).frame(height: 260).frame(maxHeight: .infinity, alignment: .bottom)
            Text(title)
                .font(.system(size: 40, weight: .regular, design: .serif))
                .tracking(10)
                .foregroundStyle(.white.opacity(0.9))
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 70)
        }
    }
}

private struct Mountains: Shape {
    var shift = 0.0

    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        let peaks = 7
        for i in 0 ... peaks {
            let x = rect.minX + rect.width * CGFloat(i) / CGFloat(peaks)
            let high = (i + Int(shift * 10)) % 2 == 0
            p.addLine(to: CGPoint(x: x, y: rect.minY + rect.height * (high ? 0.15 : 0.5)))
        }
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

enum CoverSamples {
    private static func day(_ offset: Int) -> String {
        let start = Calendar.current.startOfDay(for: Date())
        return WidgetSnapshot.Streak.dayFormatter.string(from: Calendar.current.date(byAdding: .day, value: offset, to: start) ?? start)
    }

    private static let week: [WidgetSnapshot.Day] = [22, 30, 0, 18, 41, 9, 0].enumerated().map { i, pages in
        .init(date: day(i - 6), pages: pages, seconds: 0, percent: 0)
    }

    private static let rings = [
        WidgetSnapshot.Ring(key: "today", label: "Today", value: 14, target: 20, caption: "14 of 20 pages"),
    ]

    private static func chapters(_ titles: [String], audio: Int? = nil) -> [WidgetSnapshot.ChapterMark] {
        let step = 100 / Double(titles.count)
        return titles.enumerated().map { i, title in
            let start = Double(i) * step, end = Double(i + 1) * step
            return .init(title: title, start: start, end: end,
                         audioStart: audio.map { Int(start / 100 * Double($0)) }, audioEnd: audio.map { Int(end / 100 * Double($0)) })
        }
    }

    private static func snapshot(_ book: WidgetSnapshot.Book) -> WidgetSnapshot {
        var s = WidgetSnapshot(reading: [book], goal: nil, streak: .init(current: 4, atRisk: false, day: day(0), longest: 9), updatedAt: Date(), rings: rings)
        s.days = week
        return s
    }

    /// A paper book in a series, with a chapter list from its EPUB.
    static let ember = snapshot(.init(
        id: UUID(), bookId: UUID(), title: "Ember Crown", authors: ["R. Vale"], percent: 37.6,
        remaining: "6h 10m left", finishText: nil, coverFile: "ember.png", format: "physical", totalPages: 412, pageCount: 412,
        spineTint: "#C2401C", series: "Book 2 · The Ashfall Cycle",
        chapters: chapters(["Prologue", "The Salt Gate", "Cinders", "A Crown of Hours", "Night Market", "The Long Stair", "The Glass Road",
                            "Ashfall", "Kindling", "The Keep", "Embers", "Smoke", "The Crown", "Epilogue", "Afterword", "Notes", "Glossary", "Map", "Thanks", "About"])
    ))

    static func shaped(_ art: ShapedCover) -> WidgetSnapshot {
        snapshot(.init(
            id: UUID(), bookId: UUID(), title: art.title, authors: ["P. Brown"], percent: 12,
            remaining: "408 pages left", finishText: nil, coverFile: art.file, format: "physical", totalPages: 464, pageCount: 464,
            spineTint: "#8A6A2C", series: "Book 2 · Red Rising Saga"
        ))
    }

    /// A neon green cover (like The Butcher's Masquerade's).
    static let neon = snapshot(.init(
        id: UUID(), bookId: UUID(), title: "Neon Parade", authors: ["J. Kade"], percent: 74,
        remaining: "3h 20m left", finishText: nil, coverFile: "neon.png", format: "physical", totalPages: 700, pageCount: 700,
        spineTint: "#3FE23A", series: "Book 5 · The Crawl"
    ))

    /// No series, no chapter list: the author above, the page below.
    static let paper = snapshot(.init(
        id: UUID(), bookId: UUID(), title: "Saltwater Hymns", authors: ["Ada Okafor"], percent: 41,
        remaining: "200 pages left", finishText: nil, coverFile: "sea.png", format: "physical", totalPages: 380, spineTint: "#2F7C84"
    ))

    /// An audiobook with Audible's chapters, in minutes.
    static let listener = snapshot(.init(
        id: UUID(), bookId: UUID(), title: "The Long Quiet", authors: ["M. Hale"], percent: 64,
        remaining: "3h 55m left", finishText: nil, coverFile: "lighthouse.png", format: "audiobook", totalSeconds: 39600,
        spineTint: "#4B3A8A", series: "The Lamplighters",
        chapters: chapters((1 ... 28).map { "Chapter \($0)" }, audio: 39600)
    ))

    /// No cover picture and a long title.
    static let noArt = snapshot(.init(
        id: UUID(), bookId: UUID(), title: "The Butcher's Masquerade: Dungeon Crawler Carl Book 5", authors: ["Matt Dinniman"], percent: 72,
        remaining: "4h left", finishText: nil, coverFile: nil, format: "ebook", totalPages: 700,
        series: "Book 5 · Dungeon Crawler Carl",
        chapters: chapters((1 ... 60).map(String.init))
    ))
}

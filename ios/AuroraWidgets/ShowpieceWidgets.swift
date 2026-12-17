import AppIntents
import SwiftUI
import WidgetKit

// Widgets made to be looked at: the cover as a poster, the year as a bookshelf, and the
// aurora sky. Each still opens the book or the Stats page.

// MARK: - A. Cover poster

struct CoverPosterWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "CoverPoster", intent: SelectBookIntent.self, provider: ReadingProvider()) { entry in
            CoverPosterView(entry: entry)
                .containerBackground(for: .widget) { PosterBackground(book: entry.book) }
        }
        .configurationDisplayName("Cover poster")
        .description("Your book's cover, with a ribbon bookmark that grows as you read.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .contentMarginsDisabled()
    }
}

/// The cover filling the widget (blurred and widened on medium, with the sharp cover on the side).
struct PosterBackground: View {
    let book: WidgetSnapshot.Book?
    @Environment(\.widgetFamily) private var family
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { geo in
            content(maxPixels: WidgetStore.coverPixels(filling: geo.size, scale: scale))
                .frame(width: geo.size.width, height: geo.size.height)
                .clipped()
        }
    }

    private func content(maxPixels: Int) -> some View {
        ZStack {
            WidgetTheme.bg
            if let book {
                if let image = WidgetStore.coverImage(book.coverFile, maxPixels: maxPixels) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .blur(radius: family == .systemMedium ? 18 : 0)
                        .opacity(family == .systemMedium ? 0.75 : 1)
                } else {
                    LinearGradient(colors: [book.tintColor, book.tintColor.opacity(0.35), WidgetTheme.bg], startPoint: .topLeading, endPoint: .bottomTrailing)
                }
            }
        }
    }
}

/// A silk ribbon bookmark hanging from the top edge, notched at the end.
struct Ribbon: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY - rect.width * 0.7))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.closeSubpath()
        return p
    }
}

struct CoverPosterView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if let book = entry.book {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        if family == .systemMedium {
                            HStack {
                                Spacer()
                                WidgetCover(book: book, width: 88)
                                    .padding(.trailing, 18)
                            }
                            .frame(maxHeight: .infinity)
                        }
                        // The ribbon: a quarter of the height at the start, the whole height at the end.
                        Ribbon()
                            .fill(LinearGradient(colors: [Color(red: 0.85, green: 0.39, blue: 0.35), Color(red: 0.62, green: 0.22, blue: 0.22)], startPoint: .top, endPoint: .bottom))
                            .frame(width: family == .systemSmall ? 15 : 18,
                                   height: geo.size.height * (0.18 + 0.72 * min(max(book.percent, 0), 100) / 100))
                            .shadow(color: .black.opacity(0.45), radius: 3, y: 2)
                            .padding(.leading, family == .systemSmall ? 18 : 24)
                            .widgetAccentable()
                        VStack(alignment: .leading, spacing: 2) {
                            Spacer()
                            Text(book.title)
                                .font(WidgetTheme.display(family == .systemSmall ? 16 : 21))
                                .lineLimit(2)
                                .minimumScaleFactor(0.85)
                            Text(caption(book))
                                .font(.system(size: 11))
                                .foregroundStyle(WidgetTheme.inkMuted)
                                .lineLimit(1)
                        }
                        .padding(family == .systemSmall ? 14 : 18)
                        .frame(maxWidth: family == .systemMedium ? geo.size.width * 0.62 : .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                        .background(alignment: .bottom) {
                            LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom)
                                .frame(height: geo.size.height * 0.55)
                                .frame(width: geo.size.width)
                                .offset(x: family == .systemMedium ? geo.size.width * 0.19 : 0)
                        }
                    }
                }
            } else {
                SetupNote(text: entry.isSetUp ? "Nothing on the go. Start a book in Book Worms." : "Open Book Worms to see your book here.")
                    .padding()
            }
        }
        .foregroundStyle(WidgetTheme.ink)
        .widgetURL(entry.book.map { AuroraLink.book($0.bookId) } ?? AuroraLink.home)
    }

    private func caption(_ book: WidgetSnapshot.Book) -> String {
        if family == .systemSmall { return book.percentText }
        return [book.authorLine.isEmpty ? nil : book.authorLine, book.percentText].compactMap { $0 }.joined(separator: " · ")
    }
}

// MARK: - B. The year as a bookshelf

struct YearShelfWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "YearShelf", intent: ShelfStyleIntent.self, provider: ShelfProvider()) { shelf in
            YearShelfView(entry: shelf.entry, style: shelf.style)
                .containerBackground(for: .widget) {
                    YearShelfBackground(style: shelf.style, book: shelf.entry.snapshot?.reading.first, theme: shelf.entry.theme)
                }
        }
        .configurationDisplayName("Year bookshelf")
        .description("Every book you finish this year adds a spine in its cover's color, with its title down the side.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

/// How the bookshelf looks. Cozy, the wooden shelf, is what every bookshelf widget had before
/// there was a choice, so widgets already on a Home Screen keep it. The glass shelves differ only
/// in what's behind them (see `WidgetBackdrop`); `glass` (cover color) keeps its old raw value so
/// a shelf already set to Glass stays as it was.
enum ShelfStyle: String, AppEnum {
    case cozy, glassClear, glassNight, glassSoft, glass, glassTheme

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Style"
    static var caseDisplayRepresentations: [ShelfStyle: DisplayRepresentation] = [
        .cozy: "Cozy: a wooden shelf",
        .glassClear: "Glass, clear: neutral smoked glass",
        .glassNight: "Glass, night: dark with an aurora glow",
        .glassSoft: "Glass, soft cover: your book's art, muted",
        .glass: "Glass, cover color: your book's art",
        .glassTheme: "Glass, my theme: your app's colors",
    ]

    /// Every style but the wooden shelf: glass spines on a frosted ledge.
    var isGlass: Bool { self != .cozy }
}

struct ShelfStyleIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Bookshelf style"
    static var description = IntentDescription("A wooden shelf, or a glass one: clear, night, over the cover of the book you're reading, or in your app theme's colors.")

    @Parameter(title: "Style", default: .cozy)
    var style: ShelfStyle
}

struct ShelfEntry: TimelineEntry {
    let entry: SnapshotEntry
    let style: ShelfStyle
    var date: Date { entry.date }
}

/// The same timeline as the other snapshot widgets, with the chosen style.
struct ShelfProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> ShelfEntry {
        ShelfEntry(entry: SnapshotEntry(date: Date(), snapshot: .sample), style: .cozy)
    }

    func snapshot(for configuration: ShelfStyleIntent, in context: Context) async -> ShelfEntry {
        let snapshot = WidgetStore.read()
        let useSample = context.isPreview && (snapshot?.reading.isEmpty ?? true)
        let themed = configuration.style == .glassTheme
        return ShelfEntry(entry: SnapshotEntry(date: Date(), snapshot: useSample ? .sample : snapshot, backdrop: themed ? .theme : .cover,
                                               theme: themed ? WidgetStore.readTheme() : nil),
                          style: configuration.style)
    }

    func timeline(for configuration: ShelfStyleIntent, in context: Context) async -> Timeline<ShelfEntry> {
        // "My theme" reads your app theme with the snapshot (the shelf draws no other background).
        let timeline = WidgetTimes.timeline(backdrop: configuration.style == .glassTheme ? .theme : .cover)
        return Timeline(entries: timeline.entries.map { ShelfEntry(entry: $0, style: configuration.style) }, policy: timeline.policy)
    }
}

struct YearShelfBackground: View {
    var style: ShelfStyle = .cozy
    /// The book you're reading: its cover goes behind the glass shelf.
    var book: WidgetSnapshot.Book?
    /// Your app theme, for Glass, my theme.
    var theme: WidgetAppTheme?

    var body: some View {
        switch style {
        case .glassTheme:
            // Your theme's colors; theme "Book cover" gets the cover glass, and no theme (or one
            // without a backdrop) the app's own night glow, as the other widgets' My theme.
            switch theme?.backdrop {
            case .wash: ThemeWashBackground(colors: theme?.wash ?? [])
            case .cover: YearShelfBackground(style: .glass, book: book)
            case .glow, nil: AuroraNightBackground()
            }
        case .cozy:
            LinearGradient(colors: [Color(red: 0.11, green: 0.08, blue: 0.07), Color(red: 0.07, green: 0.05, blue: 0.04)], startPoint: .top, endPoint: .bottom)
        case .glassClear:
            ClearGlassBackground()
        case .glassNight:
            AuroraNightBackground()
        case .glass, .glassSoft:
            ZStack {
                // The cover, blurred and a little enlarged so the blur's soft edge stays off the tile.
                // Soft cover keeps its light and shape but takes out most of its colour.
                CoverArtBackground(book: book)
                    .blur(radius: 22)
                    .saturation(style == .glassSoft ? 0.22 : 1.1)
                    .scaleEffect(1.25)
                // Darker at the top for the heading and at the foot under the lowest shelf.
                LinearGradient(stops: [.init(color: .black.opacity(0.55), location: 0), .init(color: .black.opacity(0.25), location: 0.5),
                                       .init(color: .black.opacity(0.55), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

struct YearShelfView: View {
    let entry: SnapshotEntry
    /// Set to draw a size outside a widget (the preview renderer); nil follows the widget.
    var size: WidgetFamily?
    var style: ShelfStyle = .cozy
    @Environment(\.widgetFamily) private var widgetFamily

    private var family: WidgetFamily { size ?? widgetFamily }
    private var rows: Int { family == .systemLarge ? 3 : 1 }
    private let perRow = 16

    var body: some View {
        let finished = entry.snapshot?.finished ?? []
        // The shelf counts books: a pages or hours goal has no number of spines to aim for.
        let goal = entry.snapshot?.goal.flatMap { $0.countsBooks ? $0 : nil }
        let items = shelfItems
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("\(String(entry.snapshot?.goal?.year ?? Calendar.current.component(.year, from: entry.date))) shelf")
                    .font(WidgetTheme.display(17))
                Spacer()
                count(goal.map { "\(finished.count) of \($0.target)" } ?? "\(finished.count) finished")
            }
            ForEach(0 ..< rows, id: \.self) { row in
                let slice = Array(items.dropFirst(row * perRow).prefix(perRow))
                VStack(spacing: 0) {
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(Array(slice.enumerated()), id: \.offset) { _, item in
                            item.view(style)
                        }
                        Spacer(minLength: 0)
                    }
                    // A full row of wide spines on the narrowest phones runs off the right end of
                    // the shelf, never off both ends. The zero minimum keeps the row at the shelf's
                    // width, so a wide row can't push the heading and the other shelves sideways.
                    .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    if style.isGlass { GlassLedge() } else { Plank() }
                }
            }
        }
        .foregroundStyle(WidgetTheme.ink)
        .environment(\.widgetPalette, entry.palette)
        // Your books live in Library, so the shelf opens it.
        .widgetURL(AuroraLink.library)
    }

    /// The count at the right of the heading; on glass, in a frosted capsule drawn around it, so
    /// the heading (and the spines' room below it) stays the same height as on the cozy shelf.
    @ViewBuilder private func count(_ text: String) -> some View {
        let label = Text(text).font(.system(size: 11, weight: .semibold))
        if !style.isGlass {
            label.foregroundStyle(WidgetTheme.inkMuted)
        } else {
            label
                .padding(.trailing, 2)
                .background {
                    Capsule()
                        .fill(.white.opacity(0.14))
                        .overlay(Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                        .padding(.horizontal, -8)
                        .padding(.vertical, -3)
                }
                .padding(.trailing, 6)
        }
    }

    /// Spines, then the book you're reading (leaning), then outlines for the rest of the goal.
    private var shelfItems: [ShelfItem] {
        let finished = entry.snapshot?.finished ?? []
        let capacity = rows * perRow
        let shown = Array(finished.suffix(capacity - 1))
        let booksGoal = entry.snapshot?.goal.flatMap { $0.countsBooks ? $0.target : nil } ?? 0
        let left = max(0, booksGoal - finished.count)
        var items: [ShelfItem] = shown.enumerated().map { .spine($0.offset, $0.element) }
        if let current = entry.snapshot?.reading.first {
            // Outlines only follow it on the same shelf when it isn't the last book of its row.
            let outlines = min(left, max(0, capacity - items.count - 1))
            items.append(.reading(current, gap: outlines > 0 && (items.count + 1) % perRow != 0))
        }
        items += Array(repeating: .empty, count: min(left, max(0, capacity - items.count)))
        return items
    }
}

private enum ShelfItem {
    case spine(Int, WidgetSnapshot.Spine)
    /// The book being read; `gap` leaves room for its lean when outlines stand after it.
    case reading(WidgetSnapshot.Book, gap: Bool)
    case empty

    /// The spine's colour on the shelf: the cover's main colour (else the stable hue the
    /// placeholder cover uses), toned so it neither sinks into the shadow nor glares.
    static func colour(_ hex: String?, title: String) -> SpineColour.RGB {
        SpineColour.shelf(SpineColour.RGB(hex: hex) ?? SpineColour.RGB(h: WidgetCover.hue(for: title), s: 0.45, b: 0.5))
    }

    @ViewBuilder func view(_ style: ShelfStyle) -> some View {
        switch self {
        case .spine(let index, let spine):
            let seed = Int(WidgetCover.hue(for: spine.title) * 360) % 7 + index
            let colour = ShelfItem.colour(spine.tint, title: spine.title)
            ShelfItem.cloth(colour, style: style)
                .widgetAccentable()
                // The title goes on after the accent, so a tinted Home Screen keeps it readable.
                .overlay { SpineTitle(title: spine.title, spine: colour) }
                .frame(width: CGFloat(12 + seed % 5), height: nil)
                .frame(maxHeight: .infinity, alignment: .bottom)
                .padding(.top, CGFloat(seed % 4) * 4)
                .accessibilityElement()
                .accessibilityLabel(spine.title)
        case .reading(let book, let gap):
            let colour = ShelfItem.colour(book.spineTint ?? book.tint, title: book.title)
            ShelfItem.cloth(colour, style: style, reading: true)
                .overlay { SpineTitle(title: book.title, spine: colour) }
                .overlay(alignment: .top) {
                    Rectangle().fill(Color(red: 0.85, green: 0.39, blue: 0.35)).frame(width: 4, height: 14).offset(y: -5)
                }
                .frame(width: 15)
                // Full height: the book you're reading gets the longest spine, so its title fits.
                .rotationEffect(.degrees(10), anchor: .bottomLeading)
                .padding(.leading, 6)
                // Room for the lean, and drawn over the outlines after it, so nothing crosses its title.
                .padding(.trailing, gap ? 10 : 0)
                .zIndex(1)
                .accessibilityElement()
                .accessibilityLabel("Reading now: \(book.title)")
        case .empty:
            RoundedRectangle(cornerRadius: 2)
                .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                .foregroundStyle(WidgetTheme.ink.opacity(0.25))
                .frame(width: 13)
                .padding(.top, 18)
        }
    }

    /// A spine without its title. Cozy: flat cloth with a shadowed edge and a band near the top.
    /// Glass: rounder, with light catching its left edge and a soft shadow on the ledge.
    @ViewBuilder static func cloth(_ colour: SpineColour.RGB, style: ShelfStyle, reading: Bool = false) -> some View {
        if !style.isGlass {
            if reading {
                RoundedRectangle(cornerRadius: 2).fill(Color(colour))
            } else {
                RoundedRectangle(cornerRadius: 2)
                    .fill(Color(colour))
                    .overlay(alignment: .trailing) { Rectangle().fill(.black.opacity(0.25)).frame(width: 2) }
                    .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.18)).frame(height: 1.5).padding(.top, 8) }
            }
        } else {
            let shape = UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 1.5, bottomTrailingRadius: 1.5, topTrailingRadius: 3)
            shape
                .fill(Color(colour))
                .overlay {
                    shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.2), location: 0), .init(color: .clear, location: 0.3),
                                                      .init(color: .black.opacity(0.28), location: 1)],
                                              startPoint: .leading, endPoint: .trailing))
                }
                .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1.5)
        }
    }
}

/// A book's title printed down its spine, top to bottom, in small serif lettering like a real
/// spine, in a soft tone of the spine's own colour (see `SpineColour.lettering`) so it looks
/// stamped into the cloth. A title too long for its spine is set smaller first, the way a long
/// title is on a real book, then loses words from the end ("Tress of the Emerald"), and is cut
/// only when not even its first word fits.
private struct SpineTitle: View {
    let title: String
    /// The spine's colour as drawn on the shelf.
    let spine: SpineColour.RGB

    /// The lettering sizes tried for each form of the title, as a share of the spine's own size.
    static let steps: [CGFloat] = [1, 0.88, 0.78]
    /// The smallest lettering on any spine (a 7pt spine at its last step). A wide spine, like the
    /// book you're reading, starts bigger, so it goes down to this too before losing words.
    static let smallest: CGFloat = 7 * 0.78
    /// Two lines go on a spine only if this size fits twice across it; smaller isn't readable.
    static let smallestTwoLine: CGFloat = 5.3

    private var ink: Color { Color(SpineColour.lettering(on: spine)) }

    /// What to try, best first: each whole form of the title on one line, from the spine's own
    /// size down to the smallest; then the whole title on two lines across a spine wide enough
    /// ("Butcher's / Masquerade"), as real spines do; only then forms that lose words.
    static func choices(forms: [String], size: CGFloat, thickness: CGFloat) -> [(text: String, size: CGFloat)] {
        guard let full = forms.first else { return [] }
        // The whole title, and the whole title without its "The" (a suffix of it); the rest lose words.
        let whole = forms.prefix { full.hasSuffix($0) }
        let shorter = forms.dropFirst(whole.count)
        let cut = shorter.filter(WidgetSnapshot.endsOnPossessive)
        let trimmed = shorter.filter { !WidgetSnapshot.endsOnPossessive($0) }
        var sizes = steps.map { size * $0 }
        if let last = sizes.last, last > smallest + 0.1 { sizes.append(smallest) }
        func oneLine(_ list: [String]) -> [(text: String, size: CGFloat)] {
            list.flatMap { form in sizes.map { (text: form, size: $0) } }
        }
        // Two lines of lettering, about 1.2 times its size each, across the spine.
        let twoLineSize = min(size * steps[1], (thickness - 2) / 2.4)
        let twoLines: [(text: String, size: CGFloat)] = twoLineSize >= smallestTwoLine
            ? whole.compactMap { form in WidgetSnapshot.twoLines(form).map { (text: $0, size: twoLineSize) } }
            : []
        return oneLine(Array(whole)) + twoLines + oneLine(Array(trimmed)) + oneLine(Array(cut))
    }

    var body: some View {
        let forms = WidgetSnapshot.spineTitles(title)
        GeometryReader { geo in
            let size = min(8, max(7, geo.size.width * 0.56))
            // One flat list: ViewThatFits needs every choice to have its own id.
            let choices = Self.choices(forms: forms, size: size, thickness: geo.size.width)
            // Laid out sideways at the spine's length, then turned; it starts under the top band.
            ViewThatFits(in: .horizontal) {
                ForEach(Array(choices.enumerated()), id: \.offset) { _, choice in
                    Text(choice.text).font(Self.font(choice.size)).lineSpacing(-1).fixedSize()
                }
                Text(forms.last ?? title).font(Self.font(Self.smallest)).lineLimit(1)
            }
            .foregroundStyle(ink)
            .multilineTextAlignment(.leading)
            // 11pt clear at the top (under the highlight band) and 3pt at the foot, so a long title
            // gets as much of the spine as it can.
            .frame(width: max(0, geo.size.height - 14), alignment: .leading)
            .rotationEffect(.degrees(90))
            .frame(width: geo.size.width, height: geo.size.height)
            .offset(x: -0.5, y: 4)
        }
        .accessibilityHidden(true)
    }

    private static func font(_ size: CGFloat) -> Font {
        .system(size: size, weight: .semibold, design: .serif)
    }
}

/// The glass shelf's ledge: a frosted strip, lit along its top edge. As tall as the plank.
private struct GlassLedge: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(LinearGradient(colors: [.white.opacity(0.34), .white.opacity(0.1)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.55)).frame(height: 0.5).padding(.horizontal, 2) }
            .frame(height: 6)
            .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
    }
}

private struct Plank: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(LinearGradient(colors: [Color(red: 0.42, green: 0.29, blue: 0.2), Color(red: 0.24, green: 0.16, blue: 0.11)], startPoint: .top, endPoint: .bottom))
            .frame(height: 6)
            .shadow(color: .black.opacity(0.6), radius: 4, y: 3)
    }
}

// MARK: - D. Aurora sky

struct AuroraSkyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AuroraSky", provider: SnapshotProvider()) { entry in
            AuroraSkyView(entry: entry)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [Color(red: 0.02, green: 0.03, blue: 0.06), Color(red: 0.05, green: 0.08, blue: 0.14)], startPoint: .top, endPoint: .bottom)
                }
        }
        .configurationDisplayName("Aurora sky")
        .description("The lights grow brighter the more you read today. Every book you finish this year is a star.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}

struct AuroraSkyView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let today = entry.rings.first { $0.key == "today" }
        let glow = 0.18 + 0.82 * (today?.fraction ?? 0)
        let booksDone = entry.snapshot?.goal.flatMap { $0.countsBooks ? $0.finished : nil }
        let stars = min(entry.snapshot?.finished?.count ?? booksDone ?? 0, 80)
        GeometryReader { geo in
            ZStack(alignment: .bottomLeading) {
                ForEach(0 ..< stars, id: \.self) { i in
                    let p = Self.starPosition(i, in: geo.size)
                    Circle()
                        .fill(.white)
                        .frame(width: i % 4 == 0 ? 3 : 2, height: i % 4 == 0 ? 3 : 2)
                        .opacity(0.55 + Double(i % 3) * 0.15)
                        .position(p)
                }
                ZStack {
                    Ellipse().fill(Color(red: 0.37, green: 0.83, blue: 0.54))
                        .frame(width: geo.size.width * 0.9, height: geo.size.height * 0.38)
                        .offset(x: -geo.size.width * 0.18, y: -geo.size.height * 0.08)
                        .rotationEffect(.degrees(-8))
                    Ellipse().fill(Color(red: 0.48, green: 0.37, blue: 0.65))
                        .frame(width: geo.size.width * 0.8, height: geo.size.height * 0.34)
                        .offset(x: geo.size.width * 0.2, y: -geo.size.height * 0.14)
                        .rotationEffect(.degrees(6))
                    Ellipse().fill(WidgetTheme.auroraColors[0])
                        .frame(width: geo.size.width * 0.5, height: geo.size.height * 0.22)
                        .offset(x: geo.size.width * 0.32, y: geo.size.height * 0.02)
                }
                .blur(radius: 22)
                .opacity(glow)
                .frame(width: geo.size.width, height: geo.size.height)
                .widgetAccentable()
                LinearGradient(colors: [.clear, Color(red: 0.02, green: 0.03, blue: 0.06).opacity(0.9)], startPoint: .top, endPoint: .bottom)
                    .frame(height: geo.size.height * 0.4)
                VStack(alignment: .leading, spacing: 1) {
                    Text(family == .systemSmall ? "Tonight" : "Tonight's aurora")
                        .font(.system(size: 12, weight: .semibold))
                    Text(caption(today: today, stars: stars))
                        .font(.system(size: 11))
                        .foregroundStyle(WidgetTheme.inkMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .padding(14)
            }
        }
        .foregroundStyle(WidgetTheme.ink)
        .widgetURL(AuroraLink.stats)
        .accessibilityElement(children: .combine)
    }

    private func caption(today: WidgetSnapshot.Ring?, stars: Int) -> String {
        let pages = today.map { "\($0.value) of \($0.target) pages" } ?? "Read to light it up"
        let books = "\(stars) \(stars == 1 ? "book" : "books") this year"
        return family == .systemSmall ? pages : "\(pages) · \(books)"
    }

    /// Stable, spread-out star positions in the upper part of the sky.
    static func starPosition(_ i: Int, in size: CGSize) -> CGPoint {
        var x = UInt64(i &+ 1) &* 2_654_435_761
        x ^= x >> 13
        let fx = Double(x % 1000) / 1000
        let fy = Double((x / 1000) % 1000) / 1000
        return CGPoint(x: 6 + fx * (size.width - 12), y: 6 + fy * (size.height * 0.62))
    }
}

#Preview("Poster small", as: .systemSmall) {
    CoverPosterWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Shelf large", as: .systemLarge) {
    YearShelfWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Aurora medium", as: .systemMedium) {
    AuroraSkyWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

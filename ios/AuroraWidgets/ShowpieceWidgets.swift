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

// MARK: - B. A bookshelf: the year's books, or any other shelf (settings in ShelfWidgetSettings)

struct YearShelfWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "YearShelf", intent: ShelfStyleIntent.self, provider: ShelfProvider()) { shelf in
            YearShelfView(entry: shelf.entry, setup: shelf.setup)
                .containerBackground(for: .widget) {
                    YearShelfBackground(background: shelf.setup.backdrop, deepens: shelf.setup.deepens, book: shelf.entry.snapshot?.reading.first, theme: shelf.entry.theme)
                }
        }
        .configurationDisplayName("Bookshelf")
        .description("The books you finish this year, or any shelf you pick, as spines or covers. Hold the widget and tap Edit Widget to choose the books, their order, the shelf and the background.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct YearShelfBackground: View {
    /// See `ShelfSetup.backdrop`.
    var background = ShelfStyle.cozy.background
    /// See `ShelfSetup.deepens`.
    var deepens = false
    /// The book you're reading, for Your book's cover.
    var book: WidgetSnapshot.Book?
    /// Your app theme, for the backgrounds that use it.
    var theme: WidgetAppTheme?

    var body: some View {
        switch background {
        case .theme:
            // Your theme's colors; theme "Book cover" gets the cover, and no theme (or one
            // without a backdrop) the app's own night glow, as the other widgets' My theme.
            switch theme?.backdrop {
            case .wash: ThemeWashBackground(colors: theme?.wash ?? [])
            case .cover: YearShelfBackground(background: .cover, deepens: deepens, book: book)
            case .glow, nil: AuroraNightBackground()
            }
        case .smoked:
            ClearGlassBackground()
        case .night:
            AuroraNightBackground()
        case .cover, .softCover:
            ZStack {
                // The cover, blurred and a little enlarged so the blur's soft edge stays off the tile.
                // Soft cover keeps its light and shape but takes out most of its colour.
                CoverArtBackground(book: book)
                    .blur(radius: 22)
                    .saturation(background == .softCover ? 0.22 : 1.1)
                    .scaleEffect(1.25)
                // Darker at the top for the heading and at the foot under the lowest shelf.
                LinearGradient(stops: deepens
                                   ? [.init(color: .black.opacity(0.7), location: 0), .init(color: .black.opacity(0.7), location: 0.22),
                                      .init(color: .black.opacity(0.3), location: 0.5), .init(color: .black.opacity(0.55), location: 1)]
                                   : [.init(color: .black.opacity(0.55), location: 0), .init(color: .black.opacity(0.25), location: 0.5),
                                      .init(color: .black.opacity(0.55), location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
        default:
            // A plain color, or walnut's brown.
            if let wall = background.wall(theme) {
                LinearGradient(colors: [Color(hex: wall.top) ?? .clear, Color(hex: wall.bottom) ?? .clear], startPoint: .top, endPoint: .bottom)
            } else {
                LinearGradient(colors: [Color(red: 0.11, green: 0.08, blue: 0.07), Color(red: 0.07, green: 0.05, blue: 0.04)], startPoint: .top, endPoint: .bottom)
            }
        }
    }
}

struct YearShelfView: View {
    let entry: SnapshotEntry
    /// Set to draw a size outside a widget (the preview renderer); nil follows the widget.
    var size: WidgetFamily?
    var setup = ShelfSetup()
    @Environment(\.widgetFamily) private var widgetFamily

    private var family: WidgetFamily { size ?? widgetFamily }
    private var style: ShelfStyle { setup.style }
    private var backdrop: ShelfBackground { setup.backdrop }
    private var wall: ShelfWall? { backdrop.wall(entry.theme) }
    private var ink: Color { wall.flatMap { Color(hex: $0.ink) } ?? WidgetTheme.ink }
    private var inkMuted: Color { wall.flatMap { Color(hex: $0.inkMuted) } ?? WidgetTheme.inkMuted }
    private var onLight: Bool { wall?.isLight == true }
    private var rows: Int { family == .systemLarge ? 3 : 1 }
    private var showsHeader: Bool { setup.showsTitle || setup.showsCount }
    /// Between two shelves, and the height of the board under each.
    private static let shelfGap: CGFloat = 6
    fileprivate static let boardHeight: CGFloat = 6

    var body: some View {
        Group {
            if let shelf = entry.snapshot?.contents(of: setup.shelf, year: Calendar.current.component(.year, from: entry.date)) {
                bookcase(shelf)
            } else {
                SetupNote(text: entry.snapshot?.shelves == nil ? "Open Book Worms to fill this shelf."
                    : "This shelf isn't in your Library anymore. Hold the widget and tap Edit Widget to pick another.", ink: inkMuted)
            }
        }
        .foregroundStyle(ink)
        .environment(\.widgetPalette, onLight ? entry.palette : entry.palette.onNight)
        // Your books live in Library, so the shelf opens it.
        .widgetURL(AuroraLink.library)
    }

    private func bookcase(_ shelf: WidgetSnapshot.ShelfContents) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if showsHeader {
                HStack(alignment: .firstTextBaseline) {
                    if setup.showsTitle {
                        Text(setup.title ?? shelf.title)
                            .font(WidgetTheme.display(17))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    Spacer()
                    if setup.showsCount { count(shelf.count).layoutPriority(1) }
                }
            }
            GeometryReader { geo in
                let height = max(0, (geo.size.height - Self.shelfGap * CGFloat(rows - 1)) / CGFloat(rows) - Self.boardHeight)
                let cover = WidgetCovers.fit(row: geo.size.width, height: height)
                let stood = stand(shelf, width: geo.size.width, cover: cover)
                VStack(spacing: Self.shelfGap) {
                    ForEach(0 ..< rows, id: \.self) { row in
                        VStack(spacing: 0) {
                            HStack(alignment: .bottom, spacing: setup.faces == .covers ? cover.gap : WidgetSpines.gap) {
                                ForEach(Array(stood[row].enumerated()), id: \.offset) { i, slot in
                                    if setup.faces == .covers {
                                        self.cover(slot, on: shelf, width: cover.width)
                                    } else {
                                        spine(slot, on: shelf, height: height, beforeOutline: i + 1 < stood[row].count)
                                    }
                                }
                            }
                            .frame(width: geo.size.width, height: height, alignment: .bottomLeading)
                            board
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder private var board: some View {
        if style.isGlass {
            GlassLedge(onLight: onLight)
        } else if style == .plain {
            Color.clear.frame(height: Self.boardHeight)
        } else {
            Plank(board: style.board(entry.theme), onLight: onLight)
        }
    }

    /// The count at the right of the heading; on glass, in a frosted capsule drawn around it, so
    /// the heading (and the spines' room below it) stays the same height as on the cozy shelf.
    @ViewBuilder private func count(_ text: String) -> some View {
        let label = Text(text).font(.system(size: 11, weight: .semibold)).lineLimit(1)
        let pill = wall?.pill ?? (isBlack: false, opacity: 0.14)
        if !style.isGlass {
            label.foregroundStyle(backdrop.showsArt ? ink : inkMuted)
        } else {
            label
                .padding(.trailing, 2)
                .background {
                    Capsule()
                        .fill((pill.isBlack ? Color.black : Color.white).opacity(pill.opacity))
                        .overlay(Capsule().strokeBorder(onLight ? Color.black.opacity(0.12) : Color.white.opacity(0.22), lineWidth: 0.5))
                        .padding(.horizontal, -8)
                        .padding(.vertical, -3)
                }
                .padding(.trailing, 6)
        }
    }

    /// The shelf's books in the chosen order, the book you're reading (leaning), then outlines for
    /// the rest of the goal.
    private func stand(_ shelf: WidgetSnapshot.ShelfContents, width: CGFloat, cover: (width: Double, gap: Double)) -> [[WidgetSpines.Slot]] {
        let reading = shelf.showsReading ? entry.snapshot?.reading.first : nil
        let order = setup.order.arranged(shelf.books)
        let empties = setup.showsOutlines ? shelf.empties : 0
        if setup.faces == .covers {
            return WidgetSpines.shelves(books: shelf.books.map { _ in cover.width }, order: order, keepsLast: shelf.keepsLast,
                                        reading: reading.map { _ in cover.width }, empties: empties, rows: rows, width: width,
                                        gap: cover.gap, empty: cover.width)
        }
        return WidgetSpines.shelves(
            books: shelf.books.map { WidgetSpines.thickness(pages: $0.pages) }, order: order, keepsLast: shelf.keepsLast,
            // With the space before it and what its top leans over.
            reading: reading.map {
                let thickness = WidgetSpines.thickness(pages: $0.pageCount)
                return thickness + WidgetSpines.leanBefore + WidgetSpines.leanAfter(thickness: thickness)
            },
            empties: empties, rows: rows, width: width
        )
    }

    /// The ribbon in the book being read.
    private var ribbon: some View {
        Rectangle().fill(Color(red: 0.85, green: 0.39, blue: 0.35))
    }

    @ViewBuilder private func cover(_ slot: WidgetSpines.Slot, on shelf: WidgetSnapshot.ShelfContents, width: CGFloat) -> some View {
        switch slot {
        case .book(let i):
            let book = shelf.books[i]
            ShelfCover(title: book.title, coverFile: book.coverFile, palette: WidgetSpines.palette(book.palette, tint: book.tint, title: book.title),
                       width: width, isGlass: style.isGlass)
                .accessibilityElement()
                .accessibilityLabel(book.title)
        case .reading:
            if let book = entry.snapshot?.reading.first {
                ShelfCover(title: book.title, coverFile: book.coverFile,
                           palette: WidgetSpines.palette(book.spinePalette, tint: book.spineTint ?? book.tint, title: book.title),
                           width: width, isGlass: style.isGlass)
                    .overlay(alignment: .topTrailing) {
                        // Standing out of the top like a real one, and near the edge, so it
                        // hides as little of the art as it can.
                        ribbon.frame(width: 5, height: width * 0.32).offset(y: -5).padding(.trailing, width * 0.08)
                    }
                    .accessibilityElement()
                    .accessibilityLabel("Reading now: \(book.title)")
            }
        case .empty:
            outline.frame(width: width, height: width * 1.5)
        }
    }

    private var outline: some View {
        RoundedRectangle(cornerRadius: 2)
            .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            .foregroundStyle(ink.opacity(onLight ? 0.36 : 0.25))
    }

    @ViewBuilder private func spine(_ slot: WidgetSpines.Slot, on contents: WidgetSnapshot.ShelfContents, height shelf: CGFloat, beforeOutline: Bool) -> some View {
        switch slot {
        case .book(let i):
            let book = contents.books[i]
            WidgetSpine(title: book.title, author: book.author, pages: book.pages, genre: book.genre,
                        palette: WidgetSpines.palette(book.palette, tint: book.tint, title: book.title),
                        style: style, shelf: shelf, height: shelf * Spines.height(title: book.title))
                .accessibilityElement()
                .accessibilityLabel(book.title)
        case .reading:
            if let book = entry.snapshot?.reading.first {
                let thickness = WidgetSpines.thickness(pages: book.pageCount)
                // The longest spine, so its title fits; a little under full height, as leaning lifts its
                // top and the ribbon must stay clear of the count.
                WidgetSpine(title: book.title, author: book.authors.first, pages: book.pageCount, genre: book.genre,
                            palette: WidgetSpines.palette(book.spinePalette, tint: book.spineTint ?? book.tint, title: book.title),
                            style: style, shelf: shelf, height: max(0, shelf - 4))
                    .overlay(alignment: .top) { ribbon.frame(width: 4, height: 14).offset(y: -5) }
                    // Leaning on its right corner, which stays on the board (glass shows anything below it).
                    .rotationEffect(.degrees(WidgetSpines.lean(thickness: thickness)), anchor: .bottomTrailing)
                    .padding(.leading, WidgetSpines.leanBefore)
                    // Room for the lean, and drawn over the outlines after it, so nothing crosses its title.
                    .padding(.trailing, beforeOutline ? WidgetSpines.leanAfter(thickness: thickness) : 0)
                    .zIndex(1)
                    .accessibilityElement()
                    .accessibilityLabel("Reading now: \(book.title)")
            }
        case .empty:
            outline.frame(width: WidgetSpines.emptyWidth, height: max(0, shelf - 18))
        }
    }
}

/// One book standing face out: its cover, or its title on its spine's color until the cover has
/// been saved (or when it has none).
private struct ShelfCover: View {
    let title: String
    let coverFile: String?
    let palette: Spines.Palette
    let width: CGFloat
    let isGlass: Bool
    @Environment(\.displayScale) private var scale

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        Group {
            if let image = WidgetStore.coverImage(coverFile, maxPixels: Int(width * 1.5 * max(2, scale))) {
                CoverImage(image: image)
            } else {
                Text(Spines.text(title))
                    .font(WidgetTheme.display(max(7, width / 7)))
                    .foregroundStyle(Color(hex: palette.ink) ?? .white)
                    .lineLimit(5)
                    .minimumScaleFactor(0.7)
                    .padding(width / 10)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .background(Color(hex: palette.base) ?? .gray)
            }
        }
        .frame(width: width, height: width * 1.5)
        .clipShape(shape)
        .overlay { shape.strokeBorder(.white.opacity(isGlass ? 0.18 : 0.1), lineWidth: 0.5) }
        .shadow(color: .black.opacity(0.35), radius: 3, y: 1.5)
    }
}

/// One book standing spine-out, drawn as the Library's Spines view draws it (SpineView in the
/// app): its cover's colors, two bands near the top, the title down the spine in its genre's type
/// and, on a thick book, the author's surname at the foot. `WidgetSpines` fits the lettering.
private struct WidgetSpine: View {
    let title: String
    let author: String?
    let pages: Int?
    let genre: String?
    let palette: Spines.Palette
    let style: ShelfStyle
    /// The height of the shelf, which the bands and margins are shares of.
    let shelf: CGFloat
    let height: CGFloat

    var body: some View {
        let thickness = WidgetSpines.thickness(pages: pages)
        cloth
            .widgetAccentable()
            // The lettering goes on after the accent, so a tinted Home Screen keeps it readable.
            .overlay(alignment: .top) { printing(thickness: thickness) }
            .frame(width: thickness, height: height)
    }

    /// The spine without its lettering. Cozy: round, with the Library's light and shade. Glass:
    /// light catching its left edge and a soft shadow on the ledge.
    @ViewBuilder private var cloth: some View {
        let base = Color(hex: palette.base) ?? .gray
        if style.isGlass {
            let shape = UnevenRoundedRectangle(topLeadingRadius: 3, bottomLeadingRadius: 1.5, bottomTrailingRadius: 1.5, topTrailingRadius: 3)
            shape
                .fill(base)
                .overlay {
                    shape.fill(LinearGradient(stops: [.init(color: .white.opacity(0.2), location: 0), .init(color: .clear, location: 0.3),
                                                      .init(color: .black.opacity(0.28), location: 1)],
                                              startPoint: .leading, endPoint: .trailing))
                }
                .overlay { shape.strokeBorder(.white.opacity(0.18), lineWidth: 0.5) }
                .shadow(color: .black.opacity(0.35), radius: 3, y: 1.5)
        } else {
            let shape = UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: 2)
            shape
                .fill(base)
                .overlay {
                    shape.fill(LinearGradient(stops: [.init(color: .black.opacity(0.38), location: 0), .init(color: .white.opacity(0.10), location: 0.18),
                                                      .init(color: .white.opacity(0.02), location: 0.40), .init(color: .black.opacity(0.05), location: 0.70),
                                                      .init(color: .black.opacity(0.42), location: 1)],
                                              startPoint: .leading, endPoint: .trailing))
                }
                // A hairline of light, so black covers don't sink into the dark behind the shelf.
                .overlay { shape.strokeBorder(.white.opacity(0.12), lineWidth: 0.5) }
        }
    }

    private func printing(thickness: Double) -> some View {
        let type = Spines.style(genre: genre)
        let accent = Color(hex: palette.accent) ?? .white, ink = Color(hex: palette.ink) ?? .white
        let top = shelf * Spines.titleTop, bottom = shelf * Spines.titleBottom
        let whole = Double(max(0, height - top - bottom))
        let measure = { (text: String, size: Double) in Double(Spines.length(text, style: type, size: size)) }
        let author = WidgetSpines.author(self.author, title: title, thickness: thickness, room: whole, style: type, measure: measure)
        let room = whole - (author.map { $0.length + WidgetSpines.authorGap } ?? 0)
        let lettering = WidgetSpines.lettering(title: title, thickness: thickness, room: room, style: type, measure: measure)
        return ZStack(alignment: .top) {
            ForEach(Spines.bands.indices, id: \.self) { i in
                Rectangle().fill(accent).opacity(Spines.bands[i].opacity)
                    .frame(height: max(1, shelf * Spines.bandHeight))
                    .offset(y: shelf * Spines.bands[i].top)
            }
            VStack(spacing: 0) {
                DownSpine(lines: lettering.lines, font: Spines.font(type, size: lettering.size), size: lettering.size,
                          tracking: Spines.tracking(type, size: lettering.size), upper: Spines.types[type]?.upper ?? false,
                          thickness: thickness, length: room)
                    .foregroundStyle(ink)
                if let author {
                    let size = WidgetSpines.authorSize
                    Rectangle().fill(accent.opacity(0.7)).frame(height: 1).padding(.top, 2)
                    DownSpine(lines: [author.name], font: .system(size: size, weight: .semibold), size: size, tracking: size * 0.06, upper: true,
                              thickness: thickness, length: author.length)
                        .foregroundStyle(ink.opacity(0.88))
                        .padding(.top, 3)
                        .padding(.bottom, 2)
                }
            }
            .padding(.top, top)
        }
        .frame(width: thickness, height: height, alignment: .top)
        .accessibilityHidden(true)
    }
}

/// Lines of lettering down a spine, turned a quarter clockwise and read top to bottom, the first
/// line on the right.
private struct DownSpine: View {
    let lines: [String]
    let font: Font
    let size: CGFloat
    let tracking: CGFloat
    let upper: Bool
    let thickness: CGFloat
    let length: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(font)
                    .tracking(tracking)
                    .textCase(upper ? .uppercase : nil)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .frame(width: max(0, length), height: size * Spines.lineHeight)
            }
        }
        .frame(width: max(0, length), height: thickness)
        .rotationEffect(.degrees(90))
        .frame(width: thickness, height: max(0, length))
    }
}

/// The glass shelf's ledge: a frosted strip, lit along its top edge. As tall as the plank.
private struct GlassLedge: View {
    /// On a light wall, clearer glass with a dark rim, so it doesn't fade into it.
    var onLight = false

    var body: some View {
        RoundedRectangle(cornerRadius: 3)
            .fill(LinearGradient(colors: onLight ? [.white.opacity(0.9), .white.opacity(0.4)] : [.white.opacity(0.34), .white.opacity(0.1)],
                                 startPoint: .top, endPoint: .bottom))
            .overlay { if onLight { RoundedRectangle(cornerRadius: 3).strokeBorder(.black.opacity(0.18), lineWidth: 0.5) } }
            .overlay(alignment: .top) { Rectangle().fill(.white.opacity(0.55)).frame(height: 0.5).padding(.horizontal, 2) }
            .frame(height: YearShelfView.boardHeight)
            .shadow(color: .black.opacity(0.35), radius: 6, y: 4)
    }
}

/// A wooden or painted board: walnut, or the colors it's given.
private struct Plank: View {
    var board: ShelfBoardColors?
    var onLight = false

    var body: some View {
        if let board {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(LinearGradient(colors: [Color(hex: board.top) ?? .clear, Color(hex: board.bottom) ?? .clear], startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .top) { Rectangle().fill(Color(hex: board.light) ?? .clear).frame(height: 1) }
                .overlay(alignment: .bottom) { Rectangle().fill(Color(hex: board.edge) ?? .clear).frame(height: 1) }
                .clipShape(RoundedRectangle(cornerRadius: 1.5))
                .frame(height: YearShelfView.boardHeight)
                .shadow(color: .black.opacity(onLight ? 0.28 : 0.45), radius: 4, y: 3)
        } else {
            walnut
        }
    }

    private var walnut: some View {
        RoundedRectangle(cornerRadius: 2)
            .fill(LinearGradient(colors: [Color(red: 0.42, green: 0.29, blue: 0.2), Color(red: 0.24, green: 0.16, blue: 0.11)], startPoint: .top, endPoint: .bottom))
            .frame(height: YearShelfView.boardHeight)
            .shadow(color: .black.opacity(onLight ? 0.28 : 0.6), radius: 4, y: 3)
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

import CoreImage
import SwiftUI
import WidgetKit

/// The cover's art edge to edge, with where you are on a frosted glass panel: series, title,
/// chapter and time left, Continue (opens the book, the reader when the file is on this phone)
/// and + (logs a step without opening the app). The tall size on an unfolded iPhone Duo adds
/// today's ring and the last seven days. Inspired by Lore's widget; the Log style (Book and
/// stats, Continue reading) stays for people who want numbers.
struct CoverWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Cover", intent: CoverIntent.self, provider: CoverProvider()) { entry in
            CoverWidgetView(entry: entry)
                .environment(\.widgetPalette, entry.palette)
                .containerBackground(for: .widget) { CoverArtBackground(book: entry.book) }
        }
        .configurationDisplayName("Cover")
        .description("Your book's cover art, the chapter you're in, and a + to log without opening the app.")
        .supportedFamilies(Self.families)
        .contentMarginsDisabled()
    }

    /// The tall size exists on iOS 27 (an unfolded iPhone Duo's Home Screen).
    static var families: [WidgetFamily] {
        var families: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
        #if compiler(>=6.3)
        if #available(iOS 27.0, *) { families.append(.systemExtraLargePortrait) }
        #endif
        return families
    }
}

/// The art, filling the tile from the top (titles and faces sit high on most covers). Without a
/// cover, the book's colour in a soft wash.
struct CoverArtBackground: View {
    let book: WidgetSnapshot.Book?
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { geo in
            ZStack {
                WidgetTheme.bg
                if let book {
                    if let image = WidgetStore.coverImage(book.coverFile, maxPixels: WidgetStore.coverPixels(filling: geo.size, scale: scale)) {
                        CoverArt(image: image)
                    } else {
                        LinearGradient(colors: [book.tintColor, book.tintColor.opacity(0.45), WidgetTheme.bg], startPoint: .top, endPoint: .bottom)
                    }
                }
            }
        }
    }
}

/// The cover image, top-aligned and cropped to fill, in full colour on tinted Home Screens.
private struct CoverArt: View {
    let image: UIImage

    var body: some View {
        GeometryReader { geo in
            picture
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                .clipped()
        }
    }

    @ViewBuilder private var picture: some View {
        if #available(iOS 18.0, *) {
            Image(uiImage: image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
        } else {
            Image(uiImage: image).resizable().scaledToFill()
        }
    }
}

struct CoverWidgetView: View {
    let entry: SnapshotEntry
    /// Set to draw a size outside a widget (the preview renderer); nil follows the widget.
    var size: WidgetFamily?
    @Environment(\.widgetFamily) private var widgetFamily
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetPalette) private var palette

    private var family: WidgetFamily { size ?? widgetFamily }

    var body: some View {
        GeometryReader { geo in
            Group {
                if let book = entry.book {
                    content(book, in: geo.size)
                } else {
                    SetupNote(text: entry.isSetUp ? "Nothing on the go. Start a book in Book Worms." : "Open Book Worms to see your book here.")
                        .padding(16)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .foregroundStyle(WidgetTheme.ink)
        .multilineTextAlignment(.leading)
        // Only Continue opens the book; a tap anywhere else opens the app at Home (Connor, 2026-12-14).
        .widgetURL(AuroraLink.home)
    }

    @ViewBuilder private func content(_ book: WidgetSnapshot.Book, in size: CGSize) -> some View {
        switch family {
        case .systemSmall:
            panel(book, tile: size) { smallPanel(book) }
        case .systemMedium:
            panel(book, tile: size) { mediumPanel(book) }
        default:
            // Large, and the tall size: the tall one has room for today's ring and the week.
            let tall = size.height > size.width * 1.3
            panel(book, tile: size) { largePanel(book, tall: tall, width: size.width) }
        }
    }

    // MARK: The wash

    /// The lower part of the tile turns into the cover's own colour: the art blurs and melts into
    /// a deep wash of the cover's main colour, edge to edge, so the words sit on the poster itself
    /// rather than on a panel. Widgets can't blur what's behind them, so the wash draws the same
    /// art, blurred ahead of time (a SwiftUI blur in a widget comes out blocky), lined up exactly
    /// with the art behind.
    ///
    /// On My theme the frost loses nearly all its colour and your theme's colours cover it more
    /// thickly, so a bright cover (neon green, say) can't drown the theme out; the art above the
    /// panel stays as it is.
    private func panel(_ book: WidgetSnapshot.Book, tile: CGSize, @ViewBuilder _ content: () -> some View) -> some View {
        let themed = Self.themeWash(entry) != nil
        return content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    if showsBackground {
                        Color.clear
                            .overlay(alignment: .bottom) { frosted(book, tile: tile).saturation(themed ? 0.08 : 1) }
                            .clipped()
                        washLayer(book).opacity(themed ? 0.86 : 0.72)
                    }
                    LinearGradient(colors: [.clear, .black.opacity(showsBackground ? 0.32 : 0.2)], startPoint: .top, endPoint: .bottom)
                }
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.85), location: 0.3), .init(color: .black, location: 0.5)],
                                     startPoint: .top, endPoint: .bottom))
            }
    }

    /// The panel's colour: your theme's colours corner to corner with Colors set to My theme (and a
    /// theme with a backdrop), else the cover's own.
    @ViewBuilder private func washLayer(_ book: WidgetSnapshot.Book) -> some View {
        if let colors = Self.themeWash(entry) {
            LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
        } else {
            Self.washColor(for: book)
        }
    }

    /// Your theme's backdrop colours, deepened like the cover's, or nil to use the cover's.
    static func themeWash(_ entry: SnapshotEntry) -> [Color]? {
        guard entry.backdrop == .theme, let theme = entry.theme, theme.backdrop == .wash else { return nil }
        // The widget file holds them laid over night for flat backgrounds; on the poster they're
        // lifted back to the same dusky strength as a cover's colour.
        let colors = theme.wash.compactMap { Color(hex: $0) }.map { deepened(UIColor($0), lift: 0.36) }
        return colors.isEmpty ? nil : colors
    }

    /// The cover's main colour, deepened so cream text reads on it: kept rich (not grey), never
    /// brighter than a dusky tone.
    static func washColor(for book: WidgetSnapshot.Book) -> Color {
        deepened(UIColor(Color(hex: book.spineTint) ?? Color(hex: book.tint) ?? book.tintColor))
    }

    /// `base` deepened for cream text: near-greys stay grey, colours get a little richer, and
    /// nothing is brighter than 0.42 (or darker than `lift`).
    static func deepened(_ base: UIColor, lift: CGFloat = 0) -> Color {
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard base.getHue(&h, saturation: &sat, brightness: &b, alpha: &a) else { return Color(base) }
        // Near-grey covers keep their grey; coloured ones get a little richer.
        let saturation = sat < 0.12 ? sat : min(0.85, max(sat, 0.55))
        return Color(hue: Double(h), saturation: Double(saturation), brightness: Double(min(max(b, lift), 0.42)))
    }

    /// The tile's art, blurred, at the tile's size and top-aligned like `CoverArtBackground`, so
    /// the glass shows the blurred version of exactly what's behind it.
    @ViewBuilder private func frosted(_ book: WidgetSnapshot.Book, tile: CGSize) -> some View {
        if let image = WidgetStore.coverImage(book.coverFile, maxPixels: 360).flatMap(CoverBlur.blurred) {
            Image(uiImage: image)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
                .frame(width: tile.width, height: tile.height, alignment: .top)
                .clipped()
                .saturation(1.2)
        } else {
            book.tintColor.opacity(0.6)
        }
    }

    // MARK: Sizes

    private func smallPanel(_ book: WidgetSnapshot.Book) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 5) {
                Text(book.percentText)
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                AuroraBar(percent: book.percent, height: 3)
            }
            .accessibilityElement(children: .combine)
            // No room for "Continue": a round resume button opens the book instead.
            Link(destination: AuroraLink.book(book.bookId)) {
                Image(systemName: "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color(red: 26 / 255, green: 21 / 255, blue: 18 / 255))
                    .frame(width: 29, height: 29)
                    .background(Circle().fill(WidgetTheme.ink))
                    .widgetAccentable()
            }
            .accessibilityLabel("Continue \(book.title)")
            LogButton(book: book, entry: entry, compact: true, quiet: true)
                .scaleEffect(0.85)
                .frame(width: 29, height: 29)
        }
        .padding(.horizontal, 12)
        .padding(.top, 34)
        .padding(.bottom, 12)
    }

    private func mediumPanel(_ book: WidgetSnapshot.Book) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(book.title)
                    .font(WidgetTheme.display(16))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                if let place = book.placeLine ?? book.overline {
                    Text(place)
                        .font(.system(size: 11))
                        .foregroundStyle(WidgetTheme.inkMuted)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            continueButton(book, compact: true)
            LogButton(book: book, entry: entry, compact: true, quiet: true)
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.top, 40)
        .padding(.bottom, 12)
    }

    private func largePanel(_ book: WidgetSnapshot.Book, tall: Bool, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let over = book.overline {
                Text(over.uppercased())
                    .font(WidgetTheme.overline)
                    .tracking(1.4)
                    .foregroundStyle(WidgetTheme.ink.opacity(0.78))
                    .lineLimit(1)
            }
            Text(book.title)
                .font(WidgetTheme.display(tall ? 25 : 21, weight: .bold))
                .lineLimit(2)
                .minimumScaleFactor(0.7)
                .padding(.top, 4)
            if let place = book.placeLine {
                Text(place)
                    .font(.system(size: 12))
                    .foregroundStyle(WidgetTheme.inkMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                    .padding(.top, 4)
            }
            HStack(spacing: 8) {
                continueButton(book, compact: false)
                LogButton(book: book, entry: entry, compact: true, quiet: true)
                Spacer(minLength: 4)
                if let left = book.leftInBook {
                    Text(left)
                        .font(.system(size: 12))
                        .foregroundStyle(WidgetTheme.inkMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
            .padding(.top, 12)
            AuroraBar(percent: book.percent, height: 3)
                .padding(.top, 12)
            if tall {
                HStack(alignment: .center) {
                    todayRing
                    Spacer(minLength: 8)
                    weekDots
                }
                .padding(.top, 14)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, tall ? 76 : 56)
        .padding(.bottom, 16)
    }

    // MARK: Pieces

    /// "Continue · 38%": opens the book (the reader, when the file is on this phone).
    private func continueButton(_ book: WidgetSnapshot.Book, compact: Bool) -> some View {
        Link(destination: AuroraLink.book(book.bookId)) {
            Text(compact ? "Continue" : "Continue · \(book.percentText)")
                .font(.system(size: compact ? 12 : 13, weight: .semibold))
                .foregroundStyle(WidgetTheme.ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, compact ? 11 : 14)
                .frame(height: compact ? 30 : 32)
                .background(Capsule().fill(palette.isThemed ? palette.accent.opacity(0.2) : Color.white.opacity(0.12)))
                .overlay(Capsule().strokeBorder(palette.isThemed ? palette.accent.opacity(0.8) : WidgetTheme.ink.opacity(0.55), lineWidth: 1))
                .widgetAccentable()
        }
        .accessibilityLabel("Continue \(book.title), \(book.percentText) read")
    }

    /// Today's ring (pages toward the daily goal) with what's left to read today.
    @ViewBuilder private var todayRing: some View {
        if let today = entry.rings.first(where: { $0.key == "today" }) {
            HStack(spacing: 9) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.18), lineWidth: 4)
                    if today.fraction == 0 {
                        // Nothing yet today: a dot where the ring starts, so it reads as a ring.
                        Circle().fill(palette.accent).frame(width: 4, height: 4).offset(y: -14)
                    }
                    Circle()
                        .trim(from: 0, to: today.fraction)
                        .stroke(palette.aurora, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(today.closed ? "Goal done" : "\(today.target - today.value) \(today.target - today.value == 1 ? "page" : "pages") to go")
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(1)
                    Text("Today")
                        .font(.system(size: 11))
                        .foregroundStyle(WidgetTheme.inkMuted)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// The last seven days, today last: a filled dot for each day with any reading.
    @ViewBuilder private var weekDots: some View {
        if let days = entry.week?.days, days.count == 7 {
            HStack(spacing: 5) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    let isToday = index == days.count - 1
                    VStack(spacing: 3) {
                        Circle()
                            .fill(day.isActive ? palette.accent : Color.clear)
                            .overlay(
                                Circle().strokeBorder(day.isActive ? palette.accent : WidgetTheme.ink.opacity(isToday ? 0.8 : 0.35),
                                                      style: StrokeStyle(lineWidth: 1.5, dash: isToday && !day.isActive ? [2, 2] : []))
                            )
                            .frame(width: 11, height: 11)
                            .widgetAccentable()
                        Text(WidgetSnapshot.dayLetter(day.date))
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(WidgetTheme.inkMuted)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Read \(days.filter(\.isActive).count) of the last 7 days")
        }
    }

}

#Preview("Large", as: .systemLarge) {
    CoverWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Medium", as: .systemMedium) {
    CoverWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

/// The cover blurred once on the CPU and kept small: drawn scaled up it's a smooth frost.
enum CoverBlur {
    static func blurred(_ image: UIImage) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let source = CIImage(cgImage: cg)
        let scale = 120 / max(1, source.extent.width)
        let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: 7).cropped(to: small.extent)
        guard let out = CIContext().createCGImage(blurred, from: small.extent) else { return nil }
        return UIImage(cgImage: out)
    }
}

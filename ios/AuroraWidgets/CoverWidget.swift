import CoreImage
import SwiftUI
import WidgetKit

/// The cover's art, with where you are on a frosted glass panel: series, title, chapter and time
/// left, Continue (opens the book, the reader when the file is on this phone) and + (logs a step
/// without opening the app). The large sizes show the whole cover, over its own art blurred; small
/// and medium have no room for that and fill the tile with the top of it. The tall size on an
/// unfolded iPhone Duo adds today's ring and the last seven days. Inspired by Lore's widget; the Log style (Book and
/// stats, Continue reading) stays for people who want numbers.
struct CoverWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Cover", intent: CoverIntent.self, provider: CoverProvider()) { entry in
            CoverWidgetTile(entry: entry)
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

/// The words over their background, on the Home Screen.
private struct CoverWidgetTile: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        CoverWidgetView(entry: entry)
            .environment(\.widgetPalette, entry.palette)
            .containerBackground(for: .widget) { CoverWidgetBackground(entry: entry, size: family) }
    }
}

/// The art and, on My theme, the painted wall under the words. The wall belongs here and not
/// behind the words themselves: iOS lights a widget's background (`ShelfWall.sheen`) and not what's
/// in front of it, so a wall drawn with the words comes out darker than the Bookshelf's.
struct CoverWidgetBackground: View {
    let entry: SnapshotEntry
    let size: WidgetFamily

    var body: some View {
        ZStack {
            if CoverWidgetView.showsWholeCover(size), let book = entry.book, book.coverFile != nil {
                // Dimmed, so a pale cover still stands out from its own blur.
                GeometryReader { geo in FrostedCover(book: book, tile: geo.size).overlay(.black.opacity(0.2)) }
            } else {
                CoverArtBackground(book: entry.book)
            }
            CoverWidgetView(entry: entry, size: size, drawsWall: true)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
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

/// All of the cover, as big as fits, whatever its shape. Empty without a picture.
private struct WholeCover: View {
    let book: WidgetSnapshot.Book?
    @Environment(\.displayScale) private var scale

    private let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)

    var body: some View {
        GeometryReader { geo in
            if let image = WidgetStore.coverImage(book?.coverFile, maxPixels: WidgetStore.coverPixels(fitting: geo.size, scale: scale)) {
                let fit = min(geo.size.width / image.size.width, geo.size.height / image.size.height)
                CoverImage(image: image)
                    .frame(width: image.size.width * fit, height: image.size.height * fit)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(.white.opacity(0.14), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.45), radius: 9, y: 5)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The cover's art, blurred, at the tile's size and top-aligned like `CoverArtBackground`, so
/// glass drawn over the art shows the blurred version of exactly what's behind it.
private struct FrostedCover: View {
    let book: WidgetSnapshot.Book
    let tile: CGSize
    var sigma: Double = 7

    var body: some View {
        if let image = WidgetStore.coverImage(book.coverFile, maxPixels: 360).flatMap({ CoverBlur.blurred($0, sigma: sigma) }) {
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
}

struct CoverWidgetView: View {
    let entry: SnapshotEntry
    /// Set to draw a size outside a widget (the preview renderer); nil follows the widget.
    var size: WidgetFamily?
    /// Draws only the painted wall, and the words not at all: they're laid out to find where it goes.
    var drawsWall = false
    @Environment(\.widgetFamily) private var widgetFamily
    @Environment(\.showsWidgetContainerBackground) private var showsBackground
    @Environment(\.widgetPalette) private var palette

    private var family: WidgetFamily { size ?? widgetFamily }

    /// Whether this size has room for all of the cover above the words (Connor, 2026-12-28:
    /// filling the tile cut Golden Son's sideways title off).
    static func showsWholeCover(_ family: WidgetFamily) -> Bool {
        family != .systemSmall && family != .systemMedium
    }

    @ViewBuilder var body: some View {
        if drawsWall {
            tile
        } else {
            tile
                .foregroundStyle(ink)
                // Only Continue opens the book; a tap anywhere else opens the app at Home (Connor, 2026-12-14).
                .widgetURL(AuroraLink.home)
        }
    }

    private var tile: some View {
        GeometryReader { geo in
            Group {
                if let book = entry.book {
                    content(book, in: geo.size)
                } else if !drawsWall {
                    SetupNote(text: entry.isSetUp ? "Nothing on the go. Start a book in Book Worms." : "Open Book Worms to see your book here.")
                        .environment(\.widgetPalette, palette.onNight)
                        .padding(16)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
        }
        .multilineTextAlignment(.leading)
    }

    @ViewBuilder private func content(_ book: WidgetSnapshot.Book, in size: CGSize) -> some View {
        switch family {
        case .systemSmall:
            panel(book, tile: size, fade: Self.smallFade) { smallPanel(book) }
        case .systemMedium:
            panel(book, tile: size, fade: Self.mediumFade) { mediumPanel(book) }
        default:
            // Large, and the tall size: the tall one has room for today's ring and the week.
            let tall = size.height > size.width * 1.3
            VStack(spacing: 0) {
                WholeCover(book: drawsWall ? nil : book)
                    .padding(.top, 16)
                    .padding(.horizontal, 18)
                    .zIndex(1)
                // The words take the height they need, the cover the rest. The panel starts to
                // melt in behind the cover's foot.
                panel(book, tile: size, fade: Self.largeFade(tall: tall)) { largePanel(book, tall: tall, width: size.width) }
                    .padding(.top, Self.coverGap - Self.largeFade(tall: tall))
                    .layoutPriority(1)
            }
        }
    }

    // MARK: The wash

    /// The lower part of the tile turns into the cover's own colour: the art blurs and melts into
    /// a deep wash of the cover's main colour, edge to edge, so the words sit on the poster itself
    /// rather than on a panel. Widgets can't blur what's behind them, so the wash draws the same
    /// art, blurred ahead of time (a SwiftUI blur in a widget comes out blocky), lined up exactly
    /// with the art behind.
    ///
    /// On My theme the panel is the app's page in your theme (`WidgetAppTheme.wall`), as on the other
    /// widgets, so they match side by side. That wall is in the widget's background
    /// (`CoverWidgetBackground`), and the words here have nothing of their own behind them.
    @ViewBuilder private func panel(_ book: WidgetSnapshot.Book, tile: CGSize, fade: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        let words = content()
            .environment(\.widgetPalette, panelPalette)
            .frame(maxWidth: .infinity, alignment: .leading)
        if drawsWall {
            words.hidden().background {
                if let wall { painted(wall, book: book, tile: tile, fade: fade) }
            }
        } else {
            words.background {
                if wall == nil {
                    ZStack {
                        if showsBackground {
                            Color.clear
                                .overlay(alignment: .bottom) { FrostedCover(book: book, tile: tile) }
                                .clipped()
                            Self.washColor(for: book).opacity(0.72)
                        }
                        LinearGradient(colors: [.clear, .black.opacity(showsBackground ? 0.32 : 0.2)], startPoint: .top, endPoint: .bottom)
                    }
                    .mask(Self.melt)
                }
            }
        }
    }

    /// How a panel comes in over the art: soft from its top edge, solid halfway down.
    private static let melt = LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black.opacity(0.85), location: 0.3), .init(color: .black, location: 0.5)],
                                             startPoint: .top, endPoint: .bottom)

    /// The wall on My theme. The art melts into it slowly, from above the panel to behind the title.
    /// Where the words start, what's left of the art is multiplied by the wall, which can only
    /// darken it, so the words read on any cover. Under dark words it's screened, which can only
    /// lighten it.
    private func painted(_ wall: ShelfWall, book: WidgetSnapshot.Book, tile: CGSize, fade: CGFloat) -> some View {
        GeometryReader { geo in
            let lead = fade / 2
            let height = max(1, geo.size.height + lead)
            // The words' place in the wall, and where the last of the art is gone.
            let words = lead + fade
            let solid = words + min(fade, (height - words) / 2)
            // The wall's own shading runs from the first words down, as it does on the Bookshelf.
            let top = Color(hex: wall.top(startingAt: 1 - (height - words) / max(1, tile.height))) ?? .clear
            ZStack {
                Color.clear
                    .overlay(alignment: .bottom) {
                        // As blurred as what's behind the whole cover; else nearly sharp, like the art it melts.
                        let art = FrostedCover(book: book, tile: tile, sigma: Self.showsWholeCover(family) ? 7 : 1.2).background(wall.isLight ? Color.white : Color.black).saturation(0.6)
                        if wall.isLight {
                            art.colorInvert().colorMultiply(Self.inverse(of: wall.top)).colorInvert()
                        } else {
                            art.colorMultiply(top)
                        }
                    }
                    .clipped()
                    .mask(Self.ease(from: lead * 0.6, to: words, in: height))
                LinearGradient(stops: [.init(color: top, location: words / height), .init(color: Color(hex: wall.bottom) ?? .clear, location: 1)],
                               startPoint: .top, endPoint: .bottom)
                    .mask(Self.ease(from: 0, to: solid, in: height))
            }
            .frame(width: geo.size.width, height: height)
            .offset(y: -lead)
        }
    }

    private static func inverse(of hex: String) -> Color {
        guard let color = SpineColour.RGB(hex: hex) else { return .white }
        return Color(SpineColour.RGB(1 - color.r, 1 - color.g, 1 - color.b))
    }

    /// Clear down to `start`, solid from `end`, with no visible edge at either.
    private static func ease(from start: CGFloat, to end: CGFloat, in height: CGFloat) -> LinearGradient {
        let stops = (0 ... 8).map { step -> Gradient.Stop in
            let t = Double(step) / 8
            return .init(color: .black.opacity(t * t * (3 - 2 * t)), location: (start + (end - start) * CGFloat(t)) / height)
        }
        return LinearGradient(stops: stops, startPoint: .top, endPoint: .bottom)
    }

    /// The panel on My theme; nil for the cover's own color: with Colors set to Cover, a theme with
    /// no color of its own, and where iOS drops the background.
    private var wall: ShelfWall? {
        guard drawsWall || showsBackground, entry.backdrop == .theme else { return nil }
        return entry.theme?.wall
    }

    private var ink: Color { wall.flatMap { Color(hex: $0.ink) } ?? WidgetTheme.ink }
    private var inkMuted: Color { wall.map { ink.opacity($0.mutedOpacity) } ?? WidgetTheme.inkMuted }

    /// The accent stays; on the painted panel the buttons are a shade of it rather than a tint of
    /// the accent, which would leave their text too faint.
    private var panelPalette: WidgetPalette {
        var palette = wall == nil ? self.palette.onNight : self.palette
        if let pill = wall?.pill { palette.buttonFill = (pill.isBlack ? Color.black : .white).opacity(pill.opacity) }
        return palette
    }

    /// The cover's main colour, deepened so cream text reads on it: kept rich (not grey), never
    /// brighter than a dusky tone.
    static func washColor(for book: WidgetSnapshot.Book) -> Color {
        deepened(UIColor(Color(hex: book.spineTint) ?? Color(hex: book.tint) ?? book.tintColor))
    }

    /// `base` deepened for cream text: near-greys stay grey, colours get a little richer, and
    /// nothing is brighter than 0.42.
    static func deepened(_ base: UIColor) -> Color {
        var h: CGFloat = 0, sat: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard base.getHue(&h, saturation: &sat, brightness: &b, alpha: &a) else { return Color(base) }
        // Near-grey covers keep their grey; coloured ones get a little richer.
        let saturation = sat < 0.12 ? sat : min(0.85, max(sat, 0.55))
        return Color(hue: Double(h), saturation: Double(saturation), brightness: Double(min(b, 0.42)))
    }

    // MARK: Sizes

    /// The space above the words, where the art melts into the panel.
    private static let smallFade: CGFloat = 34
    private static let mediumFade: CGFloat = 40
    private static func largeFade(tall: Bool) -> CGFloat { tall ? 76 : 56 }
    /// Between the whole cover and the first words.
    private static let coverGap: CGFloat = 14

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
                    .foregroundStyle(panelPalette.onInk)
                    .frame(width: 29, height: 29)
                    .background(Circle().fill(panelPalette.ink))
                    .widgetAccentable()
            }
            .accessibilityLabel("Continue \(book.title)")
            LogButton(book: book, entry: entry, compact: true, quiet: true)
                .scaleEffect(0.85)
                .frame(width: 29, height: 29)
        }
        .padding(.horizontal, 12)
        .padding(.top, Self.smallFade)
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
                        .foregroundStyle(inkMuted)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            continueButton(book, compact: true)
            LogButton(book: book, entry: entry, compact: true, quiet: true)
        }
        .padding(.leading, 16)
        .padding(.trailing, 12)
        .padding(.top, Self.mediumFade)
        .padding(.bottom, 12)
    }

    private func largePanel(_ book: WidgetSnapshot.Book, tall: Bool, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let over = book.overline {
                Text(over.uppercased())
                    .font(WidgetTheme.overline)
                    .tracking(1.4)
                    .foregroundStyle(ink.opacity(max(0.78, wall?.mutedOpacity ?? 0)))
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
                    .foregroundStyle(inkMuted)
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
                        .foregroundStyle(inkMuted)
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
        .padding(.top, Self.largeFade(tall: tall))
        .padding(.bottom, 16)
    }

    // MARK: Pieces

    /// "Continue · 38%": opens the book (the reader, when the file is on this phone).
    private func continueButton(_ book: WidgetSnapshot.Book, compact: Bool) -> some View {
        Link(destination: AuroraLink.book(book.bookId)) {
            Text(compact ? "Continue" : "Continue · \(book.percentText)")
                .font(.system(size: compact ? 12 : 13, weight: .semibold))
                .foregroundStyle(ink)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, compact ? 11 : 14)
                .frame(height: compact ? 30 : 32)
                .background(Capsule().fill(panelPalette.buttonFill ?? (palette.isThemed ? palette.accent.opacity(0.2) : Color.white.opacity(0.12))))
                .overlay(Capsule().strokeBorder(palette.isThemed ? panelPalette.accent.opacity(0.8) : ink.opacity(0.55), lineWidth: 1))
                .widgetAccentable()
        }
        .accessibilityLabel("Continue \(book.title), \(book.percentText) read")
    }

    /// Today's ring (pages toward the daily goal) with what's left to read today.
    @ViewBuilder private var todayRing: some View {
        if let today = entry.rings.first(where: { $0.key == "today" }) {
            HStack(spacing: 9) {
                ZStack {
                    Circle().stroke(panelPalette.isLight ? panelPalette.track : .white.opacity(0.18), lineWidth: 4)
                    if today.fraction == 0 {
                        // Nothing yet today: a dot where the ring starts, so it reads as a ring.
                        Circle().fill(panelPalette.accent).frame(width: 4, height: 4).offset(y: -14)
                    }
                    Circle()
                        .trim(from: 0, to: today.fraction)
                        .stroke(panelPalette.aurora, style: StrokeStyle(lineWidth: 4, lineCap: .round))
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
                        .foregroundStyle(inkMuted)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    /// The last seven days, today last: a filled dot for each day with any reading, or fixed to keep the streak.
    @ViewBuilder private var weekDots: some View {
        if let days = entry.week?.days, days.count == 7 {
            HStack(spacing: 5) {
                ForEach(Array(days.enumerated()), id: \.offset) { index, day in
                    let isToday = index == days.count - 1
                    VStack(spacing: 3) {
                        Circle()
                            .fill(day.keepsStreak ? panelPalette.accent : Color.clear)
                            .overlay(
                                Circle().strokeBorder(day.keepsStreak ? panelPalette.accent : ink.opacity(isToday ? 0.8 : 0.35),
                                                      style: StrokeStyle(lineWidth: 1.5, dash: isToday && !day.keepsStreak ? [2, 2] : []))
                            )
                            .frame(width: 11, height: 11)
                            .widgetAccentable()
                        Text(WidgetSnapshot.dayLetter(day.date))
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(inkMuted)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(entry.week?.spoken ?? "")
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
    static func blurred(_ image: UIImage, sigma: Double = 7) -> UIImage? {
        guard let cg = image.cgImage else { return nil }
        let source = CIImage(cgImage: cg)
        let scale = 120 / max(1, source.extent.width)
        let small = source.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small.clampedToExtent().applyingGaussianBlur(sigma: sigma).cropped(to: small.extent)
        guard let out = CIContext().createCGImage(blurred, from: small.extent) else { return nil }
        return UIImage(cgImage: out)
    }
}

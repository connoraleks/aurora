import SwiftUI
import WidgetKit

/// The cover's art edge to edge, with where you are on a frosted glass panel: series, title,
/// chapter and time left, Continue (opens the book, the reader when the file is on this phone)
/// and + (logs a step without opening the app). The tall size on an unfolded iPhone Duo adds
/// today's ring and the last seven days. Inspired by Lore's widget; the Log style (Book and
/// stats, Continue reading) stays for people who want numbers.
struct CoverWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "Cover", intent: SelectBookIntent.self, provider: ReadingProvider()) { entry in
            CoverWidgetView(entry: entry)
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

    var body: some View {
        ZStack {
            WidgetTheme.bg
            if let book {
                if let image = WidgetStore.coverImage(book.coverFile) {
                    CoverArt(image: image)
                } else {
                    LinearGradient(colors: [book.tintColor, book.tintColor.opacity(0.45), WidgetTheme.bg], startPoint: .top, endPoint: .bottom)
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
        .widgetURL(entry.book.map { AuroraLink.book($0.bookId) } ?? AuroraLink.home)
    }

    @ViewBuilder private func content(_ book: WidgetSnapshot.Book, in size: CGSize) -> some View {
        switch family {
        case .systemSmall:
            panel(book, inset: 8, radius: 16) { smallPanel(book) }
        case .systemMedium:
            panel(book, inset: 10, radius: 18) { mediumPanel(book) }
        default:
            // Large, and the tall size: the tall one has room for today's ring and the week.
            let tall = size.height > size.width * 1.3
            panel(book, inset: 12, radius: 20) { largePanel(book, tall: tall, width: size.width) }
        }
    }

    // MARK: The glass panel

    /// A frosted panel along the bottom: the cover blurred behind it, darkened for contrast.
    /// (Widgets can't blur what's behind them, so the panel draws its own blurred copy.)
    private func panel(_ book: WidgetSnapshot.Book, inset: CGFloat, radius: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                ZStack {
                    if showsBackground {
                        frosted(book)
                    }
                    Color.black.opacity(showsBackground ? 0.34 : 0.12)
                }
                .clipShape(shape)
            }
            .overlay(shape.strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
            .padding(inset)
    }

    @ViewBuilder private func frosted(_ book: WidgetSnapshot.Book) -> some View {
        if let image = WidgetStore.coverImage(book.coverFile) {
            // The bottom of the cover, where the panel sits, blurred. Drawn as an overlay on a
            // clear view so the filled image can't grow the panel's background past the panel.
            Color.clear.overlay(alignment: .bottom) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .blur(radius: 18)
                    .saturation(1.3)
            }
        } else {
            book.tintColor.opacity(0.5)
        }
    }

    // MARK: Sizes

    private func smallPanel(_ book: WidgetSnapshot.Book) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 5) {
                Text(book.percentText)
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                AuroraBar(percent: book.percent, height: 3)
            }
            LogButton(book: book, entry: entry, compact: true, quiet: true)
                .scaleEffect(0.85)
                .frame(width: 30, height: 30)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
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
        .padding(.leading, 12)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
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
                .font(WidgetTheme.display(tall ? 26 : 23))
                .lineLimit(2)
                .minimumScaleFactor(0.8)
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
                if let left = book.remaining {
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
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .padding(.bottom, 14)
    }

    // MARK: Pieces

    /// "Continue · 38%": opens the book (the reader, when the file is on this phone).
    private func continueButton(_ book: WidgetSnapshot.Book, compact: Bool) -> some View {
        Link(destination: AuroraLink.book(book.bookId)) {
            Text(compact ? "Continue" : "Continue · \(book.percentText)")
                .font(.system(size: compact ? 12 : 13, weight: .semibold))
                .foregroundStyle(Color(red: 26 / 255, green: 21 / 255, blue: 18 / 255))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, compact ? 11 : 14)
                .frame(height: compact ? 30 : 34)
                .background(Capsule().fill(WidgetTheme.ink))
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
                    Circle()
                        .trim(from: 0, to: today.fraction)
                        .stroke(WidgetTheme.aurora, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                }
                .frame(width: 28, height: 28)
                VStack(alignment: .leading, spacing: 1) {
                    Text(today.closed ? "Goal done" : "\(today.target - today.value) pages to go")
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
                            .fill(day.isActive ? WidgetTheme.accent : Color.clear)
                            .overlay(
                                Circle().strokeBorder(day.isActive ? WidgetTheme.accent : WidgetTheme.ink.opacity(isToday ? 0.8 : 0.35),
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

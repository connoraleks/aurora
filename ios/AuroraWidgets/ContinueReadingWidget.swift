import SwiftUI
import WidgetKit

/// The current book: cover, progress and time left. Tapping opens it in Aurora.
struct ContinueReadingWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "ContinueReading", intent: ContinueReadingIntent.self, provider: ContinueReadingProvider()) { entry in
            ContinueReadingView(entry: entry)
                .environment(\.widgetPalette, entry.palette)
                .containerBackground(for: .widget) { BackdropView(backdrop: entry.backdrop, book: entry.book, theme: entry.theme) }
        }
        .configurationDisplayName("Continue reading")
        .description("Your current book, how far along you are, and how long is left.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryInline, .accessoryRectangular])
    }
}

struct ContinueReadingView: View {
    let entry: SnapshotEntry
    /// Set to draw a size outside a widget (the preview renderer); nil follows the widget.
    var size: WidgetFamily?
    @Environment(\.widgetFamily) private var widgetFamily

    private var family: WidgetFamily { size ?? widgetFamily }

    var body: some View {
        Group {
            if let book = entry.book {
                switch family {
                case .systemSmall: small(book)
                case .systemMedium: medium(book)
                case .systemLarge: large(book)
                case .accessoryInline: inline(book)
                case .accessoryRectangular: rectangular(book)
                default: medium(book)
                }
            } else {
                empty
            }
        }
        .foregroundStyle(WidgetTheme.ink)
        .widgetURL(entry.book.map { AuroraLink.book($0.bookId) } ?? AuroraLink.home)
    }

    // MARK: Home Screen

    private func small(_ book: WidgetSnapshot.Book) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top) {
                WidgetCover(book: book, width: 54)
                Spacer(minLength: 4)
                LogButton(book: book, entry: entry, compact: true)
            }
            Spacer(minLength: 6)
            Text(book.title)
                .font(WidgetTheme.display(13))
                .lineLimit(1)
            HStack(spacing: 4) {
                Text(book.percentText).fontWeight(.semibold)
                if let remaining = book.remaining {
                    Text("· \(remaining)").foregroundStyle(WidgetTheme.inkMuted)
                }
            }
            .font(.system(size: 11))
            .lineLimit(1)
            .padding(.top, 2)
            AuroraBar(percent: book.percent).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func medium(_ book: WidgetSnapshot.Book) -> some View {
        HStack(alignment: .top, spacing: 14) {
            WidgetCover(book: book, width: 78)
            details(book, titleSize: 18, titleLines: 1)
        }
    }

    private func large(_ book: WidgetSnapshot.Book) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                WidgetCover(book: book, width: 112)
                details(book, titleSize: 22)
            }
            .frame(height: 176)
            if !entry.otherBooks.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("ALSO READING")
                        .font(WidgetTheme.overline)
                        .tracking(1.2)
                        .foregroundStyle(WidgetTheme.inkMuted)
                    ForEach(entry.otherBooks.prefix(3)) { other in
                        HStack(spacing: 10) {
                            Link(destination: AuroraLink.book(other.bookId)) { row(other) }
                            LogButton(book: other, entry: entry, compact: true)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func details(_ book: WidgetSnapshot.Book, titleSize: CGFloat, titleLines: Int = 2) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("READING NOW")
                    .font(WidgetTheme.overline)
                    .tracking(1.2)
                    .foregroundStyle(WidgetTheme.inkMuted)
                Spacer(minLength: 4)
                StreakChip(streak: entry.streak)
            }
            Text(book.title)
                .font(WidgetTheme.display(titleSize))
                .lineLimit(titleLines)
                .minimumScaleFactor(0.85)
            if !book.authorLine.isEmpty {
                Text(book.authorLine)
                    .font(.caption)
                    .foregroundStyle(WidgetTheme.inkMuted)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack {
                Text(book.percentText).fontWeight(.semibold)
                Spacer()
                if let detail = book.finishText ?? book.remaining {
                    Text(detail).foregroundStyle(WidgetTheme.inkMuted).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
            .font(.system(size: 11))
            AuroraBar(percent: book.percent).padding(.top, 2)
            HStack(spacing: 6) {
                LogButton(book: book, entry: entry)
                if entry.undo?.entryId != book.id {
                    logMore(book)
                }
            }
            .padding(.top, 8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Opens the book's page in the app, for an exact page or time.
    private func logMore(_ book: WidgetSnapshot.Book) -> some View {
        Link(destination: AuroraLink.book(book.bookId)) {
            Text("Log…")
                .font(.system(size: 12, weight: .semibold))
                .padding(.horizontal, 12)
                .frame(height: 28)
                .background(Capsule().fill(Color.white.opacity(0.14)))
        }
    }

    private func row(_ book: WidgetSnapshot.Book) -> some View {
        HStack(spacing: 10) {
            WidgetCover(book: book, width: 26, radius: 3)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(book.title).font(.subheadline.weight(.medium)).lineLimit(1)
                    Spacer()
                    Text(book.percentText).font(.caption).foregroundStyle(WidgetTheme.inkMuted)
                }
                AuroraBar(percent: book.percent, height: 3)
            }
        }
    }

    // MARK: Lock Screen

    private func inline(_ book: WidgetSnapshot.Book) -> some View {
        Label("\(book.title) · \(book.percentText)", systemImage: "book.fill")
    }

    private func rectangular(_ book: WidgetSnapshot.Book) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(book.title).font(.headline).lineLimit(1).widgetAccentable()
            Text([book.percentText, book.remaining].compactMap { $0 }.joined(separator: " · "))
                .font(.caption)
                .lineLimit(1)
            ProgressView(value: min(max(book.percent, 0), 100), total: 100)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Empty

    @ViewBuilder private var empty: some View {
        switch family {
        case .accessoryInline:
            Label("Nothing on the go", systemImage: "book")
        case .accessoryRectangular:
            VStack(alignment: .leading) {
                Text("Book Worms").font(.headline)
                Text(entry.isSetUp ? "Start a book to see it here" : "Open Book Worms to set up").font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        default:
            SetupNote(text: entry.isSetUp ? "Nothing on the go. Start a book in Book Worms." : "Open Book Worms to see your reading here.")
        }
    }
}

#Preview("Small", as: .systemSmall) {
    ContinueReadingWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Medium", as: .systemMedium) {
    ContinueReadingWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Large", as: .systemLarge) {
    ContinueReadingWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Lock Screen", as: .accessoryRectangular) {
    ContinueReadingWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

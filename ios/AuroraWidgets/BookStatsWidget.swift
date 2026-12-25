import AppIntents
import SwiftUI
import WidgetKit

/// Your current book next to your stats: streak, this week's reading and the yearly goal.
/// For looking, not logging: nothing here changes your progress. A tap opens the book (or the
/// Stats page, from the stats on the bigger sizes).
struct BookStatsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "BookStats", intent: ShowBookIntent.self, provider: BookStatsProvider()) { entry in
            BookStatsView(entry: entry)
                .widgetColors(entry.palette)
                .containerBackground(for: .widget) { BackdropView(backdrop: entry.backdrop, book: entry.book, theme: entry.theme) }
        }
        .configurationDisplayName("Book and stats")
        .description("Your current book with your streak, this week's reading and your yearly goal.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

/// Book and stats can be pinned to one book; left alone it follows the book you're reading now.
struct ShowBookIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Book and stats"
    static var description = IntentDescription("Show one book, or whatever you're reading now.")

    @Parameter(title: "Book")
    var book: BookEntity?

    @Parameter(title: "Background", default: .cover)
    var background: WidgetBackdrop
}

struct BookStatsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .sample)
    }

    func snapshot(for configuration: ShowBookIntent, in context: Context) async -> SnapshotEntry {
        let snapshot = WidgetStore.read()
        let useSample = context.isPreview && (snapshot?.reading.isEmpty ?? true)
        return SnapshotEntry(date: Date(), snapshot: useSample ? .sample : snapshot, selectedBookId: configuration.book?.id,
                             backdrop: configuration.background, theme: configuration.background == .theme ? WidgetStore.readTheme() : nil)
    }

    func timeline(for configuration: ShowBookIntent, in context: Context) async -> Timeline<SnapshotEntry> {
        WidgetTimes.timeline(selectedBookId: configuration.book?.id, backdrop: configuration.background)
    }
}

// MARK: - The three stats

/// One stat as the widget shows it: "12" over "day streak", or "12 days" on one line.
struct WidgetStat: Identifiable {
    let id: String
    let symbol: String
    let tint: Color
    /// "12", "84", "2h 10m", "18".
    let value: String
    /// "day streak", "pages this week", "of 24 books".
    let caption: String
    /// "12 days", "84 pages", "18 of 24": the whole stat where there is one line for it.
    let compact: String
    /// "12", "84", "18/24": the stat beside its symbol where even that is too wide.
    let short: String
    /// "days", "this week", "of 24": the caption where the full one doesn't fit.
    let shortCaption: String
    let spoken: String
}

extension SnapshotEntry {
    /// The week as it stands on this entry's day (nil until the app has written daily totals).
    var week: WidgetSnapshot.Week? { snapshot?.week(on: date) }

    /// The yearly goal, while it is still this year's.
    var goal: WidgetSnapshot.Goal? {
        guard let goal = snapshot?.goal, goal.target > 0,
              goal.year == Calendar.current.component(.year, from: date) else { return nil }
        return goal
    }

    /// Streak, this week, yearly goal: whichever of them the snapshot can show.
    func stats(_ palette: WidgetPalette) -> [WidgetStat] {
        var stats: [WidgetStat] = []
        if let streak {
            let current = streak.current
            let lit = current > 0 && !streak.atRisk
            let days = current == 1 ? "day" : "days"
            stats.append(.init(
                id: "streak", symbol: lit ? "flame.fill" : "flame", tint: lit ? palette.accent : palette.inkMuted,
                value: "\(current)", caption: "day streak", compact: "\(current) \(days)", short: "\(current)", shortCaption: days,
                spoken: streak.atRisk && current > 0 ? "\(current)-day streak, read today to keep it" : "\(current)-day streak"
            ))
        }
        if let week {
            let headline = week.headline
            let symbol = headline.unit == "listened" ? "headphones" : headline.unit.hasPrefix("day") ? "calendar" : "book.pages"
            stats.append(.init(
                id: "week", symbol: symbol, tint: palette.week,
                value: headline.value, caption: headline.unit == "listened" ? "listened this week" : "\(headline.unit) this week",
                compact: headline.unit == "listened" ? headline.value : "\(headline.value) \(headline.unit)",
                short: headline.value, shortCaption: "this week",
                spoken: "This week: \(week.summary)"
            ))
        } else if let ring = rings.first(where: { $0.key == "week" }) {
            let days = ring.value == 1 ? "day" : "days"
            stats.append(.init(id: "week", symbol: "calendar", tint: palette.week, value: "\(ring.value)",
                               caption: "\(days) this week", compact: "\(ring.value) \(days)", short: "\(ring.value)", shortCaption: "this week", spoken: "\(ring.value) \(days) read this week"))
        }
        if let goal {
            stats.append(.init(
                id: "goal", symbol: "target", tint: palette.auroraColors[1],
                // A books goal shows its count; pages and hours run to thousands, so they show a percent.
                value: goal.headline, caption: "of \(goal.shortTarget) \(goal.unitName(goal.target))",
                compact: goal.countsBooks ? "\(goal.finished) of \(goal.target)" : "\(goal.percent)% of \(goal.shortTarget)",
                short: goal.countsBooks ? "\(goal.finished)/\(goal.target)" : "\(goal.percent)%", shortCaption: "of \(goal.shortTarget)",
                spoken: goal.spoken
            ))
        }
        return stats
    }
}

// MARK: - Views

struct BookStatsView: View {
    let entry: SnapshotEntry
    /// Set to draw a size outside a widget (the preview renderer); nil follows the widget.
    var size: WidgetFamily?
    @Environment(\.widgetFamily) private var widgetFamily
    @Environment(\.widgetPalette) private var palette

    private var family: WidgetFamily { size ?? widgetFamily }
    private var stats: [WidgetStat] { entry.stats(palette) }
    private var bookLink: URL { entry.book.map { AuroraLink.book($0.bookId) } ?? AuroraLink.home }

    var body: some View {
        Group {
            switch family {
            case .accessoryInline: inline
            case .accessoryRectangular: rectangular
            case .systemSmall: small
            case .systemLarge: large
            default: medium
            }
        }
        .foregroundStyle(palette.ink)
        .multilineTextAlignment(.leading)
        .widgetURL(bookLink)
    }

    // MARK: Small

    @ViewBuilder private var small: some View {
        if !entry.isSetUp {
            SetupNote()
        } else {
            GeometryReader { geo in
                // The cover takes the height the title and bar leave, so the smallest phones keep
                // room for the stats beside it.
                let coverWidth = min(50, max(40, ((geo.size.height - 46) / 1.5).rounded(.down)))
                let stats = self.stats
                VStack(alignment: .leading, spacing: 0) {
                    HStack(alignment: .top, spacing: 8) {
                        if let book = entry.book {
                            WidgetCover(book: book, width: coverWidth)
                        }
                        // Three stats spread down the cover's height; fewer sit at the top.
                        VStack(alignment: .leading, spacing: stats.count >= 3 && entry.book != nil ? 0 : 9) {
                            ForEach(Array(stats.enumerated()), id: \.element.id) { index, stat in
                                if index > 0, stats.count >= 3, entry.book != nil { Spacer(minLength: 2) }
                                compactRow(stat)
                            }
                        }
                        .padding(.vertical, 2)
                        // A set height, not a maximum: the Spacer below would otherwise take half.
                        .frame(height: entry.book == nil ? nil : coverWidth * 1.5, alignment: .top)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Spacer(minLength: 6)
                    if let book = entry.book {
                        Text(book.title)
                            .font(WidgetTheme.display(13))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        HStack(spacing: 6) {
                            Text(book.percentText)
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                            AuroraBar(percent: book.percent)
                        }
                        .padding(.top, 4)
                        .accessibilityElement()
                        .accessibilityLabel("\(book.percentText) read")
                    } else {
                        nothingOnTheGo
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    /// "(flame) 12 days", or "(flame) 12" where the words don't fit.
    private func compactRow(_ stat: WidgetStat) -> some View {
        HStack(spacing: 4) {
            Image(systemName: stat.symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(stat.tint)
                .frame(width: 12)
                .widgetAccentable()
            ViewThatFits(in: .horizontal) {
                Text(stat.compact)
                Text(stat.short).minimumScaleFactor(0.7)
            }
            .font(.system(size: 12, weight: .semibold))
            .monospacedDigit()
            .lineLimit(1)
        }
        .accessibilityElement()
        .accessibilityLabel(stat.spoken)
    }

    private var nothingOnTheGo: some View {
        Text("Nothing on the go. Start a book in Book Worms.")
            .font(.caption)
            .foregroundStyle(palette.inkMuted)
            .lineLimit(3)
            .minimumScaleFactor(0.85)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: Medium

    @ViewBuilder private var medium: some View {
        if !entry.isSetUp {
            SetupNote()
        } else {
            HStack(alignment: .top, spacing: 14) {
                if let book = entry.book {
                    Link(destination: bookLink) { WidgetCover(book: book, width: 70) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    if let book = entry.book {
                        Link(destination: bookLink) { bookDetails(book, titleSize: 17, titleLines: 1) }
                    } else {
                        nothingOnTheGo
                    }
                    Spacer(minLength: 8)
                    Link(destination: AuroraLink.stats) {
                        // Full captions ("pages this week") where all three fit, else short ones.
                        ViewThatFits(in: .horizontal) {
                            statColumns(short: false)
                            statColumns(short: true)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }

    /// Title, author, then "41%  ·  Done by Saturday" over the bar.
    private func bookDetails(_ book: WidgetSnapshot.Book, titleSize: CGFloat, titleLines: Int, overline: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            if overline {
                Text("READING NOW")
                    .font(WidgetTheme.overline)
                    .tracking(1.2)
                    .foregroundStyle(palette.inkMuted)
                    .padding(.bottom, 1)
            }
            Text(book.title)
                .font(WidgetTheme.display(titleSize))
                .lineLimit(titleLines)
                .minimumScaleFactor(0.85)
            if !book.authorLine.isEmpty {
                Text(book.authorLine)
                    .font(.caption)
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)
            }
            if overline { Spacer(minLength: 4) }
            HStack {
                Text(book.percentText).fontWeight(.semibold).monospacedDigit().layoutPriority(1)
                Spacer(minLength: 6)
                // "Done by Saturday at your pace" where there's room (Large), else shorter.
                ViewThatFits(in: .horizontal) {
                    ForEach(progressNotes(book, estimate: overline), id: \.self) { Text($0) }
                }
                .foregroundStyle(palette.inkMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .font(.system(size: 11))
            .padding(.top, overline ? 0 : 5)
            AuroraBar(percent: book.percent).padding(.top, 2)
        }
        // Set here, inside the Link: a Link centres the lines of wrapped text in its label.
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What goes beside the percent, longest first: the finish estimate, the same without
    /// "at your pace", then what's left.
    private func progressNotes(_ book: WidgetSnapshot.Book, estimate: Bool) -> [String] {
        var notes: [String] = []
        if estimate, let finish = book.finishText {
            notes.append(finish)
            let short = finish.replacingOccurrences(of: " at your pace", with: "")
            if short != finish { notes.append(short) }
        }
        if let remaining = book.remaining { notes.append(remaining) }
        return notes
    }

    /// The stats in a row under the book. With full captions each takes the width it needs;
    /// with short ones they share the row and shrink before they cut off.
    private func statColumns(short: Bool) -> some View {
        HStack(alignment: .top, spacing: short ? 8 : 16) {
            ForEach(stats) { stat in
                if short {
                    statColumn(stat, short: true).frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    statColumn(stat, short: false).fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func statColumn(_ stat: WidgetStat, short: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: stat.symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(stat.tint)
                    .widgetAccentable()
                Text(stat.value)
                    .font(.system(size: 16, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Text(short ? stat.shortCaption : stat.caption)
                .font(.system(size: 10))
                .foregroundStyle(palette.inkMuted)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .accessibilityElement()
        .accessibilityLabel(stat.spoken)
    }

    // MARK: Large

    @ViewBuilder private var large: some View {
        if !entry.isSetUp {
            SetupNote()
        } else {
            GeometryReader { geo in
                // Shorter widgets (smaller phones) get a smaller cover, so the week keeps its bars.
                let coverWidth: CGFloat = geo.size.height < 300 ? 66 : 84
                VStack(alignment: .leading, spacing: 12) {
                    if let book = entry.book {
                        Link(destination: bookLink) {
                            HStack(alignment: .top, spacing: 14) {
                                WidgetCover(book: book, width: coverWidth)
                                bookDetails(book, titleSize: coverWidth < 80 ? 18 : 21, titleLines: 2, overline: true)
                            }
                            .frame(height: coverWidth * 1.5)
                        }
                    } else {
                        nothingOnTheGo
                    }
                    Link(destination: AuroraLink.stats) {
                        VStack(spacing: 10) {
                            if let week = entry.week {
                                weekCard(week)
                            }
                            HStack(spacing: 10) {
                                ForEach(stats.filter { $0.id != "week" || entry.week == nil }) { statTile($0) }
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    /// "THIS WEEK  84 pages" over a bar for each of the last seven days.
    private func weekCard(_ week: WidgetSnapshot.Week) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("THIS WEEK")
                    .font(WidgetTheme.overline)
                    .tracking(1.2)
                    .foregroundStyle(palette.inkMuted)
                Spacer(minLength: 6)
                Text(week.summary)
                    .font(.system(size: 12, weight: .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            WidgetWeekBars(week: week)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(tile)
        .accessibilityElement()
        .accessibilityLabel("This week: \(week.summary)")
    }

    private func statTile(_ stat: WidgetStat) -> some View {
        HStack(spacing: 8) {
            Image(systemName: stat.symbol)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(stat.tint)
                .frame(width: 21)
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 0) {
                // "12 day streak", or "12 days" in a narrow tile.
                ViewThatFits(in: .horizontal) {
                    tileHeadline(stat.value, stat.caption)
                    tileHeadline(stat.value, stat.shortCaption).minimumScaleFactor(0.75)
                }
                .lineLimit(1)
                if let note = tileNote(stat) {
                    Text(note)
                        .font(.system(size: 10))
                        .foregroundStyle(palette.inkMuted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity)
        .frame(height: 50)
        .background(tile)
        .accessibilityElement()
        .accessibilityLabel(stat.spoken)
    }

    private func tileHeadline(_ value: String, _ caption: String) -> Text {
        Text(value).font(.system(size: 18, weight: .semibold)).monospacedDigit()
            + Text(" " + caption).font(.system(size: 11)).foregroundStyle(palette.inkMuted)
    }

    /// The small line under a tile's number: a nudge for the streak, the pace for the goal.
    private func tileNote(_ stat: WidgetStat) -> String? {
        switch stat.id {
        case "streak":
            let current = entry.streak?.current ?? 0
            if current == 0 { return "Read today to start one" }
            if entry.streak?.atRisk ?? false { return "Read today to keep it" }
            guard let longest = entry.snapshot?.streak?.longest else { return nil }
            return longest > current ? "Longest: \(longest) days" : "Your longest yet"
        case "goal":
            return entry.goal?.paceText
        default:
            return nil
        }
    }

    private var tile: some View {
        RoundedRectangle(cornerRadius: 14, style: .continuous).fill(palette.tile)
    }

    // MARK: Lock Screen

    @ViewBuilder private var inline: some View {
        if let book = entry.book {
            let streak = entry.streak?.current ?? 0
            Label(streak > 0 ? "\(book.percentText) · \(streak)-day streak" : "\(book.title) · \(book.percentText)", systemImage: "book.fill")
        } else {
            Label("Nothing on the go", systemImage: "book")
        }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let book = entry.book {
                Text(book.title).font(.headline).lineLimit(1).widgetAccentable()
                LockBar(percent: book.percent).padding(.vertical, 2)
                lockLine(lead: book.percentText)
            } else {
                Text("Book Worms").font(.headline).widgetAccentable()
                if entry.isSetUp {
                    lockLine(lead: nil)
                } else {
                    Text("Open Book Worms to set up").font(.caption)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// "41%  (flame) 12  (pages) 84  (target) 18/24": one piece of text, so it shrinks together.
    private func lockLine(lead: String?) -> some View {
        var line = Text(lead ?? "").fontWeight(.semibold)
        for (index, stat) in stats.enumerated() {
            if index > 0 || lead != nil { line = line + Text("  ") }
            line = line + Text(Image(systemName: stat.symbol)).font(.system(size: 10, weight: .semibold)) + Text(" " + stat.short)
        }
        return line
            .font(.caption)
            .monospacedDigit()
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .accessibilityLabel(([lead.map { "\($0) read" }] + stats.map(\.spoken)).compactMap { $0 }.joined(separator: ". "))
    }
}

/// The Lock Screen's progress bar: plain shapes, so it takes the Lock Screen's own tint.
struct LockBar: View {
    /// 0–100.
    let percent: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.primary.opacity(0.3))
                Capsule()
                    .fill(.primary)
                    .frame(width: max(5, geo.size.width * min(max(percent, 0), 100) / 100))
                    .widgetAccentable()
            }
        }
        .frame(height: 5)
    }
}

/// A bar for each of the last seven days, today's in the aurora colours (the app's WeekBars, small).
struct WidgetWeekBars: View {
    let week: WidgetSnapshot.Week
    @Environment(\.widgetPalette) private var palette

    var body: some View {
        let top = max(1, week.days.map(\.effort).max() ?? 1)
        let today = week.days.last?.date
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(week.days, id: \.date) { day in
                let isToday = day.date == today
                VStack(spacing: 4) {
                    GeometryReader { geo in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            if day.effort > 0 {
                                UnevenRoundedRectangle(topLeadingRadius: 5, bottomLeadingRadius: 2, bottomTrailingRadius: 2, topTrailingRadius: 5)
                                    .fill(isToday ? AnyShapeStyle(LinearGradient(colors: palette.auroraColors.reversed(), startPoint: .bottom, endPoint: .top))
                                        : AnyShapeStyle(palette.ink.opacity(0.42)))
                                    .frame(height: max(5, geo.size.height * day.effort / top))
                                    .widgetAccentable(isToday)
                            } else {
                                Capsule().fill(palette.track).frame(height: 3)
                            }
                        }
                        .frame(maxWidth: 24)
                        .frame(maxWidth: .infinity)
                    }
                    Text(Self.letter(day.date))
                        .font(.system(size: 10, weight: isToday ? .bold : .regular))
                        .foregroundStyle(isToday ? (palette.isThemed ? palette.ink : palette.accent) : palette.inkMuted)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(minHeight: 34, maxHeight: .infinity)
    }

    /// "M", "T", "W" for a YYYY-MM-DD day.
    static func letter(_ day: String) -> String {
        guard let date = WidgetSnapshot.Streak.dayFormatter.date(from: day) else { return "" }
        return letterFormatter.string(from: date)
    }

    private static let letterFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US")
        f.dateFormat = "EEEEE"
        return f
    }()
}

#Preview("Book and stats small", as: .systemSmall) {
    BookStatsWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Book and stats medium", as: .systemMedium) {
    BookStatsWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Book and stats large", as: .systemLarge) {
    BookStatsWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Book and stats lock", as: .accessoryRectangular) {
    BookStatsWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

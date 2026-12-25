import AppIntents
import SwiftUI
import WidgetKit

/// Today's rings (pages today, reading days this week, streak), with a gentle "read today" note
/// when the streak still needs today. Readers asked for a streak on the Home Screen most of all.
struct TodayRingsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "TodayRings", intent: StatsBackgroundIntent.self, provider: StatsBackgroundProvider()) { entry in
            TodayRingsView(entry: entry)
                .widgetColors(entry.palette)
                .containerBackground(for: .widget) { StatsBackdropView(entry: entry) }
        }
        .configurationDisplayName("Today's rings")
        .description("Pages today, reading days this week, and your streak.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

/// What Edit Widget offers on Today's rings and Reading goal, which had no settings before: Black is
/// how they always looked. The names are the other widgets' (see `WidgetBackdrop`).
enum StatsBackground: String, AppEnum {
    case black, clear, night, theme

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Background"
    static var caseDisplayRepresentations: [StatsBackground: DisplayRepresentation] = [
        .black: "Black",
        .clear: "Smoked glass",
        .night: "Night glow",
        .theme: "My app theme",
    ]

    /// Nil for black.
    var backdrop: WidgetBackdrop? {
        switch self {
        case .black: nil
        case .clear: .clear
        case .night: .night
        case .theme: .theme
        }
    }
}

struct StatsBackgroundIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Background"
    static var description = IntentDescription("Choose what's behind your reading stats.")

    @Parameter(title: "Background", default: .black)
    var background: StatsBackground
}

/// For Today's rings and Reading goal. Black is an entry's own default (`.cover`), drawn without a book.
struct StatsBackgroundProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snapshot: .sample)
    }

    func snapshot(for configuration: StatsBackgroundIntent, in context: Context) async -> SnapshotEntry {
        let snapshot = WidgetStore.read()
        let useSample = context.isPreview && (snapshot?.reading.isEmpty ?? true)
        let backdrop = configuration.background.backdrop ?? .cover
        return SnapshotEntry(date: Date(), snapshot: useSample ? .sample : snapshot, backdrop: backdrop,
                             theme: backdrop == .theme ? WidgetStore.readTheme() : nil)
    }

    func timeline(for configuration: StatsBackgroundIntent, in context: Context) async -> Timeline<SnapshotEntry> {
        WidgetTimes.timeline(backdrop: configuration.background.backdrop ?? .cover)
    }
}

/// Behind Today's rings and Reading goal. Your book's cover shows only when your app theme is Book cover.
struct StatsBackdropView: View {
    let entry: SnapshotEntry

    var body: some View {
        BackdropView(backdrop: entry.backdrop, book: entry.backdrop == .theme ? entry.book : nil, theme: entry.theme)
    }
}

extension SnapshotEntry {
    /// The rings as they stand on this entry's day: a new day starts today's ring at zero.
    var rings: [WidgetSnapshot.Ring] {
        guard var rings = snapshot?.rings, !rings.isEmpty else { return [] }
        let today = WidgetSnapshot.Streak.dayFormatter.string(from: date)
        let stale = snapshot?.streak?.day != today
        for i in rings.indices {
            if rings[i].key == "today", stale {
                rings[i].value = 0
            }
            if rings[i].key == "streak", let streak {
                rings[i].value = streak.current
            }
        }
        return rings
    }

    /// One line under the rings. Neutral wording: a nudge, never a telling-off.
    var ringsNote: String {
        let today = rings.first { $0.key == "today" }
        if let streak, streak.atRisk, streak.current > 0 {
            return "Read today to keep your \(streak.current)-day streak"
        }
        if let today, today.value == 0 {
            return (streak?.current ?? 0) > 0 ? "Nothing logged yet today" : "Read today to start a streak"
        }
        if let today, today.closed {
            return "Today's goal done"
        }
        return today.map { "\($0.value) of \($0.target) pages today" } ?? ""
    }
}

enum RingColors {
    static func color(_ key: String, _ palette: WidgetPalette) -> Color {
        switch key {
        case "today": palette.accent
        case "week": palette.week
        // Coral, as the app's streak ring on Night (DailyRing.color): amber is Today's.
        default: palette.streak
        }
    }
}

/// Concentric rings, outermost first (the app's RingStackView, for widgets).
struct WidgetRings: View {
    let rings: [WidgetSnapshot.Ring]
    var size: CGFloat
    var tinted = false
    @Environment(\.widgetPalette) private var palette

    var body: some View {
        let width = max(4, (size / 9).rounded())
        let gap = max(2, (width / 4).rounded())
        ZStack {
            ForEach(Array(rings.enumerated()), id: \.offset) { index, ring in
                let inset = CGFloat(index) * (width + gap) + width / 2
                if size / 2 - inset > width / 2 {
                    let color = tinted ? Color.primary : RingColors.color(ring.key, palette)
                    Circle().stroke(color.opacity(0.2), lineWidth: width).padding(inset)
                    Circle()
                        .trim(from: 0, to: ring.fraction)
                        .stroke(color, style: StrokeStyle(lineWidth: width, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(inset)
                        .widgetAccentable()
                }
            }
        }
        .frame(width: size, height: size)
        .accessibilityElement()
        .accessibilityLabel(rings.map { "\($0.label): \($0.caption)" }.joined(separator: ". "))
    }
}

struct TodayRingsView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetPalette) private var palette

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular: circular
            case .accessoryRectangular: rectangular
            default: small
            }
        }
        .widgetURL(AuroraLink.stats)
    }

    @ViewBuilder private var small: some View {
        if entry.rings.isEmpty {
            SetupNote(text: entry.isSetUp ? "Log some reading to start your rings." : "Open Book Worms to see your rings.")
                .foregroundStyle(palette.ink)
        } else {
            VStack(spacing: 8) {
                WidgetRings(rings: entry.rings, size: 92)
                HStack(spacing: 8) {
                    ForEach(entry.rings, id: \.key) { ring in
                        let color = RingColors.color(ring.key, palette)
                        if palette.isThemed {
                            // Your colors can be too close to the page for words this small: a dot has the color.
                            HStack(spacing: 3) {
                                Circle().fill(color).frame(width: 5, height: 5)
                                Text(shortValue(ring)).foregroundStyle(palette.ink)
                            }
                        } else {
                            Text(shortValue(ring)).foregroundStyle(color)
                        }
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                Text(entry.ringsNote)
                    .font(.system(size: 10))
                    .foregroundStyle(palette.inkMuted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func shortValue(_ ring: WidgetSnapshot.Ring) -> String {
        switch ring.key {
        case "today": "\(ring.value)/\(ring.target)p"
        case "week": "\(ring.value)/\(ring.target)d"
        default: "\(ring.value)d"
        }
    }

    @ViewBuilder private var circular: some View {
        if entry.rings.isEmpty {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "book")
            }
        } else {
            WidgetRings(rings: entry.rings, size: 54, tinted: true)
        }
    }

    private var rectangular: some View {
        HStack(spacing: 8) {
            if !entry.rings.isEmpty {
                WidgetRings(rings: entry.rings, size: 44, tinted: true)
            }
            VStack(alignment: .leading, spacing: 1) {
                if let streak = entry.streak, streak.current > 0 {
                    Label("\(streak.current)-day streak", systemImage: "flame.fill")
                        .font(.headline)
                        .widgetAccentable()
                } else {
                    Text("Reading").font(.headline)
                }
                Text(entry.ringsNote)
                    .font(.caption)
                    .lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview("Rings", as: .systemSmall) {
    TodayRingsWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Rings lock", as: .accessoryRectangular) {
    TodayRingsWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

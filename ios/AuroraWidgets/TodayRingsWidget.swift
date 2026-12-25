import SwiftUI
import WidgetKit

/// Today's rings (pages today, reading days this week, streak), with a gentle "read today" note
/// when the streak still needs today. Readers asked for a streak on the Home Screen most of all.
struct TodayRingsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TodayRings", provider: SnapshotProvider()) { entry in
            TodayRingsView(entry: entry)
                .containerBackground(for: .widget) { NightBackground() }
        }
        .configurationDisplayName("Today's rings")
        .description("Pages today, reading days this week, and your streak.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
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
    static func color(_ key: String) -> Color {
        switch key {
        case "today": WidgetTheme.accent
        case "week": Color(red: 0.36, green: 0.69, blue: 0.45)
        // Coral, as the app's streak ring on Night (DailyRing.color): amber is Today's.
        default: Color(red: 242 / 255, green: 139 / 255, blue: 125 / 255)
        }
    }
}

/// Concentric rings, outermost first (the app's RingStackView, for widgets).
struct WidgetRings: View {
    let rings: [WidgetSnapshot.Ring]
    var size: CGFloat
    var tinted = false

    var body: some View {
        let width = max(4, (size / 9).rounded())
        let gap = max(2, (width / 4).rounded())
        ZStack {
            ForEach(Array(rings.enumerated()), id: \.offset) { index, ring in
                let inset = CGFloat(index) * (width + gap) + width / 2
                if size / 2 - inset > width / 2 {
                    let color = tinted ? Color.primary : RingColors.color(ring.key)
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
                .foregroundStyle(WidgetTheme.ink)
        } else {
            VStack(spacing: 8) {
                WidgetRings(rings: entry.rings, size: 92)
                HStack(spacing: 8) {
                    ForEach(entry.rings, id: \.key) { ring in
                        Text(shortValue(ring))
                            .foregroundStyle(RingColors.color(ring.key))
                    }
                }
                .font(.system(size: 11, weight: .semibold))
                .monospacedDigit()
                Text(entry.ringsNote)
                    .font(.system(size: 10))
                    .foregroundStyle(WidgetTheme.inkMuted)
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

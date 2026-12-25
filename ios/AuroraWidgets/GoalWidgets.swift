import SwiftUI
import WidgetKit

/// The yearly goal (books, pages or hours) as a ring, with the streak underneath.
struct ReadingGoalWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "ReadingGoal", intent: StatsBackgroundIntent.self, provider: StatsBackgroundProvider()) { entry in
            ReadingGoalView(entry: entry)
                .widgetColors(entry.palette)
                .containerBackground(for: .widget) { StatsBackdropView(entry: entry) }
        }
        .configurationDisplayName("Reading goal")
        .description("How far along this year's goal you are, plus your streak.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct ReadingGoalView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetPalette) private var palette

    var body: some View {
        Group {
            if family == .accessoryCircular {
                circular
            } else {
                small
            }
        }
        .widgetURL(AuroraLink.goals)
    }

    @ViewBuilder private var circular: some View {
        if let goal = entry.snapshot?.goal, goal.target > 0 {
            Gauge(value: Double(min(goal.finished, goal.target)), in: 0 ... Double(goal.target)) {
                Image(systemName: "book.fill")
            } currentValueLabel: {
                Text(goal.headline)
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .accessibilityLabel("Reading goal")
            .accessibilityValue(goal.spoken)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "target")
            }
        }
    }

    private var small: some View {
        VStack(spacing: 8) {
            if let goal = entry.snapshot?.goal, goal.target > 0 {
                ZStack {
                    Circle().stroke(palette.track, lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: min(Double(goal.finished) / Double(goal.target), 1))
                        .stroke(
                            AngularGradient(colors: palette.auroraColors + [palette.auroraColors[0]], center: .center),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                    VStack(spacing: 0) {
                        Text(goal.headline).font(WidgetTheme.display(goal.countsBooks ? 26 : 22))
                        Text(goal.ofTarget).font(.system(size: 10)).foregroundStyle(palette.inkMuted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .padding(.horizontal, 12)
                    .accessibilityElement()
                    .accessibilityLabel(goal.spoken)
                }
                .frame(width: 86, height: 86)
                footer(goal)
            } else if entry.isSetUp {
                SetupNote(text: "Tap to set a yearly goal in Book Worms.")
            } else {
                SetupNote()
            }
        }
        .foregroundStyle(palette.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func footer(_ goal: WidgetSnapshot.Goal) -> some View {
        if let streak = entry.streak, streak.current > 0 {
            HStack(spacing: 3) {
                Image(systemName: "flame.fill").foregroundStyle(palette.accent)
                Text("\(streak.current)-day").fontWeight(.semibold)
                Text(streak.atRisk ? "· read today" : "streak").foregroundStyle(palette.inkMuted)
            }
            .font(.system(size: 11))
            .lineLimit(1)
        } else {
            Text(goal.paceText)
                .font(.system(size: 11))
                .foregroundStyle(palette.inkMuted)
                .lineLimit(2)
                .multilineTextAlignment(.center)
        }
    }
}

/// The reading streak, for the Lock Screen.
struct ReadingStreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ReadingStreak", provider: SnapshotProvider()) { entry in
            ReadingStreakView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("Reading streak")
        .description("Days in a row you've read. Flags when today still needs a page.")
        .supportedFamilies([.accessoryCircular, .accessoryInline])
    }
}

struct ReadingStreakView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    private var current: Int { entry.streak?.current ?? 0 }
    private var atRisk: Bool { entry.streak?.atRisk ?? false }

    var body: some View {
        Group {
            if family == .accessoryInline {
                if current > 0 {
                    Label(atRisk ? "Read today to keep \(current) \(current == 1 ? "day" : "days")" : "\(current)-day streak", systemImage: "flame.fill")
                } else {
                    Label("Start a streak today", systemImage: "flame")
                }
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    VStack(spacing: 0) {
                        Image(systemName: atRisk || current == 0 ? "flame" : "flame.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .widgetAccentable()
                        Text("\(current)").font(.system(size: 18, weight: .bold, design: .rounded))
                    }
                }
            }
        }
        .widgetURL(AuroraLink.stats)
    }
}

#Preview("Goal", as: .systemSmall) {
    ReadingGoalWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

#Preview("Streak", as: .accessoryCircular) {
    ReadingStreakWidget()
} timeline: {
    SnapshotEntry(date: .now, snapshot: .sample)
}

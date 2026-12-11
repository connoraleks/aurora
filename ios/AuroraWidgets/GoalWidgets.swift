import SwiftUI
import WidgetKit

/// The yearly book goal as a ring, with the streak underneath.
struct ReadingGoalWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ReadingGoal", provider: SnapshotProvider()) { entry in
            ReadingGoalView(entry: entry)
                .containerBackground(for: .widget) { NightBackground() }
        }
        .configurationDisplayName("Reading goal")
        .description("Books finished this year against your goal, plus your streak.")
        .supportedFamilies([.systemSmall, .accessoryCircular])
    }
}

struct ReadingGoalView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        Group {
            if family == .accessoryCircular {
                circular
            } else {
                small
            }
        }
        .widgetURL(AuroraLink.stats)
    }

    @ViewBuilder private var circular: some View {
        if let goal = entry.snapshot?.goal, goal.target > 0 {
            Gauge(value: Double(min(goal.finished, goal.target)), in: 0 ... Double(goal.target)) {
                Image(systemName: "book.fill")
            } currentValueLabel: {
                Text("\(goal.finished)")
            }
            .gaugeStyle(.accessoryCircularCapacity)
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
                    Circle().stroke(WidgetTheme.track, lineWidth: 9)
                    Circle()
                        .trim(from: 0, to: min(Double(goal.finished) / Double(goal.target), 1))
                        .stroke(
                            AngularGradient(colors: WidgetTheme.auroraColors + [WidgetTheme.auroraColors[0]], center: .center),
                            style: StrokeStyle(lineWidth: 9, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .widgetAccentable()
                    VStack(spacing: 0) {
                        Text("\(goal.finished)").font(WidgetTheme.display(26))
                        Text("of \(goal.target)").font(.system(size: 10)).foregroundStyle(WidgetTheme.inkMuted)
                    }
                }
                .frame(width: 86, height: 86)
                footer(goal)
            } else if entry.isSetUp {
                SetupNote(text: "Set a yearly goal in Book Worms' Stats tab.")
            } else {
                SetupNote()
            }
        }
        .foregroundStyle(WidgetTheme.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder private func footer(_ goal: WidgetSnapshot.Goal) -> some View {
        if let streak = entry.streak, streak.current > 0 {
            HStack(spacing: 3) {
                Image(systemName: "flame.fill").foregroundStyle(WidgetTheme.accent)
                Text("\(streak.current)-day").fontWeight(.semibold)
                Text(streak.atRisk ? "· read today" : "streak").foregroundStyle(WidgetTheme.inkMuted)
            }
            .font(.system(size: 11))
            .lineLimit(1)
        } else {
            Text(goal.paceText)
                .font(.system(size: 11))
                .foregroundStyle(WidgetTheme.inkMuted)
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
                    Label(atRisk ? "Read today to keep \(current) days" : "\(current)-day streak", systemImage: "flame.fill")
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

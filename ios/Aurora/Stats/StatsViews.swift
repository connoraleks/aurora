import SwiftUI

enum StatsCopy {
    /// "5-day streak. Read today to keep it going.", mirroring `streakText`.
    static func streak(_ s: ReadingStats.Streaks) -> String {
        if s.current == 0 { return "Log some reading today to start a streak." }
        let days = "\(s.current)-day streak"
        return s.atRisk ? "\(days). Read today to keep it going." : "\(days). Nice."
    }
}

/// Seven bars for the last week, in the aurora gradient.
struct WeekBars: View {
    let days: [ReadingStats.DayActivity]
    let today: String

    var body: some View {
        let max = Swift.max(1, days.map(\.effort).max() ?? 1)
        HStack(alignment: .bottom, spacing: 8) {
            ForEach(days) { day in
                VStack(spacing: 6) {
                    GeometryReader { geo in
                        VStack {
                            Spacer(minLength: 0)
                            Capsule()
                                .fill(day.effort > 0 ? AnyShapeStyle(Theme.auroraVertical) : AnyShapeStyle(Theme.surfaceSunken))
                                .frame(height: day.effort > 0 ? Swift.max(10, geo.size.height * day.effort / max) : 5)
                        }
                    }
                    Text(DateFormatting.weekdayLetter(day.date))
                        .font(.caption2.weight(day.date == today ? .semibold : .regular))
                        .foregroundStyle(day.date == today ? Theme.ink : Theme.inkFaint)
                }
                .accessibilityElement()
                .accessibilityLabel("\(day.date): \(DateFormatting.amount(pages: day.pages, seconds: day.seconds))")
            }
        }
        .frame(height: 120)
    }
}

/// "14 of 24 books" with a ring and the pace line.
struct GoalSummary: View {
    let goal: ReadingStats.GoalPace
    let year: Int

    var body: some View {
        HStack(spacing: 16) {
            ZStack {
                Circle().stroke(Theme.surfaceSunken, lineWidth: 6)
                Circle()
                    .trim(from: 0, to: Double(goal.percent) / 100)
                    .stroke(Theme.aurora, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(goal.percent)%").font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.ink)
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(goal.finished) of \(goal.target) books in \(String(year))")
                    .font(Theme.display(17))
                    .foregroundStyle(Theme.ink)
                Text(goal.description).font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var hint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Overline(label)
            Text(value).font(Theme.display(30)).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
            if let hint { Text(hint).font(.caption).foregroundStyle(Theme.inkMuted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(cornerRadius: 20, padding: 16)
    }
}

/// A year of reading days, GitHub-style, scrolling sideways.
struct ActivityHeatmap: View {
    let weeks: [[ReadingStats.HeatmapCell]]

    private func fill(_ level: Int) -> Color {
        switch level {
        case 0: return Theme.surfaceSunken
        case 1: return Theme.accent.opacity(0.25)
        case 2: return Theme.accent.opacity(0.45)
        case 3: return Theme.accent.opacity(0.7)
        default: return Theme.accent
        }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 8) {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 3) {
                        ForEach(Array(weeks.enumerated()), id: \.offset) { index, week in
                            VStack(spacing: 3) {
                                ForEach(week) { cell in
                                    RoundedRectangle(cornerRadius: 3)
                                        .fill(cell.future ? Color.clear : fill(cell.level))
                                        .frame(width: 12, height: 12)
                                }
                            }
                            .id(index)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(weeks.count - 1, anchor: .trailing) }
            }
            HStack(spacing: 4) {
                Text("Less")
                ForEach(0 ..< 5, id: \.self) { level in
                    RoundedRectangle(cornerRadius: 3).fill(fill(level)).frame(width: 12, height: 12)
                }
                Text("More")
            }
            .font(.caption2)
            .foregroundStyle(Theme.inkFaint)
        }
        .accessibilityElement()
        .accessibilityLabel("Reading activity over the last year")
    }
}

/// Books finished per month this year.
struct MonthBars: View {
    let counts: [Int]
    let currentMonth: Int
    private let labels = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]

    var body: some View {
        let max = Swift.max(1, counts.max() ?? 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(Array(counts.enumerated()), id: \.offset) { index, n in
                VStack(spacing: 4) {
                    Text(n > 0 ? "\(n)" : " ").font(.system(size: 10)).monospacedDigit().foregroundStyle(Theme.inkMuted)
                    GeometryReader { geo in
                        VStack {
                            Spacer(minLength: 0)
                            Capsule()
                                .fill(n > 0 ? Theme.accent : Theme.surfaceSunken)
                                .frame(height: n > 0 ? Swift.max(10, geo.size.height * Double(n) / Double(max)) : 4)
                                .opacity(index > currentMonth ? 0.4 : 1)
                        }
                    }
                    Text(labels[index])
                        .font(.system(size: 10, weight: index == currentMonth ? .semibold : .regular))
                        .foregroundStyle(index == currentMonth ? Theme.ink : Theme.inkFaint)
                }
            }
        }
        .frame(height: 110)
        .accessibilityElement()
        .accessibilityLabel("Books finished each month")
    }
}

/// Half-star rating out of five, from a 1–10 value.
struct Stars: View {
    let rating: Int
    var size: CGFloat = 14

    var body: some View {
        HStack(spacing: 1) {
            ForEach(1 ... 5, id: \.self) { star in
                let filled = rating >= star * 2
                let half = !filled && rating == star * 2 - 1
                Image(systemName: filled ? "star.fill" : half ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(filled || half ? Theme.accent : Theme.inkFaint)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Review.formatStars(rating))
    }
}

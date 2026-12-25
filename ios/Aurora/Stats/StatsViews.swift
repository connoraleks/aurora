import SwiftUI

enum StatsCopy {
    /// "5-day streak. Read today to keep it going.", mirroring `streakText`. With no streak,
    /// says when you last read so it doesn't sound like nothing was logged at all.
    static func streak(_ s: ReadingStats.Streaks, lastSevenDays: [ReadingStats.DayActivity] = []) -> String {
        if s.current == 0 {
            if let last = lastSevenDays.last(where: { $0.effort > 0 }) {
                return "Last read \(DateFormatting.weekdayName(last.date)). Read today to start a new streak."
            }
            return "Log some reading today to start a streak."
        }
        let days = "\(s.current)-day streak"
        return s.atRisk ? "\(days). Read today to keep it going." : "\(days). Nice."
    }

    /// What a day's bar is labelled with: "412", "1.2k", "45m" or "5%", mirroring `shortAmount`.
    static func shortAmount(_ day: ReadingStats.DayActivity) -> String {
        if day.pages >= 1000 {
            let k = (Double(day.pages) / 100).rounded() / 10
            return k == k.rounded() ? "\(Int(k))k" : String(format: "%.1fk", k)
        }
        if day.pages > 0 { return "\(day.pages)" }
        if day.seconds > 0 { return DateFormatting.hours(day.seconds) }
        return day.percent > 0 ? "\(Swift.max(1, Percent.amount(day.percent)))%" : ""
    }
}

/// Seven bars for the last week. Bars keep a fixed width and small corner radius at any
/// card size (the Duo runs from 466 to 951pt wide), any day with reading gets a visible
/// bar, each bar is labelled with its amount, and today's column is highlighted. The
/// aurora gradient spans the chart's full height, so short bars stay purple and only
/// the biggest day reaches the gold.
struct WeekBars: View {
    let days: [ReadingStats.DayActivity]
    let today: String
    /// On Stats each day opens in the reading history. Home's card is one link to Stats already.
    var opensDays = false
    /// `nil` takes the height it's given (Home's compact card).
    var height: CGFloat? = WeekBars.fullHeight

    static let fullHeight: CGFloat = 140
    static let compactHeight: CGFloat = 92

    private let barWidth: CGFloat = 28
    private let labelSpace: CGFloat = 18
    private let minBar: CGFloat = 6

    var body: some View {
        let max = Swift.max(1, days.map(\.effort).max() ?? 1)
        HStack(alignment: .bottom, spacing: 6) {
            ForEach(days) { day in
                // Read aloud as one thing: "Thursday: 40 pages".
                let spoken = "\(DateFormatting.weekdayName(day.date)): \(DateFormatting.amount(pages: day.pages, seconds: day.seconds))"
                if opensDays {
                    NavigationLink(value: HistoryRoute(day: day.date)) { column(day, max: max) }
                        .buttonStyle(.plain)
                        .accessibilityLabel(spoken)
                        .accessibilityHint("Opens this day in your reading history")
                } else {
                    column(day, max: max)
                        .accessibilityElement()
                        .accessibilityLabel(spoken)
                }
            }
        }
        .frame(height: height)
        // A day's bar grows to its new height after a log instead of jumping there.
        .fills(days.map(\.effort))
    }

    private func column(_ day: ReadingStats.DayActivity, max: Double) -> some View {
        let isToday = day.date == today
        return VStack(spacing: 8) {
            GeometryReader { geo in
                let usable = Swift.max(0, geo.size.height - labelSpace)
                let fraction = day.effort / max
                let height = Swift.max(minBar, usable * fraction)
                VStack(spacing: 4) {
                    Spacer(minLength: 0)
                    // The amount and the bar are there on an empty day too, unseen, so
                    // the day's first log grows the bar from the line with its amount
                    // riding on top. The digits roll in place, and the group keeps them
                    // on the moving bar: without the two, the old amount rides up while
                    // the new one fades in above it.
                    Text(StatsCopy.shortAmount(day))
                        .font(.system(size: 11, weight: isToday ? .semibold : .regular).monospacedDigit())
                        .foregroundStyle(isToday ? Theme.ink : Theme.inkMuted)
                        .lineLimit(1)
                        .fixedSize()
                        .contentTransition(.numericText())
                        .geometryGroup()
                        .opacity(day.effort > 0 ? 1 : 0)
                    LinearGradient(colors: Theme.auroraColors.reversed(), startPoint: .bottom, endPoint: .top)
                        .frame(width: barWidth, height: usable)
                        .frame(height: day.effort > 0 ? height : 0, alignment: .bottom)
                        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 6, bottomLeadingRadius: 3, bottomTrailingRadius: 3, topTrailingRadius: 6))
                        .background(alignment: .bottom) {
                            Capsule().fill(Theme.surfaceSunken).frame(width: barWidth, height: 4)
                                .opacity(day.effort > 0 ? 0 : 1)
                        }
                }
                // Every bar stands on the same line. A column taller than the space
                // (the week's biggest day: its full-height bar plus the amount above
                // it) used to hang a few points below the others (1.3 audit, Tuesday on
                // the unfolded Duo); now any extra goes up into the card's top padding.
                .frame(width: geo.size.width, height: geo.size.height, alignment: .bottom)
            }
            Text(DateFormatting.weekdayLetter(day.date))
                .font(.caption2.weight(isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Theme.accent : Theme.inkFaint)
        }
        .padding(.top, 4)
        .padding(.bottom, 6)
        .frame(maxWidth: .infinity)
        .background {
            if isToday { RoundedRectangle(cornerRadius: 12).fill(Theme.surfaceSunken.opacity(0.6)).frame(maxWidth: 52) }
        }
        // Half the gap on either side opens the day too: 44 points for a finger on a folded Duo.
        .contentShape(Rectangle().inset(by: -3))
    }
}

/// A ring that fills toward a goal, with a few characters in the middle: every goal in the app
/// (the year's, today's, a club's, a profile's) is drawn with this one.
struct GoalRing: View {
    let fraction: Double
    let text: String
    var size: CGFloat = 56
    var lineWidth: CGFloat = 6
    var font: Font = .caption
    var style: AnyShapeStyle = AnyShapeStyle(Theme.aurora)

    var body: some View {
        ZStack {
            // Drawn inside the frame: a plain stroke sticks out half its width, which put
            // the ring 3 points left of the text above and below it.
            Circle().strokeBorder(Theme.surfaceSunken, lineWidth: lineWidth)
            Circle()
                .inset(by: lineWidth / 2)
                .trim(from: 0, to: max(0, min(1, fraction)))
                .stroke(style, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .fills(fraction)
            // The ring has a fixed size, so the label stops growing at xxLarge and shrinks to
            // fit rather than truncating to "8…".
            Text(text).font(font.weight(.semibold).monospacedDigit()).foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .padding(.horizontal, 8)
        }
        .frame(width: size, height: size)
    }
}

/// "14 of 24 books" with a ring and the pace line.
struct GoalSummary: View {
    let goal: ReadingStats.GoalPace
    let year: Int
    var ring: CGFloat = 56
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes the words go under the ring, not squeezed into a column
        // beside it.
        AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))) {
            GoalRing(fraction: Double(goal.percent) / 100, text: "\(goal.percent)%", size: ring)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(goal.countText) in \(String(year))")
                    .font(Theme.display(17))
                    .foregroundStyle(Theme.ink)
                Text(goal.description).font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var hint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // One line, so the numbers in a row of tiles sit at the same height.
            // A long label shrinks to fit; it still takes a full line, or its number would sit
            // higher than its neighbors' ("THIS WEEK" on a folded Duo).
            ZStack(alignment: .leading) {
                Overline("X", lines: 1).hidden()
                Overline(label, lines: 1)
            }
            Text(value).font(Theme.display(30)).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                .rollsNumber(value)
            if let hint { Text(hint).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1).minimumScaleFactor(0.8) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassPanel(cornerRadius: 20, padding: 16)
    }
}

/// A year of reading days, GitHub-style, scrolling sideways.
struct ActivityHeatmap: View {
    let weeks: [[ReadingStats.HeatmapCell]]

    /// What VoiceOver says for the grid of squares: how many of those days had reading.
    static func summary(of weeks: [[ReadingStats.HeatmapCell]]) -> String {
        let days = weeks.joined().filter { !$0.future && $0.day != nil }.count
        return days == 1 ? "1 day with reading" : "\(days) days with reading"
    }

    /// How dark a day is, from 0 (nothing) to 4: the year of squares here and the month in the
    /// reading history shade a day the same way.
    static func fill(_ level: Int) -> Color {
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
                                        .fill(cell.future ? Color.clear : Self.fill(cell.level))
                                        .frame(width: 12, height: 12)
                                }
                            }
                            .id(index)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(weeks.count - 1, anchor: .trailing) }
            }
            HeatmapLegend()
        }
        .accessibilityElement()
        .accessibilityLabel("Reading activity over the last year")
        .accessibilityValue(Self.summary(of: weeks))
    }
}

/// "Less ▢▢▢▢▢ More": what the shades of a day mean, under the year of squares and the month of the reading history.
struct HeatmapLegend: View {
    var body: some View {
        HStack(spacing: 4) {
            Text("Less")
            ForEach(0 ..< 5, id: \.self) { level in
                RoundedRectangle(cornerRadius: 3).fill(ActivityHeatmap.fill(level)).frame(width: 12, height: 12)
            }
            Text("More")
        }
        .font(.caption2)
        .foregroundStyle(Theme.inkFaint)
        .accessibilityHidden(true)
    }
}

/// Books finished per month this year.
struct MonthBars: View {
    let counts: [Int]
    let currentMonth: Int
    private let labels = ["J", "F", "M", "A", "M", "J", "J", "A", "S", "O", "N", "D"]

    /// What VoiceOver says for the bars: each month with a finished book, by name.
    static func summary(of counts: [Int], through currentMonth: Int) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = Locale(identifier: "en_US")
        let names = calendar.monthSymbols
        let parts = counts.enumerated().compactMap { index, n -> String? in
            guard n > 0, index <= currentMonth, names.indices.contains(index) else { return nil }
            return "\(names[index]) \(n)"
        }
        return parts.isEmpty ? "None yet this year" : parts.joined(separator: ", ")
    }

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
                                // A fixed bar width, like the week bars: on a wide screen a
                                // full-width capsule turned short months into ovals.
                                .frame(maxWidth: 28)
                                .frame(maxWidth: .infinity)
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
        .accessibilityValue(Self.summary(of: counts, through: currentMonth))
    }
}

/// Half-star rating out of five, from a 1–10 value.
struct Stars: View {
    let rating: Int
    var size: CGFloat = 14
    var on: Color = Theme.accent
    var off: Color = Theme.inkFaint

    var body: some View {
        HStack(spacing: 1) {
            ForEach(1 ... 5, id: \.self) { star in
                let filled = rating >= star * 2
                let half = !filled && rating == star * 2 - 1
                Image(systemName: filled ? "star.fill" : half ? "star.leadinghalf.filled" : "star")
                    .font(.system(size: size))
                    .foregroundStyle(filled || half ? on : off)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(Review.formatStars(rating))
    }
}

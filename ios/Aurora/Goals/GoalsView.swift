import SwiftUI

/// Everything you're aiming for, in one place: the year, every day, books to finish by a date,
/// books to read, reading a little more, and your clubs. The one screen where your goals are set; Home, your profile,
/// Stats and Search show them and lead here. The website has the same page at /goals. (A club's goal has its own screen, ClubGoalView.)
struct GoalsView: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @State private var clubs: [ClubWithGoal]?

    /// Pushed from Home, your profile, Stats and Search, so it has no stack of its own.
    var body: some View {
        ScrollView {
            // One column when flat. Half open like a book: your own goals on the left, your clubs' on the right.
            PageColumns(flat: .stacked(spacing: 20)) {
                VStack(alignment: .leading, spacing: 20) { mine }
            } trailing: {
                ClubGoalsPanel(clubs: clubs)
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .readableColumn(splitsAtCrease: true)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("Goals")
        .usageScreen("Goals")
        .floatingNavigationBar()
        .refreshable {
            async let loaded: Void = loadClubs()
            await shelf.refreshEverything()
            await loaded
        }
        .task { await shelf.load() }
        .task { await loadClubs() }
    }

    @ViewBuilder private var mine: some View {
        if let stats = shelf.stats {
            YearGoalPanel(api: api, stats: stats) { await shelf.refreshEverything() }
            if let rings = stats.rings, !rings.isEmpty {
                DailyGoalPanel(api: api, stats: stats, rings: rings) { await shelf.refreshEverything() }
            }
            // Older websites send no finish dates, and could not save one.
            if stats.finishGoals != nil {
                FinishBooksPanel(api: api, stats: stats) { await shelf.refreshEverything() }
            }
            if stats.shelfGoals != nil {
                ShelfGoalsPanel(api: api, stats: stats) { await shelf.refreshEverything() }
            }
            if let weeks = stats.weekAverages {
                PaceGoalPanel(api: api, stats: stats, weeks: weeks) { await shelf.refreshEverything() }
            }
        } else if shelf.isLoading || shelf.loadedAt == nil {
            // The year's goal, today's goals, and the books with a date.
            LoadingPanels(heights: [170, 130, 130])
        } else {
            EmptyNote("Your goals couldn't load", detail: "Check your connection, then pull down to try again.")
        }
    }

    private func loadClubs() async {
        // A failed reload keeps the clubs that are on screen.
        if let loaded = try? await api.clubGoals() { clubs = loaded } else if clubs == nil { clubs = [] }
    }
}

/// The year's goal, and in December next year's: how far along it is, with the editor behind "Change".
struct YearGoalPanel: View {
    let api: AuroraAPI
    let stats: ReadingStats
    let onChange: () async -> Void
    @State private var editing: Editing?

    private struct Editing: Identifiable {
        let years: [GoalYear]
        var id: [Int] { years.map(\.year) }
    }

    private var thisYear: GoalYear {
        GoalYear(year: stats.year.year, goal: stats.currentGoal.map { YearGoalChoice(unit: $0.goalUnit, target: $0.target) })
    }

    private var nextYear: GoalYear? {
        stats.upcomingGoal.map { GoalYear(year: $0.year, goal: $0.choice, startsLater: true) }
    }

    var body: some View {
        // In December with no goal this year, the card is about next year's.
        let ahead = thisYear.goal == nil ? nextYear : nil
        VStack(alignment: .leading, spacing: 14) {
            SectionHeaderRow {
                Text(ahead == nil ? "This year" : "Next year").font(Theme.display(20)).foregroundStyle(Theme.ink)
            } trailing: {
                PanelButton(thisYear.goal == nil && ahead?.goal == nil ? "Set a goal" : "Change") {
                    editing = Editing(years: [thisYear] + (nextYear.map { [$0] } ?? []))
                }
            }
            if let goal = stats.currentGoal {
                GoalSummary(goal: goal, year: stats.year.year)
                if let nextYear {
                    Divider().overlay(Theme.line)
                    SectionHeaderRow {
                        Text(nextYear.goal.map { "\(String(nextYear.year)) goal: \($0.text)" } ?? "\(String(nextYear.year)) starts January 1")
                            .font(.footnote).foregroundStyle(Theme.inkMuted)
                    } trailing: {
                        PanelButton(nextYear.goal == nil ? "Set your \(String(nextYear.year)) goal" : "Change") {
                            editing = Editing(years: [nextYear])
                        }
                        .accessibilityLabel(nextYear.goal == nil ? "Set your \(String(nextYear.year)) goal" : "Change your \(String(nextYear.year)) goal")
                    }
                }
            } else if let ahead, let choice = ahead.goal {
                Text("\(choice.text) in \(String(ahead.year))").font(Theme.display(17)).foregroundStyle(Theme.ink)
                Text("Your goal is set. It starts January 1.").font(.footnote).foregroundStyle(Theme.inkMuted)
            } else if let ahead {
                Text("Pick a number of books, pages or hours for \(String(ahead.year)). It starts January 1, and we'll tell you if you're on pace.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            } else {
                Text("Pick a number of books, pages or hours for the year and we'll tell you if you're on pace.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .sheet(item: $editing) { GoalEditor(api: api, years: $0.years, onSaved: onChange) }
    }
}

/// Today's goal and the reading days of the past week. The numbers are the daily rings', worked
/// out by the website (src/domain/rings.ts), so they always agree with them.
struct DailyGoalPanel: View {
    let api: AuroraAPI
    let stats: ReadingStats
    let rings: [DailyRing]
    let onChange: () async -> Void
    @State private var editing = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionHeaderRow {
                Text("Every day").font(Theme.display(20)).foregroundStyle(Theme.ink)
            } trailing: {
                PanelButton("Change") { editing = true }
                    .accessibilityLabel("Change your daily goal")
            }
            if let today = rings.first(where: { $0.key == "today" }) {
                let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
                row {
                    GoalRing(fraction: today.fraction, text: "\(today.value)")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(today.caption) today").font(Theme.display(17)).foregroundStyle(Theme.ink)
                        Text(today.toGo).font(.footnote).foregroundStyle(today.closed ? Theme.success : Theme.inkMuted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            if let week = rings.first(where: { $0.key == "week" }) {
                Divider().overlay(Theme.line)
                SectionHeaderRow {
                    Text("\(week.caption) this week").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                } trailing: {
                    if week.closed { Text("Done").font(.footnote.weight(.semibold)).foregroundStyle(Theme.success) }
                }
                HStack(spacing: 0) {
                    ForEach(stats.lastSevenDays) { day in
                        VStack(spacing: 6) {
                            Circle()
                                .fill(day.wasRead ? Theme.success : .clear)
                                .strokeBorder(day.wasRead ? .clear : Theme.fieldEdge, lineWidth: 2)
                                .frame(width: 20, height: 20)
                            Text(DateFormatting.weekdayLetter(day.date)).font(.caption2).foregroundStyle(Theme.inkMuted)
                                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityElement()
                .accessibilityLabel("Read on \(week.value) of the last 7 days")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .sheet(isPresented: $editing) {
            RingGoalsSheet(api: api, dailyGoal: stats.dailyGoal ?? 20, unit: stats.dailyGoalUnit, minutes: stats.dailyGoalMinutes, weekDaysGoal: stats.weekDaysGoal, onChange: onChange)
        }
    }
}

/// Your clubs' goals. Nil while they load.
private struct ClubGoalsPanel: View {
    let clubs: [ClubWithGoal]?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("With your clubs").font(Theme.display(20)).foregroundStyle(Theme.ink)
            if let clubs, !clubs.isEmpty {
                DividedRows(clubs) { club in
                    NavigationLink(value: ClubRoute.goal(club.id)) { ClubGoalSummary(club: club).padding(.vertical, 10) }
                        .buttonStyle(.plain)
                }
            } else if clubs != nil {
                Text("A club can pick a number of books or pages for the year, and everyone's reading adds to it.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }
}

/// The small accent words at the end of a card's title: "Change", "Set a goal".
struct PanelButton: View {
    let title: String
    /// On a line of its own under a row: a full-height target.
    let tall: Bool
    let action: () -> Void

    init(_ title: String, tall: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.tall = tall
        self.action = action
    }

    var body: some View {
        // Leading on the words themselves: a button centers its lines whatever is set on the outside.
        Button(action: action) {
            Text(title)
                .multilineTextAlignment(.leading)
                .frame(minHeight: tall ? 44 : nil, alignment: .leading)
                .contentShape(Rectangle())
        }
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Theme.accent)
    }
}

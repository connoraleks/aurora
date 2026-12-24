import SwiftUI

struct StatsView: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(SessionLog.self) private var sessions
    /// The year whose goal is being set, while the editor is open.
    @State private var goalEditorYear: GoalYear?
    @State private var picture: ShareCard.Request?
    @State private var showsMonthWrap = false
    @Environment(\.dynamicTypeSize) private var typeSize

    /// A card's title with its link at the far end, or the link under the title at the largest text sizes,
    /// where side by side the link broke mid-word ("Chang/e").
    private var headerRow: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6)) : AnyLayout(HStackLayout(alignment: .firstTextBaseline))
    }

    /// Rows of three small figures become a column at the largest text sizes, where three across cut and broke their words.
    private var factRow: AnyLayout {
        typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
    }

    /// Pushed from Home's "This week" card and from your own profile, so it has no stack of its own.
    var body: some View {
        ScrollView {
            if let stats = shelf.stats {
                content(stats)
            } else if shelf.isLoading || shelf.loadedAt == nil {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            } else {
                ContentUnavailableView("No stats yet", systemImage: "flame", description: Text("Log some reading and your streaks will show up here.").foregroundStyle(Theme.secondaryText))
                    .padding(.top, 60)
            }
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("Stats")
        .usageScreen("Stats")
        .floatingNavigationBar()
        .refreshable { await shelf.refreshEverything() }
        .task { await shelf.load() }
        .sheet(item: $picture) { ShareCardSheet(api: api, request: $0) }
        .sheet(isPresented: $showsMonthWrap) { MonthWrapSheet(api: api) }
        .sheet(item: $goalEditorYear) { editing in
            GoalEditor(api: api, years: [editing]) { await shelf.refreshEverything() }
        }
    }

    /// One column when flat. Half open like a book: today, this week and the goal on the
    /// left; the year, every day and the rest on the right.
    private func content(_ stats: ReadingStats) -> some View {
        PageColumns(flat: .stacked(spacing: 20)) {
            VStack(alignment: .leading, spacing: 20) { summary(stats) }
        } trailing: {
            VStack(alignment: .leading, spacing: 20) { longer(stats) }
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 32)
        .readableColumn(splitsAtCrease: true)
    }

    @ViewBuilder private func summary(_ stats: ReadingStats) -> some View {
        Text(StatsCopy.streak(stats.streaks, lastSevenDays: stats.lastSevenDays)).font(.subheadline).foregroundStyle(Theme.inkMuted)

        if let rings = stats.rings, !rings.isEmpty {
            DailyRingsPanel(api: api, rings: rings, dailyGoal: stats.dailyGoal ?? 20, dailyGoalUnit: stats.dailyGoalUnit, dailyGoalMinutes: stats.dailyGoalMinutes, weekDaysGoal: stats.weekDaysGoal) { await shelf.refreshEverything() }
        }

        NavigationLink {
            SavedWordsView()
        } label: {
            HStack {
                Label("Saved words", systemImage: "character.book.closed")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Theme.inkFaint)
            }
            .glassPanel()
        }
        .buttonStyle(.plain)

        factRow {
            StatTile(label: "Streak", value: "\(stats.streaks.current)", hint: "Longest \(stats.streaks.longest)")
            StatTile(label: "This week", value: stats.thisWeek.pages > 0 ? stats.thisWeek.pages.formatted() : DateFormatting.hours(stats.thisWeek.seconds),
                     hint: stats.thisWeek.pages > 0 ? "pages" : "listened")
            StatTile(label: "In \(String(stats.year.year))", value: "\(stats.year.booksFinished)", hint: (stats.year.booksFinished == 1 ? "book" : "books") + ((stats.year.issuesFinished ?? 0) > 0 ? " + \(Competition.plural(stats.year.issuesFinished!, "issue"))" : ""))
        }
        // Equal-height tiles: each fills the row's tallest.
        .fixedSize(horizontal: false, vertical: true)

        if let week = stats.streakFix, StreakFix.shows(week, hasActivity: stats.hasActivity) {
            StreakFixPanel(api: api, week: week) { await shelf.refreshEverything() }
        }

        sharePanel(stats)

        VStack(alignment: .leading, spacing: 14) {
            Text("Last 7 days").font(Theme.display(20)).foregroundStyle(Theme.ink)
            WeekBars(days: stats.lastSevenDays, today: stats.today)
        }
        .glassPanel()

        VStack(alignment: .leading, spacing: 14) {
            // In December with no goal this year, the card is about next year's.
            let upcoming = stats.upcomingGoal
            let ahead = stats.currentGoal == nil ? upcoming : nil
            let goalYear = ahead?.year ?? stats.year.year
            headerRow {
                Text("Goal for \(String(goalYear))").font(Theme.display(20)).foregroundStyle(Theme.ink)
                if !typeSize.isAccessibilitySize { Spacer() }
                Button(stats.currentGoal == nil && ahead?.choice == nil ? "Set a goal" : "Change") {
                    goalEditorYear = ahead.map { GoalYear(year: $0.year, goal: $0.choice, startsLater: true) }
                        ?? GoalYear(year: goalYear, goal: stats.currentGoal.map { YearGoalChoice(unit: $0.goalUnit, target: $0.target) })
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
            if let goal = stats.currentGoal {
                GoalSummary(goal: goal, year: stats.year.year)
                if let upcoming {
                    Divider().overlay(Theme.line)
                    headerRow {
                        Text(upcoming.choice.map { "\(String(upcoming.year)) goal: \($0.text)" } ?? "Plan ahead for \(String(upcoming.year))")
                            .font(.footnote).foregroundStyle(Theme.inkMuted)
                        if !typeSize.isAccessibilitySize { Spacer() }
                        Button(upcoming.choice == nil ? "Set your \(String(upcoming.year)) goal" : "Change") {
                            goalEditorYear = GoalYear(year: upcoming.year, goal: upcoming.choice, startsLater: true)
                        }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        // Two lines at the largest text sizes: both start at the card's edge.
                        .multilineTextAlignment(.leading)
                        .accessibilityLabel(upcoming.choice == nil ? "Set your \(String(upcoming.year)) goal" : "Change your \(String(upcoming.year)) goal")
                    }
                }
            } else if let ahead {
                if let choice = ahead.choice {
                    Text("\(choice.text) in \(String(ahead.year))").font(Theme.display(17)).foregroundStyle(Theme.ink)
                    Text("Your goal is set. It starts January 1.").font(.footnote).foregroundStyle(Theme.inkMuted)
                } else {
                    Text("Pick a number of books, pages or hours for \(String(ahead.year)). It starts January 1, and we'll tell you if you're on pace.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            } else {
                Text("Pick a number of books, pages or hours for the year and we'll tell you if you're on pace.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
        .glassPanel()
    }

    /// The streak, the year and a month as pictures to share (drawn by the website).
    @ViewBuilder private func sharePanel(_ stats: ReadingStats) -> some View {
        let years = ShareCard.shareableYears(booksThisYear: stats.year.booksFinished)
        // A month to wrap needs something logged or finished; which months have any is the sheet's to find out.
        let hasMonths = stats.hasActivity || stats.allTime.booksFinished > 0
        if stats.streaks.current > 0 || !years.isEmpty || hasMonths {
            VStack(alignment: .leading, spacing: 12) {
                Text("Share as a picture").font(Theme.display(20)).foregroundStyle(Theme.ink)
                FlowLayout(spacing: 8) {
                    if stats.streaks.current > 0 {
                        Button { picture = ShareCard.Request(.streak(days: stats.streaks.current)) } label: {
                            Label("My \(stats.streaks.current)-day streak", systemImage: "flame")
                        }
                        .buttonStyle(.smallPill)
                    }
                    ForEach(years, id: \.self) { year in
                        Button { picture = ShareCard.Request(.year(year)) } label: {
                            Label("My \(String(year)) in books", systemImage: "books.vertical")
                        }
                        .buttonStyle(.smallPill)
                    }
                    if hasMonths {
                        Button { showsMonthWrap = true } label: {
                            Label("My month in books", systemImage: "calendar")
                        }
                        .buttonStyle(.smallPill)
                    }
                }
                Text("For your story or a group chat. It doesn't name you.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
        }
    }

    @ViewBuilder private func longer(_ stats: ReadingStats) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("The year").font(Theme.display(20)).foregroundStyle(Theme.ink)
            MonthBars(counts: stats.year.finishedByMonth, currentMonth: Calendar.current.component(.month, from: Date()) - 1)
            factRow {
                yearFact("\(stats.year.finishedPages.formatted())", "pages finished")
                yearFact(DateFormatting.hours(stats.year.finishedSeconds), "listened")
                yearFact("\(stats.year.activeDays)", "reading days")
            }
        }
        .glassPanel()

        VStack(alignment: .leading, spacing: 14) {
            Text("Every day").font(Theme.display(20)).foregroundStyle(Theme.ink)
            ActivityHeatmap(weeks: stats.heatmap)
        }
        .glassPanel()

        if !sessions.sessions.isEmpty { onThisPhone }

        VStack(alignment: .leading, spacing: 6) {
            Overline("All time")
            Text("\(Competition.plural(stats.allTime.booksFinished, "book"))\((stats.allTime.issuesFinished ?? 0) > 0 ? " · \(Competition.plural(stats.allTime.issuesFinished!, "comic issue"))" : "") · \(DateFormatting.amount(pages: stats.allTime.pages, seconds: stats.allTime.seconds)) · \(Competition.plural(stats.allTime.activeDays, "day"))")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
        }
        .padding(.horizontal, 4)
    }

    /// Time spent in the app's reader, logged on this phone.
    private var onThisPhone: some View {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let weekStart = calendar.date(byAdding: .day, value: -6, to: today)!
        let todayTotals = ReadingSessionSummary.totals(sessions.sessions, from: today)
        let weekTotals = ReadingSessionSummary.totals(sessions.sessions, from: weekStart)
        let days = ReadingSessionSummary.daily(sessions.sessions, days: 7)
        let max = Swift.max(60, days.map(\.seconds).max() ?? 60)
        return VStack(alignment: .leading, spacing: 14) {
            headerRow {
                Text("Reading time").font(Theme.display(20)).foregroundStyle(Theme.ink)
                if !typeSize.isAccessibilitySize { Spacer() }
                Text("in the app, on this \(DeviceName.casual)").font(.caption).foregroundStyle(Theme.inkFaint)
            }
            factRow {
                yearFact(DateFormatting.hours(Int(todayTotals.seconds)), "today")
                yearFact(DateFormatting.hours(Int(weekTotals.seconds)), "last 7 days")
                yearFact("\(weekTotals.sessions)", weekTotals.sessions == 1 ? "sitting" : "sittings")
            }
            HStack(alignment: .bottom, spacing: 8) {
                ForEach(days, id: \.day) { entry in
                    VStack(spacing: 6) {
                        GeometryReader { geo in
                            VStack {
                                Spacer(minLength: 0)
                                Capsule()
                                    .fill(entry.seconds > 0 ? AnyShapeStyle(Theme.auroraVertical) : AnyShapeStyle(Theme.surfaceSunken))
                                    .frame(height: entry.seconds > 0 ? Swift.max(8, geo.size.height * entry.seconds / max) : 4)
                            }
                        }
                        Text(entry.day.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2)
                            .foregroundStyle(calendar.isDateInToday(entry.day) ? Theme.ink : Theme.inkFaint)
                    }
                    .accessibilityElement()
                    .accessibilityLabel("\(entry.day.formatted(date: .abbreviated, time: .omitted)): \(DateFormatting.hours(Int(entry.seconds)))")
                }
            }
            .frame(height: 80)
        }
        .glassPanel()
    }

    private func yearFact(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.display(20)).monospacedDigit().foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.caption).foregroundStyle(Theme.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Sets a year's reading goal. Given two years (this one and, in December, the next), it
/// starts with a switch between them.
struct GoalEditor: View {
    let api: AuroraAPI
    let years: [GoalYear]
    var onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var year: Int
    /// Each year's number is kept while you look at the other.
    @State private var drafts: [Int: GoalDraft]
    @State private var isSaving = false
    @State private var error: String?

    init(api: AuroraAPI, years: [GoalYear], onSaved: @escaping () async -> Void) {
        self.api = api
        self.years = years
        self.onSaved = onSaved
        _year = State(initialValue: years.firstShown?.year ?? Calendar.current.component(.year, from: Date()))
        _drafts = State(initialValue: Dictionary(uniqueKeysWithValues: years.map { ($0.year, GoalDraft($0.goal)) }))
    }

    private var shown: GoalYear? { years.first { $0.year == year } }
    private var draft: GoalDraft { drafts[year] ?? GoalDraft(nil) }
    private var unit: GoalUnit { draft.unit }
    private var unitBinding: Binding<GoalUnit> {
        Binding(get: { draft.unit }, set: { drafts[year, default: GoalDraft(nil)].count(in: $0) })
    }

    private var target: Binding<Int> {
        Binding(get: { draft.target }, set: { drafts[year, default: GoalDraft(nil)].target = $0 })
    }

    /// "About 2.5 a month." (whole pages for a pages goal; "1", not "1.0", for a round number).
    private var perMonth: String {
        let each = Double(draft.choice.target) / 12
        if unit == .pages { return GoalUnit.grouped(Int(each.rounded())) }
        let tenths = (each * 10).rounded() / 10
        return tenths == tenths.rounded() ? String(Int(tenths)) : String(format: "%.1f", tenths)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if years.count > 1 {
                        Picker("Year", selection: $year) {
                            ForEach(years) { Text(String($0.year)).tag($0.year) }
                        }
                        .pickerStyle(.segmented)
                    }
                    Picker("Count the goal in", selection: unitBinding) {
                        ForEach(GoalUnit.allCases) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)
                    Stepper(value: target, in: 1 ... unit.max, step: unit.step) {
                        HStack {
                            Text("\(unit.label) in \(String(year))")
                            Spacer()
                            SwiftUI.TextField("Goal", value: target, format: .number.grouping(.never))
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .foregroundStyle(Theme.inkMuted)
                                .frame(minWidth: 44, maxWidth: 96)
                                .accessibilityLabel("\(unit.label) in \(String(year))")
                        }
                    }
                } footer: {
                    Text(shown?.startsLater == true ? "Starts January 1. About \(perMonth) a month." : "\(unit.hint) About \(perMonth) a month.")
                }
                if shown?.goal != nil {
                    Section {
                        DestructiveButton("Remove goal") { save(removing: true) }
                    }
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .themedForm()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Reading goal")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }.disabled(isSaving)
                }
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium, .large])
    }

    /// Saves what was changed in either year (`GoalDraft.yearsToSave`), or removes the goal of the one on screen.
    private func save(removing: Bool = false) {
        isSaving = true
        Task {
            do {
                for changed in GoalDraft.yearsToSave(drafts, shown: year) where !(removing && changed == year) {
                    try await api.setYearlyGoal(year: changed, goal: drafts[changed]?.choice)
                }
                if removing { try await api.setYearlyGoal(year: year, goal: nil) }
                await onSaved()
                dismiss()
            } catch {
                self.error = "Couldn't save your goal. Check your connection and try again."
            }
            isSaving = false
        }
    }
}

import SwiftUI

struct StatsView: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(SessionLog.self) private var sessions
    @State private var showsGoalEditor = false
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
                ContentUnavailableView("No stats yet", systemImage: "flame", description: Text("Log some reading and your streaks will show up here."))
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
        .sheet(isPresented: $showsGoalEditor) {
            if let stats = shelf.stats {
                GoalEditor(api: api, year: stats.year.year, current: stats.currentGoal.map { YearGoalChoice(unit: $0.goalUnit, target: $0.target) }) {
                    await shelf.refreshEverything()
                }
            }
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
            DailyRingsPanel(api: api, rings: rings, dailyGoal: stats.dailyGoal ?? 20, weekDaysGoal: stats.weekDaysGoal) { await shelf.refreshEverything() }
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
            StatTile(label: "In \(String(stats.year.year))", value: "\(stats.year.booksFinished)", hint: (stats.year.booksFinished == 1 ? "book" : "books") + ((stats.year.issuesFinished ?? 0) > 0 ? " + \(stats.year.issuesFinished!) issues" : ""))
        }
        // Equal-height tiles: each fills the row's tallest.
        .fixedSize(horizontal: false, vertical: true)

        sharePanel(stats)

        VStack(alignment: .leading, spacing: 14) {
            Text("Last 7 days").font(Theme.display(20)).foregroundStyle(Theme.ink)
            WeekBars(days: stats.lastSevenDays, today: stats.today)
        }
        .glassPanel()

        VStack(alignment: .leading, spacing: 14) {
            headerRow {
                Text("Goal for \(String(stats.year.year))").font(Theme.display(20)).foregroundStyle(Theme.ink)
                if !typeSize.isAccessibilitySize { Spacer() }
                Button(stats.currentGoal == nil ? "Set a goal" : "Change") { showsGoalEditor = true }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            if let goal = stats.currentGoal {
                GoalSummary(goal: goal, year: stats.year.year)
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
            Text("\(stats.allTime.booksFinished) books\((stats.allTime.issuesFinished ?? 0) > 0 ? " · \(stats.allTime.issuesFinished!) comic issues" : "") · \(DateFormatting.amount(pages: stats.allTime.pages, seconds: stats.allTime.seconds)) · \(stats.allTime.activeDays) days")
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

struct GoalEditor: View {
    let api: AuroraAPI
    let year: Int
    let current: YearGoalChoice?
    var onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var unit: GoalUnit
    @State private var target: Int
    @State private var isSaving = false
    @State private var error: String?

    init(api: AuroraAPI, year: Int, current: YearGoalChoice?, onSaved: @escaping () async -> Void) {
        self.api = api
        self.year = year
        self.current = current
        self.onSaved = onSaved
        _unit = State(initialValue: current?.unit ?? .books)
        _target = State(initialValue: current?.target ?? GoalUnit.books.suggest)
    }

    /// What was typed, kept inside what the unit allows.
    private var clamped: Int { min(unit.max, max(1, target)) }

    /// "About 2.5 a month." (whole pages for a pages goal; "1", not "1.0", for a round number).
    private var perMonth: String {
        let each = Double(clamped) / 12
        if unit == .pages { return GoalUnit.grouped(Int(each.rounded())) }
        let tenths = (each * 10).rounded() / 10
        return tenths == tenths.rounded() ? String(Int(tenths)) : String(format: "%.1f", tenths)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Count the goal in", selection: $unit) {
                        ForEach(GoalUnit.allCases) { unit in
                            Text(unit.label).tag(unit)
                        }
                    }
                    .pickerStyle(.segmented)
                    Stepper(value: $target, in: 1 ... unit.max, step: unit.step) {
                        HStack {
                            Text("\(unit.label) in \(String(year))")
                            Spacer()
                            TextField("Goal", value: $target, format: .number.grouping(.never))
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .foregroundStyle(Theme.inkMuted)
                                .frame(minWidth: 44, maxWidth: 96)
                                .accessibilityLabel("\(unit.label) in \(String(year))")
                        }
                    }
                } footer: {
                    Text("\(unit.hint) About \(perMonth) a month.")
                }
                if current != nil {
                    Section {
                        Button("Remove goal", role: .destructive) { save(nil) }
                    }
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("Reading goal")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(YearGoalChoice(unit: unit, target: clamped)) }.disabled(isSaving)
                }
            }
            // A number that suits books makes no sense for pages: each unit starts from its
            // own suggestion, or from the goal already set in it.
            .onChange(of: unit) { _, unit in
                target = current?.unit == unit ? (current?.target ?? unit.suggest) : unit.suggest
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium, .large])
    }

    private func save(_ goal: YearGoalChoice?) {
        isSaving = true
        Task {
            do {
                try await api.setYearlyGoal(year: year, goal: goal)
                await onSaved()
                dismiss()
            } catch {
                self.error = "Couldn't save your goal. Check your connection and try again."
            }
            isSaving = false
        }
    }
}

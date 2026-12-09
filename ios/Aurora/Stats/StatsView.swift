import SwiftUI

struct StatsView: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @State private var showsGoalEditor = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let stats = shelf.stats {
                    content(stats)
                } else if shelf.isLoading || shelf.loadedAt == nil {
                    ProgressView().padding(.top, 80)
                } else {
                    ContentUnavailableView("No stats yet", systemImage: "flame", description: Text("Log some reading and your streaks will show up here."))
                        .padding(.top, 60)
                }
            }
            .background(AmbientBackground())
            .scrollContentBackground(.hidden)
            .navigationTitle("Stats")
            .toolbarBackground(.hidden, for: .navigationBar)
            .refreshable { await shelf.refresh() }
            .task { await shelf.load() }
            .sheet(isPresented: $showsGoalEditor) {
                if let stats = shelf.stats {
                    GoalEditor(api: api, year: stats.year.year, current: stats.goal?.target) {
                        await shelf.refresh()
                    }
                }
            }
        }
    }

    private func content(_ stats: ReadingStats) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            Text(StatsCopy.streak(stats.streaks)).font(.subheadline).foregroundStyle(Theme.inkMuted)

            HStack(spacing: 12) {
                StatTile(label: "Streak", value: "\(stats.streaks.current)", hint: "Longest \(stats.streaks.longest)")
                StatTile(label: "This week", value: stats.thisWeek.pages > 0 ? stats.thisWeek.pages.formatted() : DateFormatting.hours(stats.thisWeek.seconds),
                         hint: stats.thisWeek.pages > 0 ? "pages" : "listened")
                StatTile(label: "In \(String(stats.year.year))", value: "\(stats.year.booksFinished)", hint: stats.year.booksFinished == 1 ? "book" : "books")
            }

            VStack(alignment: .leading, spacing: 14) {
                Text("Last 7 days").font(Theme.display(20)).foregroundStyle(Theme.ink)
                WeekBars(days: stats.lastSevenDays, today: stats.today)
            }
            .glassPanel()

            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Goal for \(String(stats.year.year))").font(Theme.display(20)).foregroundStyle(Theme.ink)
                    Spacer()
                    Button(stats.goal == nil ? "Set a goal" : "Change") { showsGoalEditor = true }
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
                if let goal = stats.goal {
                    GoalSummary(goal: goal, year: stats.year.year)
                } else {
                    Text("Pick a number of books for the year and we'll tell you if you're on pace.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            }
            .glassPanel()

            VStack(alignment: .leading, spacing: 14) {
                Text("The year").font(Theme.display(20)).foregroundStyle(Theme.ink)
                MonthBars(counts: stats.year.finishedByMonth, currentMonth: Calendar.current.component(.month, from: Date()) - 1)
                HStack {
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

            VStack(alignment: .leading, spacing: 6) {
                Overline("All time")
                Text("\(stats.allTime.booksFinished) books · \(DateFormatting.amount(pages: stats.allTime.pages, seconds: stats.allTime.seconds)) · \(stats.allTime.activeDays) days")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            .padding(.horizontal, 4)
        }
        .padding(.horizontal, 20)
        .padding(.bottom, 32)
    }

    private func yearFact(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(Theme.display(20)).monospacedDigit().foregroundStyle(Theme.ink)
            Text(label).font(.caption).foregroundStyle(Theme.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct GoalEditor: View {
    let api: AuroraAPI
    let year: Int
    let current: Int?
    var onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var books: Int
    @State private var isSaving = false
    @State private var error: String?

    init(api: AuroraAPI, year: Int, current: Int?, onSaved: @escaping () async -> Void) {
        self.api = api
        self.year = year
        self.current = current
        self.onSaved = onSaved
        _books = State(initialValue: current ?? 12)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $books, in: 1 ... 365) {
                        HStack {
                            Text("Books in \(String(year))")
                            Spacer()
                            Text("\(books)").monospacedDigit().foregroundStyle(Theme.inkMuted)
                        }
                    }
                } footer: {
                    Text("Counts books marked finished this year. About \(String(format: "%.1f", Double(books) / 12)) a month.")
                }
                if current != nil {
                    Section {
                        Button("Remove goal", role: .destructive) { save(nil) }
                    }
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle("Reading goal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(books) }.disabled(isSaving)
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func save(_ value: Int?) {
        isSaving = true
        Task {
            do {
                try await api.setYearlyGoal(year: year, books: value)
                await onSaved()
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
            isSaving = false
        }
    }
}

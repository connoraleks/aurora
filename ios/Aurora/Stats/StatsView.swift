import SwiftUI

struct StatsView: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(SessionLog.self) private var sessions
    @State private var picture: ShareCard.Request?
    @State private var showsMonthWrap = false
    /// Your pages an hour and your quickest books; nil until they've loaded.
    @State private var speeds: [BookSpeed]?
    @State private var quickest: [QuickRead] = []
    /// The few lines of Your books in numbers, once the website has answered. The card is a way
    /// in, so without them the page shows without it.
    @State private var numbers: NumbersTeaser?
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
        // Again when a book is finished or rated, and each time the page comes back.
        .task(id: shelf.version) {
            async let card = api.numbersCard(reader: nil)
            async let quickest = api.myQuickestReads()
            if let fresh = try? await api.myReadingSpeeds() { speeds = fresh }
            if let fresh = try? await quickest { self.quickest = fresh }
            if let fresh = try? await card { numbers = fresh.teaser }
        }
        .sheet(item: $picture) { ShareCardSheet(api: api, request: $0) }
        .sheet(isPresented: $showsMonthWrap) { MonthWrapSheet(api: api) }
    }

    /// One column when flat. Half open like a book: today and this week on the left;
    /// the year, every day and the rest on the right.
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
            DailyRingsPanel(rings: rings)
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
            StatTile(label: "This week", value: stats.thisWeek.pages > 0 ? Words.formatCount(stats.thisWeek.pages) : DateFormatting.hours(stats.thisWeek.seconds),
                     hint: stats.thisWeek.pages > 0 ? "pages" : "listened")
            StatTile(label: "In \(String(stats.year.year))", value: "\(stats.year.booksFinished)", hint: (stats.year.booksFinished == 1 ? "book" : "books") + ((stats.year.issuesFinished ?? 0) > 0 ? " + \(Words.counted(stats.year.issuesFinished!, "issue"))" : ""))
        }
        // Equal-height tiles: each fills the row's tallest.
        .fixedSize(horizontal: false, vertical: true)

        if let week = stats.streakFix, StreakFix.shows(week, hasActivity: stats.hasActivity) {
            StreakFixPanel(api: api, week: week) { await shelf.refreshEverything() }
        }

        sharePanel(stats)

        if let numbers { numbersPanel(numbers) }

        VStack(alignment: .leading, spacing: 14) {
            Text("Last 7 days").font(Theme.display(20)).foregroundStyle(Theme.ink)
            WeekBars(days: stats.lastSevenDays, today: stats.today, opensDays: true)
        }
        .glassPanel()
    }

    /// What you read most, your most read author and your average rating, leading to Your
    /// books in numbers.
    private func numbersPanel(_ teaser: NumbersTeaser) -> some View {
        let words = NumbersWords(name: nil)
        return VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                SectionHeaderRow {
                    Text(words.title).font(Theme.display(20)).foregroundStyle(Theme.ink)
                } trailing: {
                    // A few lines here; the charts, and the books behind each number, behind the link.
                    NavigationLink(value: NumbersRoute()) { MoreLabel("See all") }
                        .accessibilityHint("Opens your books in numbers")
                }
                Text("By rating, genre, author, decade and length").font(.footnote).foregroundStyle(Theme.inkMuted)
            }
            NumbersTeaserRows(teaser: teaser, words: words)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    /// Today's bookmark, the stack, the top shelf, the streak, the year (its books, and its days in
    /// color) and a month as pictures to share (drawn by the website).
    @ViewBuilder private func sharePanel(_ stats: ReadingStats) -> some View {
        let years = ShareCard.shareableYears(booksThisYear: stats.year.booksFinished)
        let colorYears = YearColor.years(stats)
        // A month to wrap needs something logged or finished; which months have any is the sheet's to find out.
        let hasMonths = stats.hasActivity || stats.allTime.booksFinished > 0
        let pictures = ReadingPicture.offered(today: stats.lastSevenDays.last, finished: stats.allTime.booksFinished)
        if !pictures.isEmpty || stats.streaks.current > 0 || !years.isEmpty || !colorYears.isEmpty || hasMonths {
            VStack(alignment: .leading, spacing: 12) {
                Text("Share as a picture").font(Theme.display(20)).foregroundStyle(Theme.ink)
                FlowLayout(spacing: 8) {
                    ForEach(pictures) { kind in
                        Button { picture = ShareCard.Request(.reading(kind)) } label: {
                            Label(kind.label, systemImage: kind.symbol)
                        }
                        .buttonStyle(.smallPill)
                    }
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
                    ForEach(colorYears, id: \.self) { year in
                        Button { picture = ShareCard.Request(.yearColor(year)) } label: {
                            Label(YearColor.title(year), systemImage: YearColor.symbol)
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
                yearFact(Words.formatCount(stats.year.finishedPages), "pages finished")
                yearFact(DateFormatting.hours(stats.year.finishedSeconds), "listened")
                yearFact("\(stats.year.activeDays)", "reading days")
            }
        }
        .glassPanel()

        if let speeds { YourSpeedCard(speeds: speeds).boxed() }
        if !quickest.isEmpty { QuickestReadsCard(reads: quickest).boxed() }

        VStack(alignment: .leading, spacing: 14) {
            headerRow {
                Text("Every day").font(Theme.display(20)).foregroundStyle(Theme.ink)
                if !typeSize.isAccessibilitySize { Spacer() }
                // The year at a glance here; the days themselves, a month at a time, behind the link.
                NavigationLink(value: HistoryRoute()) { MoreLabel("History") }
            }
            ActivityHeatmap(weeks: stats.heatmap)
        }
        .glassPanel()

        if !sessions.sessions.isEmpty { onThisPhone }

        VStack(alignment: .leading, spacing: 6) {
            Overline("All time")
            Text("\(Words.counted(stats.allTime.booksFinished, "book"))\((stats.allTime.issuesFinished ?? 0) > 0 ? " · \(Words.counted(stats.allTime.issuesFinished!, "comic issue"))" : "") · \(DateFormatting.amount(pages: stats.allTime.pages, seconds: stats.allTime.seconds)) · \(Words.counted(stats.allTime.activeDays, "day"))")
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

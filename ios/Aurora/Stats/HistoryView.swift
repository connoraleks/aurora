import SwiftUI

/// Opens your reading history from any stack, on `day` (YYYY-MM-DD) when one is given: the
/// "History" link on Stats, and a day of its last seven.
struct HistoryRoute: Hashable, Codable {
    var day: String?
}

/// Your reading, day by day: a month as a calendar shaded by how much you read, and the day
/// you pick under it (beside it on a Duo half open like a book) with each book and its log
/// entries. The website's /stats/history is the same screen from the same answer.
///
/// The month's shape is worked out here, so the calendar is on screen at once and its shades
/// follow from the website a moment later. A month already seen shows at once.
struct HistoryView: View {
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Months already loaded, by YYYY-MM.
    @State private var months: [String: ReadingHistory] = [:]
    @State private var month: String
    /// Today in the reader's time zone: the phone's own word until the website gives its.
    @State private var today: String
    /// The month of the reader's first entry, once a month has loaded: the back arrow stops there.
    @State private var firstMonth: String?
    /// The day asked for or tapped in the month on screen. Nil: the month's own day (`picked`).
    @State private var chosen: String?
    /// The month on screen couldn't be loaded.
    @State private var failed = false
    @State private var error: String?
    /// The entry Delete was tapped on: it asks before the entry is deleted.
    @State private var deleting: ReadingHistory.Entry?
    /// The shelf's version the loaded months were read at: a log saved since makes them old.
    @State private var readAt: Int?

    init(api: AuroraAPI, startDay: String? = nil) {
        self.api = api
        let today = MonthWrap.today()
        let asked = startDay.flatMap { $0.count == 10 && $0 <= today ? $0 : nil }
        _today = State(initialValue: today)
        _month = State(initialValue: HistoryCalendar.month(of: asked ?? today))
        _chosen = State(initialValue: asked)
    }

    private var thisMonth: String { HistoryCalendar.month(of: today) }

    /// The day under the calendar: the one asked for or tapped, else the month's own day.
    private var picked: String {
        chosen ?? HistoryCalendar.dayToShow(month: month, today: today, lastDayWithReading: months[month]?.days.last?.date)
    }

    /// What a load waits on: the month on screen, and anything logged or deleted since.
    private struct Reload: Equatable {
        let month: String
        let version: Int
    }

    var body: some View {
        ScrollView {
            // One column when flat. Half open like a book: the calendar on the left page, the
            // day on the right.
            PageColumns(flat: .stacked(spacing: 24)) {
                calendar
            } trailing: {
                dayPanel
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .readableColumn(splitsAtCrease: true)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("Reading history")
        .usageScreen("Reading history")
        .floatingNavigationBar()
        .refreshable { await Task { await load(month) }.value }
        .task(id: Reload(month: month, version: shelf.version)) {
            if readAt != shelf.version {
                // Something was logged or deleted since: the other months may count differently now.
                months = months.filter { $0.key == month }
                readAt = shelf.version
            }
            // A task of its own, so turning to another month doesn't cancel this one's answer.
            let wanted = month
            await Task { await load(wanted) }.value
        }
        .asksFirst("Delete this entry?", about: $deleting, confirm: "Delete",
                   message: "It comes off your reading log, with its note.") { delete($0) }
        .errorAlert($error)
    }

    // MARK: Loading

    private func load(_ wanted: String) async {
        do {
            let fresh = try await api.history(wanted)
            today = fresh.today
            firstMonth = fresh.firstMonth
            // The shades settle in over the squares that were already there.
            Motion.run { months[fresh.month] = fresh }
            if wanted == month { failed = false }
            // The month before, ready for the back arrow.
            let before = HistoryCalendar.add(months: -1, to: fresh.month)
            if before >= fresh.firstMonth, months[before] == nil, let older = try? await api.history(before) {
                months[older.month] = older
            }
        } catch {
            if wanted == month, months[wanted] == nil { failed = true }
        }
    }

    private func show(_ next: String) {
        Motion.run {
            month = next
            chosen = nil
            failed = false
        }
    }

    private func delete(_ entry: ReadingHistory.Entry) {
        Task {
            guard await performed($error, { try await api.deleteProgressEvent(entry.id) }) else { return }
            // Gone at once; the reload that follows the shelf's says what the rest now count.
            Motion.run { months[month] = months[month]?.removing(entry: entry.id) }
            await shelf.refresh()
        }
    }

    // MARK: Calendar

    private static let weekdays = ["M", "T", "W", "T", "F", "S", "S"]

    private var calendar: some View {
        let history = months[month]
        return VStack(spacing: 10) {
            header
            VStack(spacing: 2) {
                WeekLayout {
                    ForEach(Array(Self.weekdays.enumerated()), id: \.offset) { _, letter in
                        Text(letter).font(.caption2).foregroundStyle(Theme.inkFaint).frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true)
                ForEach(HistoryCalendar.weeks(of: month), id: \.self) { week in
                    WeekLayout {
                        ForEach(Array(week.enumerated()), id: \.offset) { _, date in
                            if let date {
                                dayCell(date, history?.day(date))
                            } else {
                                Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                            }
                        }
                    }
                }
            }
            // The squares keep their size, so the numbers over them stop growing where they would outgrow a column.
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            footer(history)
        }
        // 12 a side leaves each of the seven columns 44 points or more on the narrowest screens
        // (a folded Duo beside its status column, an iPhone SE).
        .glassPanel(padding: 12)
    }

    /// The month, a way back to today, and the arrows. The title starts over the first
    /// column's square and the last arrow's circle ends over the last column's. At
    /// accessibility sizes the title has a line of its own, so the month is never cut short.
    private var header: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 0))
        return layout {
            Text(HistoryCalendar.monthTitle(month))
                .font(Theme.display(20))
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
                .layoutPriority(1)
            headerControls
        }
        // The arrow's 32-point circle sits 6 inside its own 44.
        .padding(.leading, WeekLayout.inset)
        .padding(.trailing, WeekLayout.inset - 6)
    }

    private var headerControls: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 8)
            if month != thisMonth || picked != today {
                Button("Today") {
                    Motion.run {
                        month = thisMonth
                        chosen = today
                        failed = false
                    }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .fixedSize()
                .padding(.horizontal, 8)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            arrow("chevron.left", "Previous month", to: month > (firstMonth ?? month) ? HistoryCalendar.add(months: -1, to: month) : nil)
            arrow("chevron.right", "Next month", to: month < thisMonth ? HistoryCalendar.add(months: 1, to: month) : nil)
        }
    }

    /// An arrow to the month before or after. With no month that way it stays in its place, dimmed.
    private func arrow(_ symbol: String, _ label: String, to target: String?) -> some View {
        Button {
            if let target { show(target) }
        } label: {
            Image(systemName: symbol)
                .font(.footnote.weight(.bold))
                .foregroundStyle(Theme.inkMuted)
                .frame(width: 32, height: 32)
                .background(Circle().fill(Theme.surface))
                .overlay(Circle().stroke(Theme.line))
                .onCard()
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        }
        .buttonStyle(.plain)
        .opacity(target == nil ? 0.3 : 1)
        .disabled(target == nil)
        .accessibilityLabel(target.map { "\(label), \(HistoryCalendar.monthTitle($0))" } ?? label)
    }

    /// A day: its number over a square shaded by how much was read (the shades of the year of
    /// squares on Stats, at a size a finger can hit). The picked day wears a ring around its
    /// square, whatever its shade; a day to come is an outline, so the month keeps its shape.
    @ViewBuilder private func dayCell(_ date: String, _ day: ReadingHistory.Day?) -> some View {
        let future = date > today
        let isPicked = date == picked
        let isToday = date == today
        let cell = VStack(spacing: 4) {
            Text(HistoryCalendar.dayNumber(date))
                .font(.caption.weight(isToday || isPicked ? .semibold : .regular))
                .monospacedDigit()
                .foregroundStyle(future ? Theme.inkFaint.opacity(0.6) : isToday ? Theme.accent : isPicked ? Theme.ink : Theme.inkMuted)
            square(day, future: future)
                .frame(width: WeekLayout.square, height: WeekLayout.square)
                .overlay {
                    if isPicked {
                        RoundedRectangle(cornerRadius: 11, style: .continuous).stroke(Theme.ink, lineWidth: 2).padding(-3)
                    }
                }
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())

        if future {
            cell.accessibilityHidden(true)
        } else {
            Button { chosen = date } label: { cell }
                .buttonStyle(.plain)
                .accessibilityLabel(StreakFix.long(date))
                .accessibilityValue(day?.summary ?? (months[month] == nil ? "" : "Nothing logged"))
                .accessibilityAddTraits(isPicked ? .isSelected : [])
        }
    }

    @ViewBuilder private func square(_ day: ReadingHistory.Day?, future: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 8, style: .continuous)
        if future {
            shape.strokeBorder(Theme.line, lineWidth: 1)
        } else if day?.fixed == true {
            // Marked as read after the fact: a dashed outline instead of a shade.
            shape.strokeBorder(Theme.accent.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        } else {
            shape.fill(ActivityHeatmap.fill(day?.level ?? 0))
        }
    }

    /// "18 reading days", what they added up to, and what the shades mean.
    private func footer(_ history: ReadingHistory?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            RowDivider()
            VStack(alignment: .leading, spacing: 2) {
                // A line is held while the month loads, so the card doesn't grow when it arrives.
                Text(history?.readingDays ?? " ").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                if let summary = history?.summary, !summary.isEmpty {
                    Text(summary).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            HeatmapLegend().frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, WeekLayout.inset)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }

    // MARK: The picked day

    @ViewBuilder private var dayPanel: some View {
        let history = months[month]
        let day = history?.day(picked)
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(HistoryCalendar.dayTitle(picked, today: today))
                    .font(Theme.display(22))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                if history != nil {
                    Text(day?.summary ?? (picked == today ? "Nothing logged yet today" : "Nothing logged"))
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if history == nil {
                if failed {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Couldn't load this month. Check your connection and try again.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Try again") {
                            failed = false
                            let wanted = month
                            Task { await load(wanted) }
                        }
                        .buttonStyle(.smallPill)
                    }
                } else {
                    // The day's cards, empty, until the month arrives.
                    LoadingPanels(heights: [112])
                }
            } else if let day {
                ForEach(day.books) { book in
                    HistoryBookCard(book: book) { deleting = $0 }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Seven days across, evenly spaced, with the first column's square starting `inset` from the
/// left edge and the last one's ending `inset` from the right at any width, so the month's
/// title, arrows and footer line up with them on a folded Duo and an iPad alike. A day is as
/// wide as the space from one square to the next, so there is no gap a finger can fall in.
private struct WeekLayout: Layout {
    static let square: CGFloat = 30
    static let inset: CGFloat = 8

    /// From the middle of one square to the middle of the next.
    private func step(in width: CGFloat) -> CGFloat { max(0, (width - Self.inset * 2 - Self.square) / 6) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // 44 a day when nothing says how wide to be.
        let width = proposal.replacingUnspecifiedDimensions(by: CGSize(width: 44 * 6 + Self.square + Self.inset * 2, height: 0)).width
        let day = ProposedViewSize(width: step(in: width), height: nil)
        return CGSize(width: width, height: subviews.map { $0.sizeThatFits(day).height }.max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let step = step(in: bounds.width)
        for (index, subview) in subviews.enumerated() {
            subview.place(at: CGPoint(x: bounds.minX + Self.inset + Self.square / 2 + step * CGFloat(index), y: bounds.minY), anchor: .top,
                          proposal: ProposedViewSize(width: step, height: nil))
        }
    }
}

/// A book read on the picked day: its cover and name (both open its page), what the day's
/// reading of it counted, and the entries behind that, newest first: the latest three, the rest
/// behind "Show all", as on the book's own reading log.
private struct HistoryBookCard: View {
    let book: ReadingHistory.Book
    var onDelete: (ReadingHistory.Entry) -> Void
    @State private var showsAll = false

    private let shown = 3

    /// "9:02 PM": when in the day an entry was logged.
    private static func time(_ createdAt: String) -> String {
        Timestamp.date(createdAt)?.formatted(date: .omitted, time: .shortened) ?? ""
    }

    var body: some View {
        let visible = showsAll ? book.entries : Array(book.entries.prefix(shown))
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                // The title beside it says the book and opens the same page, so VoiceOver skips the cover.
                BookPageLink(bookId: book.bookId, fromCover: true) {
                    BookCoverView(title: book.title, url: book.coverURL, width: 44)
                }
                .bookMenu(bookId: book.bookId, title: book.title, coverURL: book.coverURL)
                .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    BookTitleLink(bookId: book.bookId, title: book.title, size: 17)
                    if !book.summary.isEmpty {
                        Text(book.summary).font(.footnote).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.bottom, 14)
            RowDivider()
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, entry in
                LogEntryRow(event: entry.event, previousPage: entry.previousPage, when: Self.time(entry.event.createdAt)) { onDelete(entry) }
                if index < visible.count - 1 { RowDivider() }
            }
            if book.entries.count > shown {
                Button(showsAll ? "Show fewer" : "Show all \(book.entries.count)") {
                    Motion.run { showsAll.toggle() }
                }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .padding(.top, 6)
            }
        }
        // The last entry's own padding stands in for some of the card's at the bottom.
        .padding(.bottom, -6)
        .glassPanel()
    }
}

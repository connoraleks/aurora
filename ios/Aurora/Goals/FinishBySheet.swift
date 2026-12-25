import SwiftUI

/// "Finish by [day]", with what that takes a day worked out as you pick, and whether it fits how
/// much you read now. Opened from the Goals page and from a book's More list; the website has the
/// same form in both places (src/components/finish-by.tsx).
struct FinishBySheet: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    /// The reader's own date, if they set one.
    let goal: FinishGoal?
    let today: String
    let average: DailyAverage?
    let onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var day: Date
    @State private var remind: Bool
    @State private var isSaving = false
    @State private var error: FormError?

    /// `goal` may be a club's date: the reader then picks their own, from scratch.
    init(api: AuroraAPI, entry: ShelfEntry, goal: FinishGoal?, today: String, average: DailyAverage?, onSaved: @escaping () async -> Void) {
        let own = goal.flatMap { $0.club == nil ? $0 : nil }
        self.api = api
        self.entry = entry
        self.goal = own
        self.today = today
        self.average = average
        self.onSaved = onSaved
        // A date that has passed starts over two weeks out, where the picker can show it.
        let start = own.flatMap { $0.finishBy >= today ? $0.finishBy : nil } ?? BuddySchedule.addDays(today, 14)
        _day = State(initialValue: Self.local(start))
        _remind = State(initialValue: own?.remind ?? true)
    }

    /// The picker works in the phone's zone, so its days are read and written there too.
    private static func local(_ day: String) -> Date { FinishDateSheet.localDay.date(from: day) ?? .now }

    private var finishBy: String { FinishDateSheet.localDay.string(from: day) }

    var body: some View {
        let plan = FinishPlan(entry.planCopy, finishBy: finishBy, today: today, average: average)
        NavigationStack {
            Form {
                Section {
                    DatePicker(
                        "Finish by", selection: $day,
                        in: Self.local(today) ... Self.local(FinishPlan.latest(today: today)),
                        displayedComponents: .date
                    )
                    if let plan {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(plan.perDayText).font(Theme.display(24)).foregroundStyle(Theme.ink)
                            if let note = plan.paceNote {
                                Text(note).font(.footnote).foregroundStyle(plan.fits == true ? Theme.success : Theme.inkMuted)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, 4)
                        .accessibilityElement(children: .combine)
                    }
                } header: {
                    Text(entry.book.title)
                }
                Section {
                    Toggle("Remind me if I fall behind", isOn: $remind)
                }
                if goal != nil {
                    Section {
                        DestructiveButton("Remove the date") { save(removing: true) }
                    }
                }
                FormErrorSection(error)
            }
            .themedForm()
            .showsFormError(error)
            .disabled(isSaving)
            .navigationTitle("Finish by a date")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Save") { save() }.disabled(isSaving)
                }
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium, .large])
    }

    private func save(removing: Bool = false) {
        isSaving = true
        error = nil
        Task {
            do {
                if removing {
                    try await api.removeFinishBy(shelfEntryId: entry.id)
                } else {
                    try await api.setFinishBy(shelfEntryId: entry.id, day: finishBy, remind: remind)
                    Haptics.success()
                }
                await onSaved()
                dismiss()
            } catch {
                self.error = FormError("Couldn't \(removing ? "remove" : "save") the date. Check your connection and try again.")
            }
            isSaving = false
        }
    }
}

/// The Goals page's "Finish by" card: each book with its day, and a way to add one.
struct FinishBooksPanel: View {
    let api: AuroraAPI
    let stats: ReadingStats
    let onChange: () async -> Void
    @Environment(ShelfModel.self) private var shelf
    @State private var picking = false
    /// Picked from the library: its date sheet opens once the picker has closed.
    @State private var picked: ShelfEntry?
    @State private var editing: ShelfEntry?

    private struct Dated: Identifiable {
        let goal: FinishGoal
        let entry: ShelfEntry
        var id: UUID { goal.id }
    }

    /// The website already leaves out finished books; one finished a moment ago here goes too.
    private var dated: [Dated] {
        (stats.finishGoals ?? []).compactMap { goal in
            shelf.entry(id: goal.userBookId).flatMap { $0.canHaveFinishDate ? Dated(goal: goal, entry: $0) : nil }
        }
    }

    /// Books without a date of your own, reading now first.
    private var free: [ShelfEntry] {
        let own = Set((stats.finishGoals ?? []).filter { $0.club == nil }.map(\.userBookId))
        let books = shelf.entries.filter { $0.canHaveFinishDate && !own.contains($0.id) }
        return books.filter { $0.status == "reading" } + books.filter { $0.status != "reading" }
    }

    var body: some View {
        let dated = self.dated
        let free = self.free
        VStack(alignment: .leading, spacing: 14) {
            SectionHeaderRow {
                Text("Finish by").font(Theme.display(20)).foregroundStyle(Theme.ink)
            } trailing: {
                if !free.isEmpty {
                    PanelButton("Pick a book") { picking = true }
                        .accessibilityHint("Pick a book and a day to finish it by")
                }
            }
            if dated.isEmpty {
                Text(free.isEmpty
                    ? "Add a book to your library, then pick a day to finish it by."
                    : "Pick a day for a book and see how much to read each day to get there.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                DividedRows(dated) { row($0).padding(.vertical, 12) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .sheet(isPresented: $picking, onDismiss: {
            editing = picked
            picked = nil
        }) {
            LibraryBookPicker(books: free.map({ SpaceBook($0) }), exclude: [], title: "Pick a book") { book in
                picked = free.first { $0.bookId == book.id }
            }
        }
        .sheet(item: $editing) { entry in
            FinishBySheet(
                api: api, entry: entry, goal: stats.finishGoals?.first { $0.userBookId == entry.id },
                today: stats.today, average: stats.dailyAverage, onSaved: onChange
            )
        }
    }

    private func row(_ item: Dated) -> some View {
        let entry = item.entry, goal = item.goal
        let plan = FinishPlan(entry.planCopy, finishBy: goal.finishBy, today: stats.today, average: stats.dailyAverage)
        return HStack(alignment: .top, spacing: 14) {
            BookCoverLink(
                bookId: entry.bookId,
                book: BookSummary(id: entry.bookId, title: entry.book.title, authors: entry.book.authors, coverUrl: entry.coverUrl),
                width: 48
            )
            VStack(alignment: .leading, spacing: 6) {
                BookPageLink(bookId: entry.bookId) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(entry.book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(3)
                        Text(goal.label(today: stats.today)).font(.footnote).foregroundStyle(Theme.inkMuted)
                        AuroraProgressBar(fraction: entry.progressPercent / 100, height: 6)
                        Text(FinishPlan.line(plan, finishBy: goal.finishBy, today: stats.today)).font(.footnote).foregroundStyle(Theme.ink)
                    }
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                }
                PanelButton(goal.club == nil ? "Change" : "Pick your own date", tall: true) { editing = entry }
                    .accessibilityLabel(goal.club == nil ? "Change the date for \(entry.book.title)" : "Pick your own date for \(entry.book.title)")
            }
        }
    }
}

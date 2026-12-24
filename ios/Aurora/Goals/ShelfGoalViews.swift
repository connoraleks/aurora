import SwiftUI

/// The Goals page's "Books to read" card: each shelf you want to read, and a way to add one.
/// The website has the same card (src/components/shelf-goals.tsx).
struct ShelfGoalsPanel: View {
    let api: AuroraAPI
    let stats: ReadingStats
    let onChange: () async -> Void
    @Environment(ShelfModel.self) private var shelf
    @State private var editing: Editing?

    /// Covers in a goal's row before the rest become "+4".
    private static let coversShown = 8

    private enum Editing: Identifiable {
        case new
        case goal(ShelfGoal)
        var id: String {
            switch self {
            case .new: "new"
            case .goal(let goal): goal.shelfId.uuidString
            }
        }
    }

    private struct Shown: Identifiable {
        let goal: ShelfGoal
        let name: String
        let books: [ShelfEntry]
        var id: UUID { goal.id }
    }

    private var shown: [Shown] {
        (stats.shelfGoals ?? []).compactMap { goal in
            guard let collection = shelf.collections.first(where: { $0.id == goal.shelfId }) else { return nil }
            let books = collection.entryIds.compactMap { shelf.entry(id: $0) }
            return Shown(goal: goal, name: collection.name, books: ShelfGoal.order(books) { $0.status })
        }
    }

    var body: some View {
        let shown = self.shown
        VStack(alignment: .leading, spacing: 14) {
            SectionHeaderRow {
                Text("Books to read").font(Theme.display(20)).foregroundStyle(Theme.ink)
            } trailing: {
                if !shelf.entries.isEmpty {
                    PanelButton(shown.isEmpty ? "Pick books" : "Add a list") { editing = .new }
                }
            }
            if shown.isEmpty {
                Text(shelf.entries.isEmpty
                    ? "Add some books to your library, then pick the ones you want to read."
                    : "Pick the books you want to read next, or use one of your shelves, and watch the list fill up.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                DividedRows(shown) { row($0).padding(.top, 10).padding(.bottom, 4) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .sheet(item: $editing) { which in
            switch which {
            case .new:
                ShelfGoalSheet(api: api, goal: nil, taken: Set((stats.shelfGoals ?? []).map(\.shelfId)), today: stats.today, onSaved: onChange)
            case .goal(let goal):
                ShelfGoalSheet(api: api, goal: goal, today: stats.today, onSaved: onChange)
            }
        }
    }

    private func row(_ item: Shown) -> some View {
        let count = ShelfGoal.Count(statuses: item.books.map(\.status))
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(ShelfGoal.line(count, finishBy: item.goal.finishBy, today: stats.today))
                    .font(.footnote).foregroundStyle(count.isDone ? Theme.success : Theme.inkMuted)
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            if !item.books.isEmpty {
                FlowLayout(spacing: 10) {
                    ForEach(item.books.prefix(Self.coversShown)) { cover($0) }
                    if item.books.count > Self.coversShown {
                        Text("+\(item.books.count - Self.coversShown)")
                            .font(.footnote).foregroundStyle(Theme.inkMuted)
                            .frame(minHeight: 72)
                            .accessibilityLabel("and \(item.books.count - Self.coversShown) more")
                    }
                }
            }
            if let pace = ShelfGoal.pace(count, finishBy: item.goal.finishBy, today: stats.today) {
                Text(pace).font(.footnote).foregroundStyle(Theme.ink)
            }
            PanelButton("Change", tall: true) { editing = .goal(item.goal) }
                .accessibilityLabel("Change \(item.name)")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func cover(_ entry: ShelfEntry) -> some View {
        let finished = entry.status == "finished"
        let url = entry.coverUrl.flatMap(URL.init(string:))
        return BookPageLink(bookId: entry.bookId, fromCover: true) {
            BookCoverView(title: entry.book.title, author: entry.book.authors.first, url: url, width: 48)
                .overlay(alignment: .bottomTrailing) {
                    if finished {
                        Image(systemName: "checkmark.circle.fill")
                            .symbolRenderingMode(.palette)
                            .foregroundStyle(Theme.basePrimaryInk, Theme.success)
                            .font(.system(size: 20, weight: .bold))
                            .offset(x: 6, y: 6)
                    }
                }
        }
        .bookMenu(entry)
        .accessibilityLabel(finished ? "\(entry.book.title), finished" : entry.book.title)
    }
}

/// Which books, and by when. A new goal picks its books (they go on a new shelf) or uses a shelf
/// there is; changing one ticks books on and off its shelf.
struct ShelfGoalSheet: View {
    let api: AuroraAPI
    /// Nil makes a new one.
    let goal: ShelfGoal?
    /// Shelves that already have a goal.
    var taken: Set<UUID> = []
    let today: String
    let onSaved: () async -> Void
    @Environment(ShelfModel.self) private var shelf
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The shelf to use, by id; "" picks books.
    @State private var use = ""
    @State private var name = ""
    @State private var query = ""
    @State private var picked: Set<UUID> = []
    /// What was on the shelf when the sheet opened: those stay at the top of the list.
    @State private var original: Set<UUID> = []
    @State private var hasDay: Bool
    @State private var day: Date
    @State private var started = false
    @State private var isSaving = false
    @State private var error: String?
    /// Goes up each time a save fails, which brings the reason into view: Save stays on screen however
    /// far down the books you are.
    @State private var failures = 0
    private static let errorAnchor = "error"

    /// With more books than this to pick from, a box to search them.
    private static let searchFrom = 10

    init(api: AuroraAPI, goal: ShelfGoal?, taken: Set<UUID> = [], today: String, onSaved: @escaping () async -> Void) {
        self.api = api
        self.goal = goal
        self.taken = taken
        self.today = today
        self.onSaved = onSaved
        _hasDay = State(initialValue: goal?.finishBy != nil)
        // A day that has passed starts over a month out, where the picker can show it.
        let start = goal?.finishBy.flatMap { $0 >= today ? $0 : nil } ?? BuddySchedule.addDays(today, 30)
        _day = State(initialValue: Self.local(start))
    }

    /// The picker works in the phone's zone, so its days are read and written there too.
    private static func local(_ day: String) -> Date { FinishDateSheet.localDay.date(from: day) ?? .now }

    private var finishBy: String? { hasDay ? FinishDateSheet.localDay.string(from: day) : nil }
    private var usable: [ShelfCollection] { goal == nil ? shelf.collections.filter { !$0.entryIds.isEmpty && !taken.contains($0.id) } : [] }
    /// The shelf of the goal being changed.
    private var goalShelf: ShelfCollection? { shelf.collections.first { $0.id == goal?.shelfId } }
    private var used: ShelfCollection? { usable.first { $0.id.uuidString == use } }

    /// What's on the list already, then what's still ahead: reading now, then want to read.
    private var choices: [ShelfEntry] {
        let rest = shelf.entries.filter { !original.contains($0.id) }
        return shelf.entries.filter { original.contains($0.id) }
            + rest.filter { $0.status == "reading" }
            + rest.filter { $0.status == "want_to_read" }
    }

    private var pace: String? {
        let ids = used.map { Set($0.entryIds) } ?? picked
        return ShelfGoal.pace(.init(statuses: shelf.entries.filter { ids.contains($0.id) }.map(\.status)), finishBy: finishBy, today: today)
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                Form {
                    if !usable.isEmpty {
                        Section {
                            StackedPicker(
                                title: "Which books", selection: $use,
                                options: [(value: "", label: "Books I pick")] + usable.map { (value: $0.id.uuidString, label: "Everything on \($0.name)") }
                            )
                        }
                    }
                    if goal == nil, used == nil {
                        Section {
                            TextField("Winter reading", text: $name)
                                .textInputAutocapitalization(.words)
                                .submitLabel(.done)
                        } header: {
                            Text("Name the list")
                        } footer: {
                            Text("It becomes a shelf in your library. Friends who can see your library see the shelf, but not your goal.")
                        }
                    }
                    Section {
                        Toggle("Finish by a day", isOn: $hasDay)
                        if hasDay {
                            DatePicker(
                                "Finish by", selection: $day,
                                in: Self.local(today) ... Self.local(FinishPlan.latest(today: today)),
                                displayedComponents: .date
                            )
                        }
                    } footer: {
                        if let pace { Text(pace) }
                    }
                    if let error { Section { Text(error).foregroundStyle(Theme.danger).id(Self.errorAnchor) } }
                    if used == nil { booksSection }
                    if goal != nil {
                        Section {
                            DestructiveButton("Remove the goal") { save(removing: true) }
                        } footer: {
                            Text("The shelf and its books stay in your library.")
                        }
                    }
                }
                .themedForm()
                .disabled(isSaving)
                .scrollDismissesKeyboard(.interactively)
                .navigationTitle(goalShelf?.name ?? "Books to read")
                .navigationBarTitleDisplayMode(.inline)
                .sheetCloseToolbarItem()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { save() }.disabled(isSaving || (used == nil && picked.isEmpty))
                    }
                }
                .onChange(of: failures) {
                    Task {
                        // Once the reason has a row, or there is nothing to scroll to.
                        try? await Task.sleep(for: .milliseconds(100))
                        withAnimation { proxy.scrollTo(Self.errorAnchor, anchor: .center) }
                    }
                }
            }
        }
        .sheetClose("Cancel", unsaved: TypedText.changed(name, from: ""))
        .onAppear {
            // Once: coming back to the sheet must not undo what was ticked.
            guard !started else { return }
            started = true
            original = Set(goalShelf?.entryIds ?? [])
            picked = original
        }
    }

    private var booksSection: some View {
        let choices = self.choices
        let needle = query.trimmingCharacters(in: .whitespaces)
        let found = needle.isEmpty ? choices : choices.filter { entry in
            ([entry.book.title] + entry.book.authors).contains { $0.localizedCaseInsensitiveContains(needle) }
        }
        return Section {
            if choices.count > Self.searchFrom {
                TextField("Search your library", text: $query).autocorrectionDisabled()
            }
            ForEach(found) { choice($0) }
            if found.isEmpty {
                Text(needle.isEmpty ? "Add books to Want to read and they show up here." : "No matches in your library.")
                    .foregroundStyle(Theme.inkMuted)
            }
        } header: {
            Text(picked.isEmpty ? "Books" : "Books (\(picked.count))")
        }
    }

    private func choice(_ entry: ShelfEntry) -> some View {
        let on = picked.contains(entry.id)
        let detail = entry.status == "finished" ? "Finished" : entry.book.authors.joined(separator: ", ")
        // At the largest text sizes a line holds a word or two, so names run on instead of being cut.
        let large = typeSize.isAccessibilitySize
        return Button {
            if on { picked.remove(entry.id) } else { picked.insert(entry.id) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(on ? AnyShapeStyle(PageAccentStyle()) : AnyShapeStyle(Theme.inkFaint))
                BookCoverView(title: entry.book.title, author: entry.book.authors.first, url: entry.coverUrl.flatMap(URL.init(string:)), width: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(entry.book.title).font(.subheadline).foregroundStyle(Theme.ink).lineLimit(large ? nil : 2)
                    if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(large ? nil : 1) }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(detail.isEmpty ? entry.book.title : "\(entry.book.title), \(detail)")
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func save(removing: Bool = false) {
        error = nil
        var newName: String?
        if goal == nil, used == nil {
            switch Bookcase.validateShelfName(name, existing: shelf.collections.map(\.name)) {
            case .failure(let problem):
                error = problem.localizedDescription
                failures += 1
                return
            case .success(let clean):
                newName = clean
            }
        }
        isSaving = true
        Task {
            do {
                if removing, let goal {
                    try await api.removeShelfGoal(goal.shelfId)
                } else {
                    try await api.saveShelfGoal(
                        shelfId: goal?.shelfId ?? used?.id, name: newName,
                        entryIds: used == nil ? Array(picked) : nil, finishBy: finishBy
                    )
                    Haptics.success()
                }
                await onSaved()
                dismiss()
            } catch {
                self.error = "Couldn't \(removing ? "remove" : "save") the goal. \(ErrorText.reason(error))"
                failures += 1
            }
            isSaving = false
        }
    }
}

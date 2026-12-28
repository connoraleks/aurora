import SwiftUI

/// One stack of your Library opened: its books in your order. Drag a cover onto another to
/// rearrange, or down to the bar that shows meanwhile to take it out (also in its menu); rename or unstack from the ⋯ menu. Mirrors
/// /shelf?stack=<id> on the web.
struct StackView: View {
    let api: AuroraAPI
    let stackId: UUID
    let layout: BookcaseLayout
    let localCover: (ShelfEntry) -> UIImage?
    let inApp: (ShelfEntry) -> Bool
    @Environment(ShelfModel.self) private var shelf
    @Environment(BookActions.self) private var actions
    @Environment(\.dismiss) private var dismiss
    /// Your shelf style, as the Library last loaded it: the stack stands on the same boards.
    @AppStorage(ShelfLook.storageKey) private var shelfLookStored = ""
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmUnstack = false
    @State private var error: String?

    private var name: String { shelf.stackNames[stackId] ?? "Stack" }

    private var entries: [ShelfEntry] { shelf.entries(inStack: stackId) }

    /// "2024–26" when the stack's books were read over more than one year.
    private var years: String? { Bookcase.stackYears(entries) }

    private var sections: [Bookcase.Section<ShelfEntry>] {
        guard let first = entries.first else { return [] }
        let title: String
        if first.status != "finished" {
            title = Bookcase.statusTitles[first.status] ?? ""
        } else if let years {
            title = "Read \(years)"
        } else {
            title = first.finishedOn.map { "Read in \($0.prefix(4))" } ?? "Read, date unknown"
        }
        return [Bookcase.Section(id: "stack-\(stackId.uuidString)", title: title, entries: entries)]
    }

    /// Under each book: its number in the series the stack shares, and the year it was read
    /// when the stack reaches across years ("#2 · 2025").
    private func note(_ entry: ShelfEntry) -> BookNote {
        let number = Bookcase.sharedSeries(entries) == nil ? nil : SeriesShelf.placement(entry.bookcaseSeries)?.position
        let year = years != nil && entry.status == "finished" ? entry.finishedOn.map { String($0.prefix(4)) } : nil
        return BookNote(number: number, year: year)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Drag a cover onto another to rearrange the stack, or down to “Take out of the stack” to take it out.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                if let years {
                    Text("You read these over \(years). The stack sits with the year of your latest finish, and every book still counts in the year you read it.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
                if sections.isEmpty {
                    EmptyNote("This stack is empty.", detail: "Its books are back in your library.")
                }
                BookcaseSectionsView(sections: sections, layout: layout, route: { $0 }, library: shelf.entries, localCover: localCover, inApp: inApp,
                                     eager: true, ownEntry: { $0 }, dropOnBook: rearrange(onto:in:_:intent:), note: note,
                                     shelfLook: ShelfLook(stored: shelfLookStored))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .overlay(alignment: .bottom) { TakeOutBar(stack: stackId) }
        // The Library's own watcher hears nothing of a drag over a page opened from it.
        .watchesBookDrags(actions)
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .refreshable { await shelf.refresh() }
        .navigationTitle(name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Group {
                        Button("Rename…", systemImage: "pencil") {
                            newName = name
                            renaming = true
                        }
                        Button("Unstack all", systemImage: "square.stack.3d.up.slash", role: .destructive) { confirmUnstack = true }
                    }
                    .columnMenuItems()
                } label: {
                    Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink)
                }
                .accessibilityLabel("Stack options")
                .columnToolbarMeasured("stack-more")
            }
        }
        .alert("Rename stack", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save", action: rename)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Leave it empty to name the stack after its series or author.")
        }
        .confirmationDialog("Unstack “\(name)”?", isPresented: $confirmUnstack, titleVisibility: .visible) {
            Button("Unstack all", role: .destructive, action: unstackAll)
        } message: {
            Text("Every book stays in your library.")
        }
        .errorAlert($error)
        // A stack left with one book comes apart: back to the Library.
        .onChange(of: entries.count) { _, count in
            if count < 2 { dismiss() }
        }
    }

    /// A book dropped on another in the stack goes just before or after it (your order inside the stack).
    private func rearrange(onto target: ShelfEntry, in section: Bookcase.Section<ShelfEntry>, _ urls: [URL], intent: BookDropIntent) {
        actions.endDrag()
        guard let moved = actions.entry(dropped: urls), moved.id != target.id else { return }
        let current = section.entries.map(\.id)
        guard current.contains(moved.id) else { return }
        let ids = ShelfView.moving(moved.id, onto: target.id, after: intent == .after, in: current)
        Motion.run { shelf.setStackOrder(ids) }
        Haptics.success()
        Task {
            await perform($error) { try await api.reorderStack(stackId, entryIds: ids) }
            if error != nil { await shelf.refresh() }
        }
    }

    private func rename() {
        // Empty: name it after its series (or author) again.
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            await perform($error) { try await api.renameStack(stackId, name: String(trimmed.prefix(60))) }
            await shelf.refresh()
        }
    }

    private func unstackAll() {
        Task {
            await perform($error) { try await api.deleteStack(stackId) }
            await shelf.refresh()
            if error == nil { dismiss() }
        }
    }
}

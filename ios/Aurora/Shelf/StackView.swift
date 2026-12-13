import SwiftUI

/// One stack of your Library opened: its books in your order. Drag a cover onto another to
/// rearrange; hold a book for Take out of stack; rename or unstack from the ⋯ menu. Mirrors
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
    @State private var renaming = false
    @State private var newName = ""
    @State private var confirmUnstack = false
    @State private var error: String?

    private var name: String { shelf.stackNames[stackId] ?? "Stack" }

    private var entries: [ShelfEntry] {
        let members = shelf.entries.filter { shelf.stackOf[$0.id] == stackId }
        return Bookcase.inLibraryOrder(Bookcase.sort(members, by: .recent), shelf.libraryOrder)
    }

    private var sections: [Bookcase.Section<ShelfEntry>] {
        guard let first = entries.first else { return [] }
        let title = first.status == "finished"
            ? first.finishedOn.map { "Read in \($0.prefix(4))" } ?? "Read, date unknown"
            : Bookcase.statusTitles[first.status] ?? ""
        return [Bookcase.Section(id: "stack-\(stackId.uuidString)", title: title, entries: entries)]
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Drag a cover onto another to rearrange the stack. Hold a book to take it out.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                if sections.isEmpty {
                    EmptyNote("This stack is empty.", detail: "Its books are back in your library.")
                }
                BookcaseSectionsView(sections: sections, layout: layout, route: { $0 }, localCover: localCover, inApp: inApp,
                                     eager: true, ownEntry: { $0 }, dropOnBook: rearrange(onto:in:_:intent:))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .scrollContentBackground(.hidden)
        .watchesBookDrags(actions)
        .navigationTitle(name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Rename…", systemImage: "pencil") {
                        newName = name
                        renaming = true
                    }
                    Button("Unstack all", systemImage: "square.stack.3d.up.slash", role: .destructive) { confirmUnstack = true }
                } label: {
                    Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink)
                }
                .accessibilityLabel("Stack options")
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

    /// A book dropped on another in the stack goes just before or after it (your Library order).
    private func rearrange(onto target: ShelfEntry, in section: Bookcase.Section<ShelfEntry>, _ urls: [URL], intent: BookDropIntent) {
        actions.endDrag()
        guard let moved = actions.entry(dropped: urls), moved.id != target.id else { return }
        let current = section.entries.map(\.id)
        guard current.contains(moved.id) else { return }
        let ids = ShelfView.moving(moved.id, onto: target.id, after: intent == .after, in: current)
        withAnimation(.snappy) { shelf.setLibraryOrder(ids) }
        Haptics.success()
        Task {
            await perform($error) { try await api.reorderLibrary(entryIds: ids) }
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

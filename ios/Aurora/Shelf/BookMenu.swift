import SwiftUI

/// What happens when you hold a book on your own shelf: a lifted preview and a menu to log,
/// finish, move, shelve, re-cover, share or remove it, without opening the book page.
/// Attach `.bookActions(_:)` once to a screen, then `.bookMenu(entry)` to each cover or row.
/// Mirrors the website's book menu (src/components/book-menu.tsx).
@MainActor
@Observable
final class BookActions {
    enum Sheet: Identifiable {
        case log(ShelfEntry), finishDate(ShelfEntry), cover(ShelfEntry), newShelf(ShelfEntry)
        var id: String {
            switch self {
            case .log(let e): return "log-\(e.id)"
            case .finishDate(let e): return "finish-\(e.id)"
            case .cover(let e): return "cover-\(e.id)"
            case .newShelf(let e): return "shelf-\(e.id)"
            }
        }
    }

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let text: String
        var undo: (@MainActor () async -> Void)?
        static func == (a: Toast, b: Toast) -> Bool { a.id == b.id }
    }

    var sheet: Sheet?
    var removing: ShelfEntry?
    var toast: Toast?
    var error: String?
    /// The book being dragged around the Library, while the status tray is up (BookDrag.swift).
    var dragging: ShelfEntry?
    @ObservationIgnored var endTask: Task<Void, Never>?

    @ObservationIgnored let api: AuroraAPI
    @ObservationIgnored weak var shelf: ShelfModel?
    @ObservationIgnored weak var library: LibraryStore?

    init(api: AuroraAPI) { self.api = api }

    static let statusOrder = ["reading", "want_to_read", "finished", "did_not_finish"]

    static func statusLabel(_ status: String) -> String {
        Bookcase.statusTitles[status] ?? status
    }

    /// Moves a book to another status. "Read" asks when (the finish-date sheet); the others
    /// happen at once, with Undo.
    func move(_ entry: ShelfEntry, to status: String) {
        guard status != entry.status else { return }
        if status == "finished" {
            sheet = .finishDate(entry)
            return
        }
        let previous = entry.status
        Task {
            await perform(binding(\.error)) { try await self.api.setStatus(shelfEntryId: entry.id, status: status) }
            await shelf?.refresh()
            guard error == nil else { return }
            Haptics.success()
            show("Moved to \(Self.statusLabel(status))") {
                if previous == "finished" {
                    // Back to Read: the date sheet keeps the finish date honest.
                    if let fresh = self.shelf?.entry(id: entry.id) { self.sheet = .finishDate(fresh) }
                } else {
                    try? await self.api.setStatus(shelfEntryId: entry.id, status: previous)
                    await self.shelf?.refresh()
                }
            }
        }
    }

    func finishToday(_ entry: ShelfEntry) {
        Task {
            await perform(binding(\.error)) { try await self.api.finishToday(entry) }
            await shelf?.refresh()
            if error == nil {
                Haptics.success()
                show("Finished. Nice one!")
            }
        }
    }

    func setShelf(_ collection: ShelfCollection, entry: ShelfEntry, on: Bool) {
        Task {
            await perform(binding(\.error)) { try await self.api.setOnCollection(collection.id, entryId: entry.id, on: on) }
            await shelf?.reloadCollections()
            guard error == nil else { return }
            Haptics.success()
            show(on ? "Added to \(collection.name)" : "Taken off \(collection.name)") {
                try? await self.api.setOnCollection(collection.id, entryId: entry.id, on: !on)
                await self.shelf?.reloadCollections()
            }
        }
    }

    func remove(_ entry: ShelfEntry) {
        Task {
            await perform(binding(\.error)) { try await self.api.removeFromShelf(entry.id) }
            guard error == nil else { return }
            // Keep the EPUB on this phone, but stop syncing it to an entry that's gone.
            if let library, let local = library.books.first(where: { $0.shelfEntryId == entry.id }) {
                library.update(local.id) { $0.shelfEntryId = nil; $0.auroraBookId = nil }
            }
            await shelf?.refresh()
            show("Removed \(entry.book.title)")
        }
    }

    func show(_ text: String, undo: (@MainActor () async -> Void)? = nil) {
        let toast = Toast(text: text, undo: undo)
        withAnimation(.snappy) { self.toast = toast }
        Task {
            try? await Task.sleep(for: .seconds(undo == nil ? 2.5 : 5))
            if self.toast == toast { withAnimation(.snappy) { self.toast = nil } }
        }
    }

    private func binding<T>(_ path: ReferenceWritableKeyPath<BookActions, T>) -> Binding<T> {
        Binding(get: { self[keyPath: path] }, set: { self[keyPath: path] = $0 })
    }
}

enum Haptics {
    @MainActor static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    @MainActor static func pickUp() { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
}

/// The long-press menu for one book on the reader's own shelf.
struct BookMenuItems: View {
    let entry: ShelfEntry
    @Environment(BookActions.self) private var actions
    @Environment(ShelfModel.self) private var shelf

    var body: some View {
        if entry.status != "finished" {
            Button("Log progress", systemImage: "plus.circle") { actions.sheet = .log(entry) }
            Button("Finished it today", systemImage: "checkmark.circle") { actions.finishToday(entry) }
        } else {
            Button("Change finish date…", systemImage: "calendar") { actions.sheet = .finishDate(entry) }
        }
        Divider()
        Menu {
            ForEach(BookActions.statusOrder, id: \.self) { status in
                if status == entry.status {
                    Label(BookActions.statusLabel(status), systemImage: "checkmark")
                } else {
                    Button(status == "finished" ? "Read…" : BookActions.statusLabel(status)) {
                        actions.move(entry, to: status)
                    }
                }
            }
        } label: {
            Label("Move to", systemImage: "arrow.right.circle")
            Text(BookActions.statusLabel(entry.status))
        }
        Menu {
            ForEach(shelf.collections) { c in
                let on = c.entryIds.contains(entry.id)
                Button {
                    actions.setShelf(c, entry: entry, on: !on)
                } label: {
                    if on { Label(c.name, systemImage: "checkmark") } else { Text(c.name) }
                }
            }
            if !shelf.collections.isEmpty { Divider() }
            Button("New shelf…", systemImage: "plus") { actions.sheet = .newShelf(entry) }
        } label: {
            Label("Add to shelf", systemImage: "rectangle.stack.badge.plus")
            let count = shelf.collections(containing: entry.id).count
            if count > 0 { Text(count == 1 ? "On 1 shelf" : "On \(count) shelves") }
        }
        Divider()
        Button("Choose cover art", systemImage: "photo") { actions.sheet = .cover(entry) }
        ShareLink(item: AppConfig.webURL.appending(path: "books/\(entry.bookId.uuidString.lowercased())")) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        Divider()
        Button("Remove from library", systemImage: "trash", role: .destructive) { actions.removing = entry }
    }
}

/// The lifted card shown above the menu: the cover, title, and where you are.
struct BookMenuPreview: View {
    let entry: ShelfEntry
    var image: UIImage?

    var body: some View {
        HStack(alignment: .bottom, spacing: 14) {
            BookCoverView(title: entry.book.title, author: entry.book.authors.first, image: image,
                          url: entry.coverUrl.flatMap(URL.init(string:)), width: 96)
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.book.title).font(Theme.display(20)).foregroundStyle(Theme.ink).lineLimit(3)
                if let author = entry.book.authors.first {
                    Text(author).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
                if entry.status == "reading" {
                    AuroraProgressBar(fraction: entry.progressPercent / 100, height: 4)
                    Text("\(Int(entry.progressPercent.rounded()))% read").font(.caption).foregroundStyle(Theme.inkMuted)
                } else {
                    Text(BookActions.statusLabel(entry.status)).font(.caption).foregroundStyle(Theme.inkMuted)
                }
            }
            .frame(width: 170, alignment: .leading)
        }
        .padding(14)
        .background(Theme.surfaceRaised)
    }
}

extension View {
    /// Long-press for the book menu, on a cover or row of the reader's own shelf.
    func bookMenu(_ entry: ShelfEntry, image: UIImage? = nil) -> some View {
        contextMenu {
            BookMenuItems(entry: entry)
        } preview: {
            BookMenuPreview(entry: entry, image: image)
        }
    }

    /// The book menu when this item is on the reader's own shelf; nothing otherwise.
    @ViewBuilder
    func bookMenu(ifOwn entry: ShelfEntry?, image: UIImage? = nil) -> some View {
        if let entry { bookMenu(entry, image: image) } else { self }
    }

    /// Hosts the sheets, the remove confirmation and the Undo toast for book menus on this
    /// screen. Put it on the screen's NavigationStack.
    func bookActions(_ actions: BookActions) -> some View {
        modifier(BookActionsHost(actions: actions))
    }
}

private struct BookActionsHost: ViewModifier {
    @Bindable var actions: BookActions
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library

    func body(content: Content) -> some View {
        content
            .environment(actions)
            .onAppear {
                actions.shelf = shelf
                actions.library = library
            }
            .sheet(item: $actions.sheet) { sheet in
                switch sheet {
                case .log(let entry):
                    LogProgressSheet(api: actions.api, entry: entry) { await shelf.refresh() }
                case .finishDate(let entry):
                    FinishDateSheet(api: actions.api, entry: entry) { await shelf.refresh() }
                case .cover(let entry):
                    CoverPickerSheet(api: actions.api, bookId: entry.bookId, title: entry.book.title) { await shelf.refresh() }
                case .newShelf(let entry):
                    ShelfNameSheet(title: "New shelf", existing: shelf.collections.map(\.name)) { name, _ in
                        try await actions.api.createCollection(name: name, entryId: entry.id)
                        await shelf.reloadCollections()
                    }
                }
            }
            .confirmationDialog(
                "Remove “\(actions.removing?.book.title ?? "")” from your library?",
                isPresented: Binding(get: { actions.removing != nil }, set: { if !$0 { actions.removing = nil } }),
                titleVisibility: .visible
            ) {
                Button("Remove", role: .destructive) {
                    if let entry = actions.removing { actions.remove(entry) }
                }
            } message: {
                Text("Its progress history, rating and review go too. Books on this phone stay in the reader.")
            }
            .overlay(alignment: .bottom) {
                if let toast = actions.toast {
                    UndoToast(toast: toast) { actions.toast = nil }
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .errorAlert($actions.error)
    }
}

/// "Moved to Read · Undo" at the bottom of the screen.
struct UndoToast: View {
    let toast: BookActions.Toast
    let dismiss: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Text(toast.text).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(2)
            if let undo = toast.undo {
                Button("Undo") {
                    dismiss()
                    Task { await undo() }
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
        .padding(.horizontal, 20)
        .accessibilityElement(children: .combine)
    }
}

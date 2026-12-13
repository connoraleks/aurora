import SwiftUI

/// Connects an imported file to a book on the reader's Aurora shelf, so reading here
/// moves their progress (and spoiler gate) in their clubs.
struct LinkBookSheet: View {
    let book: LocalBook
    let api: AuroraAPI
    let library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var shelf: [ShelfEntry] = []
    @State private var isLoading = true
    @State private var isWorking = false
    @State private var error: String?

    private var suggested: [ShelfEntry] {
        shelf.filter { entry in
            if let isbn = book.isbn13, entry.book.isbn13 == isbn { return true }
            return TitleMatch.matches(entry.book.title, book.title)
        }
    }

    private var others: [ShelfEntry] {
        let ids = Set(suggested.map(\.id))
        return shelf.filter { !ids.contains($0.id) && $0.status != "finished" }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Reading here will update your progress on Book Worms, so your club discussions unlock as you go. Only your position is shared, never the book file.")
                        .font(.callout)
                        .foregroundStyle(Theme.inkMuted)
                }

                if isLoading {
                    Section { ProgressView().frame(maxWidth: .infinity) }
                } else {
                    if !suggested.isEmpty {
                        Section("Looks like this one") {
                            ForEach(suggested) { row($0) }
                        }
                    }
                    Section {
                        Button {
                            addAsNew()
                        } label: {
                            Label("Add \u{201C}\(book.title)\u{201D} to my library", systemImage: "plus.circle")
                        }
                        .disabled(isWorking)
                    } footer: {
                        Text("Uses the title, authors and ISBN from the file. If someone already added this book, it links to theirs.")
                    }
                    if !others.isEmpty {
                        Section("Or pick from your library") {
                            ForEach(others) { row($0) }
                        }
                    }
                }

                if let error {
                    Section { Text(error).foregroundStyle(Theme.danger) }
                }
            }
            .navigationTitle("Link to Book Worms")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") { dismiss() }
                }
            }
            .task { await loadShelf() }
        }
    }

    private func row(_ entry: ShelfEntry) -> some View {
        Button {
            link(to: entry)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.book.title).foregroundStyle(Theme.ink)
                Text(entry.book.authors.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(Theme.inkMuted)
            }
        }
        .disabled(isWorking)
    }

    private func loadShelf() async {
        do {
            shelf = try await api.shelf()
        } catch {
            self.error = "Couldn't load your library. \(error.localizedDescription)"
        }
        isLoading = false
    }

    private func link(to entry: ShelfEntry) {
        library.update(book.id) {
            $0.shelfEntryId = entry.id
            $0.auroraBookId = entry.bookId
            // Start from the server's position so the first sync isn't a step backwards by accident.
            $0.lastSyncedPercent = entry.progressPercent
            $0.lastSyncedAt = Date()
        }
        dismiss()
    }

    private func addAsNew() {
        isWorking = true
        error = nil
        Task {
            do {
                let bookId = try await api.upsertBook(title: book.title, authors: book.authors, isbn13: book.isbn13)
                let entry = try await api.ensureShelfEntry(bookId: bookId)
                // A comic file adds a comic: an issue, a collection or manga.
                if let kind = book.comic?.suggestedKind {
                    try? await api.setComicKind(bookId: bookId, kind: kind)
                }
                link(to: entry)
            } catch {
                self.error = "Couldn't add it. \(error.localizedDescription)"
            }
            isWorking = false
        }
    }
}

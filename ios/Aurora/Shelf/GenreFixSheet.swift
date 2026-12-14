import SwiftUI

/// Which genre shelf your copy sits on when your Library is arranged by genre. Sets it for
/// your copy only, when the catalog has no genre for the book or one you disagree with.
/// Matches the website's "Genre…" in a book's ⋯ menu.
struct GenreFixSheet: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    let onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    /// A slug of Genres, or nil for the book's own genre.
    @State private var picked: String?
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Shelve this book under", selection: $picked) {
                        Text("The book’s own genre").tag(String?.none)
                        ForEach(Genres.all, id: \.slug) { genre in
                            Text(genre.label).tag(String?.some(genre.slug))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Shelve this book under")
                } footer: {
                    Text("Only changes your copy, for arranging your Library by genre.")
                }
                if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
            }
            .navigationTitle("Genre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(saving) }
            }
            .onAppear { picked = entry.genre.flatMap { Genres.known($0) ? $0 : nil } }
        }
        .presentationDetents([.medium, .large])
    }

    private func save() {
        saving = true
        Task {
            do {
                try await api.setGenre(shelfEntryId: entry.id, genre: picked)
                dismiss()
                await onSaved()
            } catch {
                self.error = "Couldn't save that. \(error.localizedDescription)"
                saving = false
            }
        }
    }
}

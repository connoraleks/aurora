import SwiftUI

/// "Already read" on a book that isn't in the library yet: adds it as read, on a date or on
/// one the reader doesn't remember, with an optional rating. Like "Read it before", it counts
/// toward that year's books (when dated) but adds nothing to time read or streaks. Mirrors
/// the web book page.
struct AlreadyReadSheet: View {
    let api: AuroraAPI
    let bookId: UUID
    let title: String
    let onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var remembers = false
    @State private var date = Date.now
    @State private var rating = 0
    @State private var isSaving = false
    @State private var error: FormError?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("I remember when I finished", isOn: $remembers)
                    if remembers {
                        DatePicker("Finished on", selection: $date, in: ...Date.now, displayedComponents: .date)
                    }
                } footer: {
                    Text(remembers
                        ? "Counts toward that year's books. Books you read before adding them don't add to your time read."
                        : "It goes in your history as read, without counting toward any year or your time read.")
                }
                Section("Your rating (optional)") {
                    HStack {
                        StarPicker(rating: $rating)
                        Spacer(minLength: 8)
                        if rating > 0 {
                            AccentButton("Clear") { rating = 0 }.font(.subheadline)
                        }
                    }
                    Text(rating > 0 ? Review.formatStars(rating) : "Not rated")
                        .font(.caption).foregroundStyle(Theme.inkMuted)
                }
                FormErrorSection(error)
            }
            .themedForm()
            .showsFormError(error)
            .navigationTitle("Already read")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { ConfirmButton("Add", action: save).disabled(isSaving) }
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium, .large])
    }

    private func save() {
        isSaving = true
        error = nil
        let day = remembers ? FinishDateSheet.localDay.string(from: date) : nil
        Task {
            do {
                try await api.shelveAsRead(bookId: bookId, finishedOn: day, rating: rating > 0 ? rating : nil)
                dismiss()
                // Once the shelf reloads, the book page replaces the preview.
                await onSaved()
            } catch {
                self.error = FormError("Couldn't add \(title). \(ErrorText.reason(error))")
            }
            isSaving = false
        }
    }
}

import SwiftUI

/// "Read it before": finish a book read before it was shelved, on a date or on a date the
/// reader doesn't remember, or fix the finish date of a finished book. Counts toward that
/// year's books but adds nothing to time read or streaks. Mirrors the web book page.
struct FinishDateSheet: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    let onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var remembers: Bool
    @State private var date: Date
    @State private var isSaving = false
    @State private var error: FormError?

    /// `suggested` (YYYY-MM-DD) starts the picker on that day, e.g. a book dropped on "Read in 2024".
    init(api: AuroraAPI, entry: ShelfEntry, suggested: String? = nil, onSaved: @escaping () async -> Void) {
        self.api = api
        self.entry = entry
        self.onSaved = onSaved
        let known = (suggested ?? entry.finishedOn).flatMap { Self.localDay.date(from: $0) }
        _remembers = State(initialValue: known != nil)
        _date = State(initialValue: known ?? .now)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("I remember when", isOn: $remembers)
                    if remembers {
                        DatePicker("Finished on", selection: $date, in: ...Date.now, displayedComponents: .date)
                    }
                } footer: {
                    Text(remembers
                        ? "Counts toward that year's books. Books read before you shelved them don't add to your time read."
                        : "It stays in your library as read, without counting toward any year or your time read.")
                }
                FormErrorSection(error)
            }
            .themedForm()
            .showsFormError(error)
            .navigationTitle(entry.status == "finished" ? "Finish date" : "Read it before")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { ConfirmButton("Save", action: save).disabled(isSaving) }
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium])
    }

    private func save() {
        isSaving = true
        error = nil
        // The picked calendar day, in the reader's own zone.
        let day = remembers ? Self.localDay.string(from: date) : nil
        Task {
            do {
                let point = entry.status == "finished" ? nil : await api.shelfUndoPoint(entry.id)
                try await api.finishEarlier(shelfEntryId: entry.id, day: day)
                ShelfUndo.shared.moved(entry.id, to: "finished", from: point, api: api)
                // Moved to Read with today's date: finished today, so the finish moment plays
                // (the website plays it for the same save).
                if day == Self.localDay.string(from: Date()) { FinishMoment.shared.bookFinished(entry) }
                dismiss()
                await onSaved()
            } catch {
                self.error = FormError("Couldn't save. \(ErrorText.reason(error))")
            }
            isSaving = false
        }
    }

    /// YYYY-MM-DD in the reader's own zone, matching what the date picker shows.
    static var localDay: DateFormatter { DateFormatting.localDay }

    /// "Finished Mar 3, 2019" or "Finished a while ago".
    static func describe(_ finishedOn: String?) -> String {
        finishedOn.flatMap { DateFormatting.text(day: $0, "MMM d, yyyy") }.map { "Finished \($0)" } ?? "Finished a while ago"
    }
}

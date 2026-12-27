import SwiftUI

/// The day the club started its current book and how long ago that was, under the book's author on
/// the club page and its Books page. Nothing to show for a book it hasn't started.
struct ClubReadingSince: View {
    let book: ClubBook

    var body: some View {
        if let line = ClubHub.readingSince(book.startedAt) {
            Text(line)
                .font(.caption)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The day a club aims to finish its book by, under the book on the club page and its Books page.
/// The owner and admins set, change or remove it from here; members see it once there is one. It
/// needs no meeting. The website has the same row (src/components/club-finish-by.tsx).
struct ClubFinishByRow: View {
    let book: ClubBook
    let canEdit: Bool
    let onEdit: () -> Void

    /// Whether there is anything to show: members see no row until a day is set.
    static func shows(_ book: ClubBook, canEdit: Bool) -> Bool { canEdit || book.finishBy != nil }

    var body: some View {
        SectionHeaderRow(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Finish by").font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                Text(ClubHub.finishBy(book.finishBy, today: FinishDateSheet.localDay.string(from: .now)))
                    .font(book.finishBy == nil ? .footnote : .subheadline.weight(.semibold))
                    .foregroundStyle(book.finishBy == nil ? Theme.inkMuted : Theme.ink)
            }
            .accessibilityElement(children: .combine)
        } trailing: {
            if canEdit {
                Button(book.finishBy == nil ? "Set a date" : "Change", action: onEdit)
                    .buttonStyle(.smallPill)
                    .accessibilityLabel(book.finishBy == nil ? "Set a date to finish \(book.book.title) by" : "Change the finish date for \(book.book.title)")
            }
        }
    }
}

/// Picks the day. Like a reader's own `FinishBySheet`, without the pages a day: everyone in the
/// club reads their own copy, and their Goals page works that out for them.
struct ClubFinishBySheet: View {
    let api: AuroraAPI
    let clubId: UUID
    let book: ClubBook
    let onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var day: Date
    @State private var isSaving = false
    @State private var error: FormError?
    private let today: String

    init(api: AuroraAPI, clubId: UUID, book: ClubBook, onSaved: @escaping () async -> Void) {
        self.api = api
        self.clubId = clubId
        self.book = book
        self.onSaved = onSaved
        let today = FinishDateSheet.localDay.string(from: .now)
        self.today = today
        // A date that has passed starts over, where the picker can show it.
        let start = book.finishBy.flatMap { $0 >= today ? $0 : nil } ?? BuddySchedule.addDays(today, ClubHub.finishDays)
        _day = State(initialValue: Self.local(start))
    }

    /// The picker works in the phone's zone, so its days are read and written there too.
    private static func local(_ day: String) -> Date { FinishDateSheet.localDay.date(from: day) ?? .now }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker(
                        "Finish by", selection: $day,
                        in: Self.local(today) ... Self.local(FinishPlan.latest(today: today)),
                        displayedComponents: .date
                    )
                } header: {
                    Text(book.book.title)
                } footer: {
                    Text("The whole club sees this day. Members with the book also see it in their goals.")
                }
                if book.finishBy != nil {
                    Section {
                        DestructiveButton("Remove the date") { save(nil) }
                    }
                }
                FormErrorSection(error)
            }
            .themedForm()
            .showsFormError(error)
            .disabled(isSaving)
            .navigationTitle("Club finish date")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Save") { save(FinishDateSheet.localDay.string(from: day)) }.disabled(isSaving)
                }
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium, .large])
    }

    private func save(_ day: String?) {
        isSaving = true
        error = nil
        Task {
            do {
                try await api.setClubFinishBy(clubId: clubId, clubBookId: book.id, day: day)
                if day != nil { Haptics.success() }
                await onSaved()
                dismiss()
            } catch SocialError.message(let reason) {
                self.error = FormError(reason)
            } catch {
                self.error = FormError("Couldn't \(day == nil ? "remove" : "save") the date. Check your connection and try again.")
            }
            isSaving = false
        }
    }
}

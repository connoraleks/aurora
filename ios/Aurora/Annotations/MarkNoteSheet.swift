import SwiftUI

/// Add or change the note on a highlight: the passage, then a box for your own words.
/// Used by the reader (the highlight's menu and the Highlights list) and by "Your
/// highlights" on a book's page; `onSave` does the saving for each.
struct MarkNoteSheet: View {
    let excerpt: String
    let colour: HighlightColour
    let note: String?
    let onSave: (String?) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text: String
    @State private var isSaving = false
    @State private var error: FormError?
    @FocusState private var focused: Bool

    init(excerpt: String, colour: HighlightColour, note: String?, onSave: @escaping (String?) async throws -> Void) {
        self.excerpt = excerpt
        self.colour = colour
        self.note = note
        self.onSave = onSave
        _text = State(initialValue: note ?? "")
    }

    private var length: Int { text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count }
    private var isOver: Bool { length > BookMarksCopy.noteMax }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color(uiColor: colour.swatch))
                            .frame(width: 4)
                            .accessibilityHidden(true)
                        Text(excerpt)
                            .font(Theme.display(16, weight: .regular))
                            .lineLimit(6)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Highlight: \(excerpt)")
                }
                Section {
                    TextField("What made you mark this?", text: $text, axis: .vertical)
                        .lineLimit(3 ... 10)
                        .focused($focused)
                        .accessibilityLabel("Your note")
                } footer: {
                    HStack(alignment: .firstTextBaseline) {
                        Text("Only you see your highlights and notes.")
                        Spacer(minLength: 8)
                        if isOver {
                            Text("\(Words.formatCount(length)) / \(Words.formatCount(BookMarksCopy.noteMax))")
                                .monospacedDigit()
                                .foregroundStyle(Theme.danger)
                        }
                    }
                }
                FormErrorSection(error)
            }
            .readableColumn()
            .themedForm(plain: Color(.systemGroupedBackground))
            .showsFormError(error)
            .navigationTitle(note?.isEmpty == false ? "Edit note" : "Add a note")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton(isSaving ? "Saving…" : "Save", action: save).disabled(isSaving || isOver)
                }
            }
            .onAppear { focused = true }
        }
        .sheetClose("Cancel", unsaved: TypedText.changed(text, from: note ?? ""))
        .presentationDetents([.medium, .large])
    }

    private func save() {
        isSaving = true
        error = nil
        Task {
            do {
                try await onSave(BookMarksCopy.cleanNote(text))
                dismiss()
            } catch {
                self.error = FormError((error as? SocialError)?.errorDescription ?? "Couldn't save the note. Try again.")
            }
            isSaving = false
        }
    }
}

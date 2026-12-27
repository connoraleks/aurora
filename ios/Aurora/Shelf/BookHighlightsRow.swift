import SwiftUI

/// "Your highlights" in a book's "More" card: the highlights you made in the reader, on any
/// of your devices, in book order with their notes. Only you see them. The row is left out
/// until you have one, so a book you read on paper doesn't carry an empty row. Same as
/// HighlightsRow on the website.
struct BookHighlightsRow: View {
    let api: AuroraAPI
    let bookId: UUID
    let title: String
    let authors: [String]
    /// Changes when the highlights may have (the reader was open): loads them again.
    var version = 0
    @State private var marks: [BookMark] = []
    @State private var noteTarget: BookMark?
    @State private var removing: BookMark?
    @State private var error: String?

    private struct LoadKey: Hashable {
        let bookId: UUID
        let version: Int
    }

    var body: some View {
        // Always in the card, so it can load; it takes no room until there is a highlight.
        VStack(alignment: .leading, spacing: 0) {
            if !marks.isEmpty {
                BookMoreRow(icon: "highlighter", label: "Your highlights", value: BookMarksCopy.summary(marks)) {
                    Text("From the reader. Only you see these.")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(marks) { mark in
                        BookMarkRowView(
                            mark: mark,
                            bookId: bookId,
                            shareText: BookMarksCopy.shareText(excerpt: mark.excerpt, note: mark.note, title: title, authors: authors),
                            onNote: { noteTarget = mark },
                            onRemove: { removing = mark }
                        )
                    }
                }
            }
        }
        .task(id: LoadKey(bookId: bookId, version: version)) { await load() }
        .sheet(item: $noteTarget) { mark in
            MarkNoteSheet(excerpt: mark.excerpt, colour: mark.color.flatMap(HighlightColour.init) ?? .yellow, note: mark.note) { note in
                try await api.saveMarkNote(id: mark.id, note: note)
                await changed()
            }
        }
        .confirmationDialog(
            "Remove this highlight?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { mark in
            Button("Remove", role: .destructive) {
                Task {
                    await perform($error) { try await api.removeMark(id: mark.id) }
                    await changed()
                }
            }
        } message: { _ in
            Text("It goes from the reader too, on all your devices.")
        }
        .errorAlert($error)
    }

    /// What's on the account, once anything made on this device just now has been sent.
    private func load() async {
        await AnnotationSync.shared.sync()
        if let fresh = try? await api.bookMarks(bookId: bookId) { marks = fresh }
    }

    /// After a change made here: show it, and bring this device's own copy in step.
    private func changed() async {
        if let fresh = try? await api.bookMarks(bookId: bookId) { marks = fresh }
        await AnnotationSync.shared.sync()
    }
}

/// One of your highlights on a book's page: the passage beside a bar in its colour, your
/// note, its chapter, and a menu to copy it, share it, write a note or remove it.
struct BookMarkRowView: View {
    let mark: BookMark
    let bookId: UUID
    let shareText: String
    let onNote: () -> Void
    let onRemove: () -> Void

    private var colour: HighlightColour { mark.color.flatMap(HighlightColour.init) ?? .yellow }
    private var note: String? { mark.note.flatMap { $0.isEmpty ? nil : $0 } }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 1)
                .fill(Color(uiColor: colour.swatch))
                .frame(width: 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 8) {
                Text(mark.excerpt)
                    .font(Theme.display(17, weight: .regular))
                    .lineSpacing(4)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if let note {
                    Text(note)
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let chapter = mark.chapterTitle, !chapter.isEmpty {
                    Text(chapter).font(.caption).foregroundStyle(Theme.inkFaint)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Menu {
                menuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.inkMuted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Highlight options")
            // A 44 pt tap area that takes up the room of the 36 pt mark it is drawn as.
            .padding(-4)
        }
        .heldMenu { menuItems }
    }

    /// What the ⋯ offers; holding the highlight opens the same menu.
    @ViewBuilder private var menuItems: some View {
        Button(note == nil ? "Add a note" : "Edit note", systemImage: "note.text", action: onNote)
        Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = shareText }
        ShareLink(item: QuoteCopy.withLink(shareText, bookId: bookId)) { Label("Share", systemImage: "square.and.arrow.up") }
        Button("Remove", systemImage: "trash", role: .destructive, action: onRemove)
    }
}

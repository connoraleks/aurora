import SwiftUI

/// Opens the list of EPUBs and comics on this phone.
struct PhoneBooksRoute: Hashable {}

/// The EPUBs imported on this phone, pushed from the Library tab. Importing lives on the
/// Library tab itself (its + menu, and files shared to the app).
struct PhoneBooksView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions
    let api: AuroraAPI

    @State private var openBook: LocalBook?
    @State private var linkingBook: LocalBook?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(library.sortedBooks) { book in
                    Button { openBook = book } label: { BookRow(book: book, cover: library.coverImage(for: book)) }
                        .buttonStyle(.plain)
                        .contextMenu { PhoneBookMenu(book: book, linkingBook: $linkingBook) }
                    Divider().overlay(Theme.line)
                }
                Text("Books stay on this device. Only your reading position is shared with Aurora. Press and hold a book to link or remove it.")
                    .font(.caption)
                    .foregroundStyle(Theme.inkFaint)
                    .padding(.top, 14)
            }
            .glassPanel(padding: 16)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("On this \(DeviceName.casual)")
        .toolbarBackground(.hidden, for: .navigationBar)
        .fullScreenCover(item: $openBook) { book in
            OpenBookView(book: book, library: library, sessions: sessions, api: api)
        }
        .sheet(item: $linkingBook) { book in
            LinkBookSheet(book: book, api: api, library: library)
        }
    }
}

/// Link or remove an imported EPUB.
struct PhoneBookMenu: View {
    let book: LocalBook
    @Binding var linkingBook: LocalBook?
    @Environment(LibraryStore.self) private var library

    var body: some View {
        Button(book.isLinked ? "Change Book Worms link" : "Link to Book Worms", systemImage: "link") {
            linkingBook = book
        }
        Button("Remove from this device", systemImage: "trash", role: .destructive) {
            library.remove(book)
        }
    }
}

private struct BookRow: View {
    let book: LocalBook
    let cover: UIImage?

    var body: some View {
        HStack(spacing: 14) {
            BookCoverView(title: book.title, author: book.authors.first, image: cover, width: 52)

            VStack(alignment: .leading, spacing: 6) {
                Text(book.title)
                    .font(Theme.display(17))
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                Text(book.authorLine)
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .lineLimit(1)
                HStack(spacing: 8) {
                    AuroraProgressBar(fraction: book.percent / 100)
                    Text("\(Int(book.percent.rounded()))%")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.inkMuted)
                    if !book.isLinked {
                        Image(systemName: "icloud.slash")
                            .font(.caption)
                            .foregroundStyle(Theme.inkFaint)
                            .accessibilityLabel("Not linked to Book Worms")
                    }
                }
            }
        }
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

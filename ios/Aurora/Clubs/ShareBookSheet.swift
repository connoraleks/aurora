import SwiftUI

/// "Share one of your books" with the club: pick one of your files, say which book in your library
/// it is. A copy goes to your own iCloud, for clubmates to open there. Each member who shares a book
/// adds one copy for the club, so nobody says a number.
struct ShareBookSheet: View {
    let model: ClubLibraryModel
    @Environment(\.dismiss) private var dismiss
    @Environment(LibraryStore.self) private var library
    @State private var query = ""
    @State private var chosen: LocalBook?

    init(model: ClubLibraryModel) { self.model = model }

    private var found: [LocalBook] { BookLending.shareable(library.books, query: query) }
    private var hasNone: Bool { library.books.allSatisfy(\.isBorrowed) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if hasNone {
                        EmptyNote("No books of your own here yet", detail: "Add an ebook, comic or audiobook to Book Worms from your Library first. Then you can share it with your club.")
                    } else {
                        list
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 32)
                .readableColumn()
            }
            .scrollDismissesKeyboard(.interactively)
            .ambientBackground()
            .scrollContentBackground(.hidden)
            .navigationTitle("Share a book")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
            .navigationDestination(item: $chosen) { book in
                ShareBookDetails(model: model, file: book) { dismiss() }
            }
        }
        .sheetClose()
        .followsAppTheme()
    }

    @ViewBuilder
    private var list: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").foregroundStyle(Theme.inkFaint)
            TextField("Title or author", text: $query)
                .autocorrectionDisabled()
                .submitLabel(.search)
        }
        .glassField()
        if found.isEmpty {
            EmptyNote("No matches", detail: "Try fewer words.")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                DividedRows(found) { row($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
        }
    }

    private func row(_ book: LocalBook) -> some View {
        Button { chosen = book } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(3)
                    Text(([BookLending.name(book.format)] + book.authors).joined(separator: " · ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkFaint).accessibilityHidden(true)
            }
            .multilineTextAlignment(.leading)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Which book it is, and the button that shares it.
private struct ShareBookDetails: View {
    let model: ClubLibraryModel
    let file: LocalBook
    let done: () -> Void
    @Environment(ShelfModel.self) private var shelf
    /// The reader's own pick, over what the app made of it.
    @State private var picked: ShelfEntry?
    @State private var picking = false
    @State private var error: String?

    private var entry: ShelfEntry? { picked ?? BookLending.entry(for: file, entries: shelf.entries) }

    /// This club has your copy already.
    private var isShared: Bool {
        guard let entry else { return false }
        return model.files(of: entry.bookId).contains { $0.ownerId == model.me && $0.format == file.format }
    }

    private var clubName: String { model.club?.name ?? "the club" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 14) {
                    if let entry {
                        HStack(spacing: 14) {
                            BookCoverView(title: entry.book.title, author: entry.book.authors.first, url: entry.coverUrl.flatMap(URL.init(string:)), width: 56)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(entry.book.title).font(Theme.display(20)).foregroundStyle(Theme.ink)
                                Text(([BookLending.name(file.format)] + entry.book.authors).joined(separator: " · ")).font(.subheadline).foregroundStyle(Theme.inkMuted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                        }
                        Button("Not this book?") { picking = true }.buttonStyle(.smallPill)
                    } else {
                        Text("Which book is “\(file.title)”?").font(Theme.display(20)).foregroundStyle(Theme.ink)
                        Text("Pick it from your library, so the club sees the right book.")
                            .font(.subheadline)
                            .foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Pick a book") { picking = true }.buttonStyle(.pill)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel()
                if entry != nil {
                    VStack(alignment: .leading, spacing: 14) {
                        Text(BookLending.shareNote)
                            .font(.footnote)
                            .foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(isShared ? "You share this with \(clubName)" : "Share with \(clubName)") { share() }
                            .buttonStyle(.pillWide)
                            .disabled(isShared)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel()
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 32)
            .readableColumn()
        }
        .scrollDismissesKeyboard(.interactively)
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("Share a book")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $picking) {
            LibraryBookPicker(books: shelf.entries.map { SpaceBook($0) }, exclude: [], title: "Pick a book") { book in
                picked = shelf.entry(bookId: book.id)
            }
        }
        .errorAlert($error)
    }

    private func share() {
        guard let entry else { return }
        // Known before a long way to iCloud for nothing.
        if shelf.privateCopies.contains(entry.id) { return error = BookLending.explained("book_is_private") }
        // Its row in the club's library shows how far it is.
        BookPlaces.shared.lending.share(file, as: entry.bookId, with: model.clubId)
        Haptics.success()
        done()
    }
}

/// One of your books on its way to your iCloud, on the club's library page.
struct SharingRow: View {
    let item: BookLending.Sharing
    private let lending = BookPlaces.shared.lending

    init(item: BookLending.Sharing) { self.item = item }

    var body: some View {
        let stuck = lending.stuck[item.id], part = lending.sent[item.id]
        VStack(alignment: .leading, spacing: 8) {
            Text("Sharing \(item.title)").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            if stuck == nil { AuroraProgressBar(fraction: part ?? 0).accessibilityHidden(true) }
            Text(BookLending.sharingText(part, stuck: stuck)).font(.footnote).foregroundStyle(Theme.inkMuted)
            HStack(spacing: 8) {
                if stuck != nil { Button("Try again") { lending.goOnSharing(again: true) }.buttonStyle(.smallPill(selected: true)) }
                Button("Stop") { lending.stopSharing(item) }.buttonStyle(.smallPill).accessibilityLabel("Stop sharing \(item.title)")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
    }
}

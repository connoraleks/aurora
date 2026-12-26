import SwiftUI

/// Opens the list of EPUBs, comics and audiobooks on this phone.
struct PhoneBooksRoute: Hashable, Codable {}

/// The files imported on this phone, pushed from the Library tab. Importing lives on the
/// Library tab itself (its + menu, and files shared to the app).
struct PhoneBooksView: View {
    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions
    let api: AuroraAPI

    @State private var openBook: LocalBook?
    @State private var linkingBook: LocalBook?
    @State private var removingBook: LocalBook?
    @State private var showsFolders = false

    var body: some View {
        ScrollView {
            let upNext = ComicRun.upNext(in: library.books)
            if !upNext.isEmpty {
                NextUpRow(books: upNext, library: library) { openBook = $0 }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
            }
            CloudLibraryCard()
                .padding(.horizontal, 20)
                .padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(library.sortedBooks) { book in
                    Button { openBook = book } label: { BookRow(book: book, cover: library.coverImage(for: book)) }
                        .buttonStyle(.plain)
                        .contextMenu { PhoneBookMenu(book: book, linkingBook: $linkingBook, removing: $removingBook) }
                    Divider().overlay(Theme.line)
                }
                Text("\(CloudLibrary.shared.isOn ? "Ebooks and comics are in your iCloud, and audiobooks stay on this device." : "Books and audiobooks stay on this device.") Only your place in them is shared with Book Worms. Press and hold one to link or remove it.")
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
        .navigationTitle(CloudLibrary.shared.isOn ? "Your files" : "On this \(DeviceName.casual)")
        .floatingNavigationBar()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                // An image label, as on the other pages: iOS builds a title-and-symbol
                // button itself and never says where it ended up in the column.
                Button { showsFolders = true } label: { Image(systemName: "folder").columnGlyph() }
                    .accessibilityLabel("Folders")
                    .columnToolbarMeasured("phone-folders")
            }
        }
        .sheet(isPresented: $showsFolders) {
            FoldersSheet(api: api)
        }
        .fullScreenCover(item: $openBook) { book in
            OpenBookView(book: book, library: library, sessions: sessions, api: api)
        }
        .sheet(item: $linkingBook) { book in
            LinkBookSheet(book: book, api: api, library: library)
        }
        .removesPhoneBook($removingBook, from: library)
    }
}

/// Link or remove an imported file. Removing asks first (`removesPhoneBook` on the screen).
struct PhoneBookMenu: View {
    let book: LocalBook
    @Binding var linkingBook: LocalBook?
    @Binding var removing: LocalBook?

    var body: some View {
        Button(book.isLinked ? "Change Book Worms link" : "Link to Book Worms", systemImage: "link") {
            linkingBook = book
        }
        CloudMenuItems(book: book)
        Button(CloudLibrary.shared.removesEverywhere(book) ? "Remove from all devices" : "Remove from this device", systemImage: "trash", role: .destructive) {
            removing = book
        }
    }
}

extension View {
    /// "Remove … from this device?" for `PhoneBookMenu`: the file is deleted, so it asks first.
    func removesPhoneBook(_ removing: Binding<LocalBook?>, from library: LibraryStore) -> some View {
        let everywhere = removing.wrappedValue.map { CloudLibrary.shared.removesEverywhere($0) } ?? false
        return asksFirst("Remove “\(removing.wrappedValue?.title ?? "this book")” from \(everywhere ? "all your devices" : "this device")?", about: removing, confirm: "Remove",
                         message: "The file is deleted from \(everywhere ? "your iCloud and every device" : "this \(DeviceName.casual)"). What you logged in your library stays.") { book in
            CloudLibrary.shared.remove(book, from: library)
        }
    }
}

/// The next issue of each series you've been reading, one tap from open.
private struct NextUpRow: View {
    let books: [LocalBook]
    let library: LibraryStore
    let onOpen: (LocalBook) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Up next").font(Theme.display(20)).foregroundStyle(Theme.ink)
            PageRow {
                HStack(alignment: .top, spacing: 14) {
                    ForEach(books) { book in
                        Button { onOpen(book) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                BookCoverView(title: book.title, author: book.authors.first, image: library.coverImage(for: book), width: 92)
                                Text(book.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Theme.ink)
                                    .lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                            .frame(width: 92, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Next up: \(book.title)")
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(padding: 16)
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
                if let audio = book.audio {
                    Label("Audiobook · \(LogProgressSheet.hmWords(Int(audio.totalSeconds)))", systemImage: "headphones")
                        .font(.caption)
                        .foregroundStyle(Theme.inkFaint)
                        .lineLimit(1)
                }
                CloudMarkLabel(book: book)
                HStack(spacing: 8) {
                    AuroraProgressBar(fraction: book.percent / 100)
                    Text(Percent.text(book.percent))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(Theme.inkMuted)
                    if !book.isLinked {
                        Image(systemName: "link.badge.plus")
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

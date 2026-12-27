import SwiftUI

/// "Share one of your books" with the club: pick one that is on your own computer, say which book
/// in your library it is and how many copies you have. The file stays on the computer.
struct ShareBookSheet: View {
    let model: ClubLibraryModel
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var chosen: PlaceBook?
    @State private var addingComputer = false
    @State private var looking = true
    private let places = BookPlaces.shared

    init(model: ClubLibraryModel) { self.model = model }

    private var computers: [MyComputer] { places.lending.computers }
    private var books: [PlaceBook] { computers.flatMap(\.books) }
    private var found: [PlaceBook] { PlaceShelf.search(books, for: query) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if computers.isEmpty { connect } else { list }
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
                ShareBookDetails(model: model, file: book, computer: computer(of: book)) { dismiss() }
            }
            .refreshable { await look() }
        }
        .sheetClose()
        .followsAppTheme()
        .sheet(isPresented: $addingComputer) { AddComputerSheet(api: model.api) }
        .task(id: computers.map(\.id)) { await look() }
    }

    private func computer(of book: PlaceBook) -> MyComputer? { computers.first { $0.key == book.key } }

    private func look() async {
        looking = true
        await places.refresh(computers.map(\.key))
        looking = false
    }

    /// Nothing can be shared before there is a computer to share it from.
    private var connect: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect your computer first").font(Theme.display(22)).foregroundStyle(Theme.ink)
            Text("Your club borrows books straight from your own computer. Put Book Worms at home on it once, and leave it on.")
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            Button("Add your computer") { addingComputer = true }.buttonStyle(.pill)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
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
        ForEach(computers.filter { $0.reach.trouble != nil }, id: \.id) { computer in
            Text(computer.reach.trouble?.explained(.computer) ?? "")
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        if books.isEmpty {
            if looking {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 20)
            } else if computers.contains(where: { $0.reach == .ready }) {
                EmptyNote("No books on your computer yet", detail: "Put ebooks, comics or audiobooks in the folder you chose there. Books in your iCloud are copied to it while Book Worms is open on Wi-Fi.")
            }
        } else if found.isEmpty {
            EmptyNote("No matches", detail: "Try fewer words.")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                DividedRows(found) { row($0) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
        }
    }

    private func row(_ book: PlaceBook) -> some View {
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

/// Which book it is, how many copies, and the button that shares it.
private struct ShareBookDetails: View {
    let model: ClubLibraryModel
    let file: PlaceBook
    let computer: MyComputer?
    let done: () -> Void
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    /// The reader's own pick, over what the app made of it.
    @State private var picked: ShelfEntry?
    @State private var picking = false
    @State private var copies = 1
    @State private var saving = false
    @State private var error: String?

    private var entry: ShelfEntry? {
        picked ?? BookLending.entry(for: file, cloudName: computer?.cloudNames[file.id], entries: shelf.entries, library: library.books)
    }

    /// Shared with this club already: then this only changes how many.
    private var shared: BookLending.File? {
        guard let entry else { return nil }
        return model.files(of: entry.bookId).first { $0.ownerId == model.me && $0.format == file.format }
    }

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
                        NumberStepper(title: "Copies you own", value: $copies, range: 1 ... BookLending.maxCopies)
                            .foregroundStyle(Theme.ink)
                        Text(BookLending.shareNote)
                            .font(.footnote)
                            .foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(saving ? "Sharing…" : shared == nil ? "Share with \(model.club?.name ?? "the club")" : "Save") { share() }
                            .buttonStyle(.pillWide)
                            .disabled(saving)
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
        .onChange(of: shared?.copies, initial: true) { _, now in if let now { copies = now } }
        .errorAlert($error)
    }

    private func share() {
        guard let entry, let computer else { return }
        saving = true
        Task {
            let went = await performed($error) {
                try await model.api.shareFile(file.inside, on: computer.id, as: entry.bookId, format: file.format,
                                              copies: min(max(copies, 1), BookLending.maxCopies), clubId: model.clubId)
            }
            if went {
                Haptics.success()
                await BookPlaces.shared.lendingChanged()
                await model.load()
                done()
            }
            saving = false
        }
    }
}

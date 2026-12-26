import SwiftUI

/// Your own file for a book, added from its page: an EPUB, a comic or an audiobook you
/// downloaded, tied straight to the copy you're tracking. (The Library's + adds files whose
/// book isn't known yet.)
@MainActor @Observable final class OwnFileModel {
    /// The file picker is up.
    var picking = false
    private(set) var adding = false
    var error: String?
    /// A file that seems to be another book, waiting for a yes or no.
    private(set) var doubtful: Picked?
    /// The page's link sheet and remove question, for a file already here.
    var linking: LocalBook?
    var removing: LocalBook?

    struct Picked: Identifiable, Equatable {
        let file: LocalBook
        /// Copied in just now, so a "no" takes it off the phone again.
        let isNew: Bool
        var id: UUID { file.id }
    }

    enum Outcome: Equatable {
        case alreadyHere, linkedElsewhere, slotTaken, doubtful, link
    }

    /// What to do with a file picked for `entry`.
    nonisolated static func outcome(for file: LocalBook, entry: ShelfEntry, entries: [ShelfEntry], taken: Set<UUID>) -> Outcome {
        if file.shelfEntryId == entry.id { return .alreadyHere }
        if let other = file.shelfEntryId, entries.contains(where: { $0.id == other }) { return .linkedElsewhere }
        if taken.contains(entry.id) { return .slotTaken }
        let looksRight = FileMatch.looksLike(file, title: entry.book.title, subtitle: entry.book.subtitle, isbn13: entry.book.isbn13)
        return looksRight ? .link : .doubtful
    }

    func add(_ urls: [URL], to entry: ShelfEntry, shelf: ShelfModel, library: LibraryStore, api: AuroraAPI) {
        guard !adding, !urls.isEmpty else { return }
        adding = true
        Task {
            defer { adding = false }
            // The picker is still sliding away; a question asked over it would never show.
            try? await Task.sleep(for: .milliseconds(400))
            for sources in BookImporter.books(in: urls) {
                do {
                    switch try await BookImporter.importBook(from: sources, into: library) {
                    case .added(let file): use(Picked(file: file, isNew: true), for: entry, shelf: shelf, library: library, api: api)
                    case .alreadyInLibrary(let file): use(Picked(file: file, isNew: false), for: entry, shelf: shelf, library: library, api: api)
                    }
                } catch {
                    self.error = "Couldn't add that file. \(ErrorText.reason(error))"
                }
            }
        }
    }

    private func use(_ picked: Picked, for entry: ShelfEntry, shelf: ShelfModel, library: LibraryStore, api: AuroraAPI) {
        let file = picked.file
        switch Self.outcome(for: file, entry: entry, entries: shelf.entries, taken: library.taken(like: file)) {
        case .alreadyHere:
            Haptics.success()
        case .link:
            link(file, to: entry, library: library, api: api)
        case .doubtful:
            // One question at a time: a second doubtful file waits in "Not tracked yet".
            if doubtful == nil { doubtful = picked }
        case .linkedElsewhere:
            error = "That file belongs to another book. “\(file.title)” is already linked to one in your library. You can change its link on that book's page."
        case .slotTaken:
            if picked.isNew { CloudLibrary.shared.takeBack(file, from: library) }
            let kind = file.isAudio ? "an audiobook" : "a file to read"
            error = "This book already has \(kind). Remove it first, under Your files, to use another."
        }
    }

    func link(_ file: LocalBook, to entry: ShelfEntry, library: LibraryStore, api: AuroraAPI) {
        Motion.run { library.link(file.id, to: entry, api: api) }
        Haptics.success()
    }

    func useDoubtful(for entry: ShelfEntry, library: LibraryStore, api: AuroraAPI) {
        guard let picked = doubtful else { return }
        doubtful = nil
        link(picked.file, to: entry, library: library, api: api)
    }

    func dropDoubtful(library: LibraryStore) {
        guard let picked = doubtful else { return }
        doubtful = nil
        if picked.isNew { CloudLibrary.shared.takeBack(picked.file, from: library) }
    }
}

extension FileMatch {
    /// Files already on this phone, not tied to any book, that could be this one: offered by
    /// name beside "Choose a file…".
    static func unlinked(for entry: ShelfEntry, in files: [LocalBook]) -> [LocalBook] {
        let hasReadable = files.contains { $0.shelfEntryId == entry.id && !$0.isAudio }
        let hasAudio = files.contains { $0.shelfEntryId == entry.id && $0.isAudio }
        return files.filter { file in
            guard !file.isLinked, !(file.isAudio ? hasAudio : hasReadable) else { return false }
            if let isbn = file.isbn13, isbn == entry.book.isbn13 { return true }
            guard !plain(file.title).isEmpty else { return false }
            return (file.isComic || sharesAuthor(file.authors, entry.book.authors))
                && looksLike(file, title: entry.book.title, subtitle: entry.book.subtitle)
        }
    }
}

/// "Add your file": a pill that opens the file picker, or, when a file on this phone could be
/// this book, a menu that offers it first.
struct AddOwnFileButton: View {
    let model: OwnFileModel
    let entry: ShelfEntry
    var title = "Add your file"
    let api: AuroraAPI
    @Environment(LibraryStore.self) private var library

    var body: some View {
        let found = FileMatch.unlinked(for: entry, in: library.books).prefix(3)
        Group {
            if model.adding {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Adding your file…")
                }
                .modifier(SmallPillLook())
                .accessibilityElement(children: .combine)
            } else if found.isEmpty {
                Button { model.picking = true } label: { label }
                    .buttonStyle(.smallPill)
                    .accessibilityHint("Choose an EPUB, comic or audiobook from Files")
            } else {
                Menu {
                    Section(found.contains(where: \.isAway) ? "Your files" : "On this \(DeviceName.casual)") {
                        ForEach(found) { file in
                            Button {
                                model.link(file, to: entry, library: library, api: api)
                            } label: {
                                Label("Use “\(file.title)”", systemImage: file.isAudio ? "headphones" : "book")
                                // Two files can carry the same title.
                                Text("\(BookFilesRow.kind(of: file)) · added \(file.addedAt.formatted(date: .abbreviated, time: .shortened))")
                            }
                        }
                    }
                    Button("Choose a file…", systemImage: "folder") { model.picking = true }
                } label: {
                    label.modifier(SmallPillLook())
                }
                .accessibilityLabel(title)
            }
        }
    }

    private var label: some View { Label(title, systemImage: "doc.badge.plus") }
}

/// "Your files" in the book page's More: the files on this phone for the book, each with its
/// link and remove menu, and a way to add the format that's missing.
struct BookFilesRow: View {
    let model: OwnFileModel
    let entry: ShelfEntry
    let api: AuroraAPI
    @Environment(LibraryStore.self) private var library

    var body: some View {
        let files = library.files(for: entry.id)
        let readable = files.first { !$0.isAudio }
        let audio = files.first { $0.isAudio }
        BookMoreRow(icon: "doc", label: "Your files", value: Self.summary(readable: readable, audio: audio)) {
            ForEach(files) { file in
                HStack(spacing: 12) {
                    Image(systemName: file.isAudio ? "headphones" : "book")
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .frame(width: 22)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(file.title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(Self.kind(of: file)).font(.caption).foregroundStyle(Theme.inkMuted)
                        CloudMarkLabel(book: file)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Menu {
                        PhoneBookMenu(book: file, linkingBook: Binding(get: { model.linking }, set: { model.linking = $0 }),
                                      removing: Binding(get: { model.removing }, set: { model.removing = $0 }))
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.inkMuted)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel("Options for \(file.title)")
                    // The dots, not their tap area, line up with the arrows above.
                    .padding(.vertical, -4)
                    .padding(.trailing, -13)
                }
            }
            Text("Read or listen to your own EPUB, comic (CBZ, CBR, PDF) or audiobook (M4B, MP3) here. \(CloudLibrary.shared.isOn ? "Ebooks and comics are kept in your own iCloud, and audiobooks on this \(DeviceName.casual)" : "The file stays on this \(DeviceName.casual)"); only your place is shared.")
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            if readable == nil || audio == nil {
                AddOwnFileButton(model: model, entry: entry, title: readable != nil ? "Add an audiobook" : audio != nil ? "Add an ebook" : "Add your file", api: api)
            }
        }
    }

    static func summary(readable: LocalBook?, audio: LocalBook?) -> String {
        switch (readable, audio) {
        case (nil, nil): "None on this \(DeviceName.casual)"
        case (let book?, nil): book.isComic ? "Comic or PDF" : "Ebook"
        case (nil, _?): "Audiobook"
        case (let book?, _?): book.isComic ? "Comic and audiobook" : "Ebook and audiobook"
        }
    }

    static func kind(of file: LocalBook) -> String {
        if let audio = file.audio { return "Audiobook · \(LogProgressSheet.hmWords(Int(audio.totalSeconds.rounded())))" }
        guard let comic = file.comic else { return "Ebook" }
        return "\(comic.isComicArchive ? "Comic" : "PDF") · \(comic.pageCount == 1 ? "1 page" : "\(comic.pageCount) pages")"
    }
}

extension View {
    /// The file picker, questions and sheets behind a book page's own files.
    func ownFiles(_ model: OwnFileModel, entry: ShelfEntry?, api: AuroraAPI) -> some View {
        modifier(OwnFiles(model: model, entry: entry, api: api))
    }
}

private struct OwnFiles: ViewModifier {
    @Bindable var model: OwnFileModel
    let entry: ShelfEntry?
    let api: AuroraAPI
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library

    func body(content: Content) -> some View {
        content
            // Several at once: the MP3 parts of one audiobook, or the book in both formats.
            .fileImporter(isPresented: $model.picking, allowedContentTypes: BookImporter.contentTypes, allowsMultipleSelection: true) { result in
                if case .success(let urls) = result, let entry { model.add(urls, to: entry, shelf: shelf, library: library, api: api) }
            }
            .alert("Is this the right file?", isPresented: Binding(get: { model.doubtful != nil }, set: { _ in }), presenting: model.doubtful) { _ in
                Button("Use it") { if let entry { model.useDoubtful(for: entry, library: library, api: api) } }
                Button("Cancel", role: .cancel) { model.dropDoubtful(library: library) }
            } message: { picked in
                Text("The file says it's “\(picked.file.title)”. Use it for “\(entry?.book.title ?? "this book")” anyway?")
            }
            .sheet(item: $model.linking) { file in
                LinkBookSheet(book: file, api: api, library: library)
            }
            .removesPhoneBook($model.removing, from: library)
            .errorAlert($model.error)
    }
}

import SwiftUI
import UniformTypeIdentifiers

/// "Where your books live": every place the reader keeps books, and the ones they can add. Pushed
/// from Settings; `PlacesSheet` shows the same page from the Library and Search.
///
/// A new kind of place needs a row under "Add a place" here and nothing else: its own page is
/// `PlaceView`, the same for all of them.
struct PlacesView: View {
    static let title = "Where your books live"

    private let places = BookPlaces.shared
    @State private var signingIn = false
    @State private var addingDropbox = false
    @State private var choosingFolder = false
    @State private var problem: String?
    @State private var addingComputer = false
    @Environment(\.auroraAPI) private var api

    init() {}

    var body: some View {
        Form {
            Group {
                Section {
                    // Always there, also when it's off: it is on every iPhone.
                    row(places.cloud)
                    ForEach(places.keys.filter { $0 != .iCloud }) { key in
                        if let place = places.place(key) { row(place) }
                    }
                } header: {
                    Text("Connect a place once, and your books open from anywhere in the app.")
                        .textCase(nil)
                        .font(.subheadline)
                        .padding(.bottom, 6)
                }
                Section {
                    if places.lending.mine.canLend, api != nil {
                        Adding(name: "Your computer", detail: "Keeps your iCloud books too, and lends to your clubs", symbol: PlaceKind.computer.symbol, action: "Add") { addingComputer = true }
                    }
                    Adding(name: "Home server", detail: "Audiobookshelf, on a computer of your own", symbol: PlaceKind.homeServer.symbol, action: "Connect") { signingIn = true }
                    if places.dropbox.isOffered, places.dropbox.place == nil {
                        Adding(name: "Dropbox", detail: "One folder, just for books", symbol: PlaceKind.dropbox.symbol, action: "Connect") { addingDropbox = true }
                    }
                    Adding(name: "A folder in Files", detail: "Google Drive, OneDrive, a computer or a USB drive", symbol: PlaceKind.folder.symbol, action: "Choose") { choosingFolder = true }
                } header: {
                    Text("Add a place")
                } footer: {
                    Text("Your books stay in your places and your sign-ins stay on this \(DeviceName.model). Book Worms never holds a file, and your clubs only see a book you share with them.")
                }
            }
            .themedRows()
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle(Self.title)
        .navigationBarTitleDisplayMode(.inline)
        .usageScreen("Book places")
        .task {
            await places.lendingChanged()
            await places.refreshIfStale()
        }
        .refreshable { await places.refresh(places.keys) }
        .sheet(isPresented: $signingIn) { HomeServerSheet() }
        .sheet(isPresented: $addingDropbox) { DropboxSheet() }
        .sheet(isPresented: $addingComputer) { if let api { AddComputerSheet(api: api) } }
        .fileImporter(isPresented: $choosingFolder, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            Task {
                do {
                    try await places.folders.add(url)
                    Haptics.success()
                } catch { problem = ErrorText.reason(error) }
            }
        }
        .errorAlert($problem)
    }

    private func row(_ place: any BookPlace) -> some View {
        NavigationLink { PlaceView(key: place.key) } label: { ConnectedPlaceRow(place: place) }
    }

    /// "Home server", "iCloud and 2 more": what Settings says beside the page's name.
    static var summary: String {
        let names = BookPlaces.shared.all.map { $0.name }
        switch names.count {
        case 0: return "On this \(DeviceName.casual)"
        case 1: return names[0]
        case 2: return "\(names[0]) and \(names[1])"
        default: return "\(names[0]) and \(names.count - 1) more"
        }
    }

    /// A place that isn't connected yet. Its button is the whole row.
    private struct Adding: View {
        let name: String
        let detail: String
        let symbol: String
        let action: String
        let perform: () -> Void

        var body: some View {
            Button(action: perform) {
                PlaceRowLabel(name: name, detail: detail, symbol: symbol) {
                    Text(action).accentWords().foregroundStyle(Theme.accent)
                }
            }
            .foregroundStyle(Theme.ink)
            .accessibilityLabel("\(action): \(name). \(detail)")
        }
    }
}

/// The same page as a sheet.
struct PlacesSheet: View {
    init() {}

    var body: some View {
        NavigationStack { PlacesView().sheetCloseToolbarItem() }
            .sheetClose("Done")
            .followsAppTheme()
    }
}

/// Settings > Book files.
struct PlacesSettingsSection: View {
    init() {}

    var body: some View {
        Section {
            NavigationLink { PlacesView() } label: {
                VStack(alignment: .leading, spacing: 2) {
                    Text(PlacesView.title)
                    Text(PlacesView.summary)
                        .font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            }
        } header: {
            Text("Book files")
        } footer: {
            Text("Keep ebooks and comics in your iCloud, or open books from a home server, Dropbox or a folder.")
        }
    }
}

// MARK: - Rows

private struct ConnectedPlaceRow: View {
    let place: any BookPlace

    private var isOff: Bool { place.key == .iCloud && !BookPlaces.shared.cloud.isOn }

    var body: some View {
        PlaceRowLabel(name: place.name, detail: detail, symbol: place.key.kind.symbol) {
            Text(state).foregroundStyle(place.reach.trouble != nil && !isOff ? Theme.danger : Theme.inkMuted)
        }
        .accessibilityElement(children: .combine)
    }

    private var detail: String {
        if isOff { return "Ebooks and comics, on every iPhone and iPad you use" }
        // Told apart only when there are two.
        let servers = BookPlaces.shared.servers.servers
        let address = servers.count > 1 ? servers.first { $0.key == place.key }?.address : nil
        let count = place.reach == .unknown && place.books.isEmpty ? place.key.kind == .folder ? "A folder in Files" : "Looking for books…" : PlaceShelf.count(place.books)
        return [address, count].compactMap { $0 }.joined(separator: " · ")
    }

    private var state: String {
        if isOff { return "Off" }
        return place.reach.trouble?.brief(place.key.kind) ?? "On"
    }
}

/// Symbol, name and a line about it, with a word at the end. In large text they go under each other.
private struct PlaceRowLabel<End: View>: View {
    let name: String
    let detail: String
    let symbol: String
    @ViewBuilder let end: End
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        Group {
            if size.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 6) {
                    icon
                    words
                    end.font(.subheadline)
                }
            } else {
                HStack(spacing: 12) {
                    icon.frame(width: 28)
                    words
                    Spacer(minLength: 0)
                    end.font(.subheadline)
                }
            }
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }

    private var icon: some View {
        Image(systemName: symbol).font(.body).foregroundStyle(Theme.accent).accessibilityHidden(true)
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).foregroundStyle(Theme.ink)
            Text(detail).font(.footnote).foregroundStyle(Theme.inkMuted)
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - One place

/// One place: whether it answers, its books, and letting go of it.
struct PlaceView: View {
    let key: PlaceKey

    @Environment(LibraryStore.self) private var library
    @Environment(SessionLog.self) private var sessions
    @Environment(\.auroraAPI) private var api
    @Environment(\.dismiss) private var dismiss
    private let places = BookPlaces.shared

    @State private var query = ""
    @State private var isLooking = false
    @State private var openBook: LocalBook?
    /// The book tapped last: it opens when it arrives, if this page is still showing.
    @State private var opening: String?
    @State private var asksToLeave = false
    @State private var asksToStop = false
    @State private var signingIn = false
    @State private var problem: String?

    init(key: PlaceKey) { self.key = key }

    private var place: (any BookPlace)? { key == .iCloud ? places.cloud : places.place(key) }
    private var server: HomeServer? { places.servers.servers.first { $0.key == key } }
    private var computer: MyComputer? { places.lending.computers.first { $0.key == key } }
    private var isOn: Bool { key != .iCloud || places.cloud.isOn }

    private static let searchHint = "Title, author or narrator"
    /// Under this many the list is quicker to look through than to search.
    private static let searchFrom = 12

    var body: some View {
        if let place {
            let page = list(place)
            if isOn, place.books.count >= Self.searchFrom {
                page
                    .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Self.searchHint)
                    .searchHint(Self.searchHint, typed: query)
                    .autocorrectionDisabled()
            } else {
                page
            }
        } else {
            // Disconnected while this was open.
            Color.clear.ambientBackground().onAppear { dismiss() }
        }
    }

    private func list(_ place: any BookPlace) -> some View {
        Form {
            Group {
                if isOn, let trouble = place.reach.trouble { troubleSection(trouble) }
                if key == .iCloud { cloudSection }
                if let computer { computerSection(computer) }
                if isOn { booksSection(place) }
                if let server {
                    Section("Signed in") {
                        LabeledContent("Address", value: server.address)
                        LabeledContent("Username", value: server.username)
                    }
                }
                if key.kind == .dropbox, let email = places.dropbox.place?.email {
                    Section("Signed in") { LabeledContent("Account", value: email) }
                }
                if key != .iCloud {
                    Section {
                        DestructiveButton("Disconnect") { asksToLeave = true }
                            .asksFirst("Disconnect “\(place.name)”?", isPresented: $asksToLeave, confirm: "Disconnect", message: leaving) {
                                places.disconnect(key)
                                dismiss()
                            }
                    }
                }
            }
            .themedRows()
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle(place.name)
        .navigationBarTitleDisplayMode(.inline)
        .usageScreen("Book places")
        .task { await look() }
        .refreshable { await places.refresh(key) }
        .onDisappear { opening = nil }
        .fullScreenCover(item: $openBook) { book in
            OpenBookView(book: book, library: library, sessions: sessions, api: api)
        }
        .sheet(isPresented: $signingIn) {
            if let server { HomeServerSheet(again: server) } else { DropboxSheet() }
        }
        .errorAlert($problem)
    }

    private func look() async {
        guard isOn else { return }
        isLooking = true
        await places.refresh(key)
        isLooking = false
    }

    // MARK: Sections

    private func troubleSection(_ trouble: PlaceTrouble) -> some View {
        Section {
            Text(trouble.explained(key.kind)).foregroundStyle(Theme.ink)
            if trouble == .signedOut, key.kind == .homeServer || key.kind == .dropbox {
                AccentButton("Sign in again") { signingIn = true }
            } else if key != .iCloud {
                AccentButton(isLooking ? "Trying…" : "Try again") { Task { await look() } }
                    .disabled(isLooking)
            }
        } footer: {
            if key.kind.keepsItsBooks { Text("Books you downloaded still open.") }
        }
    }

    private var cloudSection: some View {
        let cloud = places.cloud
        let away = library.books.filter { $0.isAway && $0.cloudPath != nil }.count
        return Section {
            Toggle("Keep ebooks and comics in iCloud", isOn: Binding(
                get: { cloud.isOn },
                set: { on in if !on, away > 0 { asksToStop = true } else { cloud.choose(on) } }
            ))
            .asksFirst("Stop keeping books in iCloud on this \(DeviceName.model)?", isPresented: $asksToStop, confirm: "Stop",
                       message: "\(away == 1 ? "1 book that isn't" : "\(away) books that aren't") downloaded will leave this \(DeviceName.model). Your files stay in iCloud Drive, in the Book Worms folder.") {
                cloud.choose(false)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("They stay in the Book Worms folder in your iCloud Drive, so they're on every iPhone and iPad you use. You can add files to that folder yourself. Only you can see them, and they count toward your iCloud storage. Audiobooks aren't kept there.")
                if cloud.isOn, cloud.turnedAway > 0 {
                    Text("Your iCloud storage is full. \(cloud.turnedAway == 1 ? "1 book is" : "\(cloud.turnedAway) books are") waiting for room.").foregroundStyle(Theme.danger)
                }
            }
        }
    }

    private func computerSection(_ computer: MyComputer) -> some View {
        Section {
            if computer.readsICloud {
                Text("This Mac has your iCloud books by itself.").foregroundStyle(Theme.ink)
            } else {
                Toggle("Copy your iCloud books to it", isOn: Binding(get: { places.copiesToComputer }, set: { places.copiesToComputer = $0 }))
                if let copying = computer.copying {
                    LabeledContent("Copying", value: "\(copying.done + 1) of \(copying.of)")
                } else if computer.notCopied > 0 {
                    LabeledContent("Still to copy", value: "\(computer.notCopied)")
                }
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if !computer.readsICloud {
                    Text(places.cloud.isOn
                        ? "Ebooks and comics, over Wi-Fi, while Book Worms is open. A book you delete from iCloud stays on the computer until you delete it there."
                        : "Turn on iCloud under Where your books live first.")
                }
                if !computer.about.reachesOut {
                    Text("Only phones on its own Wi-Fi can reach this computer. To let your clubs in, open Book Worms at home on it.")
                }
            }
        }
    }

    @ViewBuilder
    private func booksSection(_ place: any BookPlace) -> some View {
        let found = PlaceShelf.search(place.books, for: query)
        Section {
            if place.books.isEmpty {
                if isLooking {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Looking for books…").foregroundStyle(Theme.inkMuted)
                    }
                } else if place.reach.trouble == nil {
                    Text(empty).foregroundStyle(Theme.inkMuted)
                }
            } else if found.isEmpty {
                Text("Nothing here matches.").foregroundStyle(Theme.inkMuted)
            }
            ForEach(found) { book in
                PlaceBookRow(book: book, place: place) { open(book) }
            }
        } header: {
            if !place.books.isEmpty {
                ViewThatFits(in: .horizontal) {
                    HStack { Text(PlaceShelf.count(place.books)); Spacer(); everything(place) }
                    VStack(alignment: .leading, spacing: 4) { Text(PlaceShelf.count(place.books)); everything(place) }
                }
                .textCase(nil)
            }
        } footer: {
            if !place.books.isEmpty { Text(note) }
        }
    }

    /// "Download all", or "Stop" while it runs.
    @ViewBuilder
    private func everything(_ place: any BookPlace) -> some View {
        if places.emptying.contains(key) {
            AccentButton("Stop downloading") { places.stopEmptying(key) }.foregroundStyle(Theme.accent)
        } else if place.reach.trouble == nil, place.books.contains(where: { places.here($0) == nil }) {
            AccentButton("Download all") {
                Task {
                    let missed = await places.bringAll(from: key)
                    if missed > 0 { problem = "\(missed == 1 ? "1 book" : "\(missed) books") couldn't be downloaded. Try again in a while." }
                }
            }
            // A heading on Paper gives its own ink to everything in it.
            .foregroundStyle(Theme.accent)
        }
    }

    private var empty: String {
        switch key.kind {
        case .iCloud: "No ebooks or comics yet. The ones you add to Book Worms are kept here."
        case .folder: "No EPUBs or comics in this folder yet."
        case .homeServer: "No books on this server that Book Worms can open."
        case .computer: "No books on this computer yet. Choose its book folders in Book Worms at home."
        case .loan: "You haven't borrowed a book."
        case .dropbox: "Nothing here yet. In your Dropbox, open Apps, then Book Worms, and put ebooks, comics or audiobooks there. Give an audiobook with several files a folder of its own."
        }
    }

    private var note: String {
        switch key.kind {
        case .iCloud: "Tap a book to open it. One that isn't on this \(DeviceName.casual) downloads first."
        case .folder: "Tap a book to open it. Its file is copied to this \(DeviceName.casual), so it works offline and stays if you disconnect the folder."
        case .computer: "Tap a book to download and open it. To share one, open a club's library and choose Share one of your books."
        case .loan: "They leave this \(DeviceName.casual) when their time is up."
        case .homeServer: "Tap a book to download and open it. Downloaded books work without your server, so get them before you go out. Books you track here find their own file."
        case .dropbox: "Tap a book to download and open it. Add more in your Dropbox, in the Book Worms folder under Apps."
        }
    }

    private var leaving: String {
        if key.kind == .computer {
            return "Your clubs can't borrow from it any more, and books they have go back. Books you downloaded stay on this \(DeviceName.casual). Nothing on the computer is deleted."
        }
        return elsewhere
    }

    private var elsewhere: String {
        key.kind.keepsItsBooks
            ? "Books you downloaded stay on this \(DeviceName.casual). The others leave your files. Nothing \(key.kind == .dropbox ? "in" : "on") \(key.kind.yours) is deleted."
            : "Books already copied from it stay. Nothing in the folder itself is deleted."
    }

    // MARK: Opening

    private func open(_ book: PlaceBook) {
        if let copy = places.here(book) { return openBook = copy }
        opening = book.id
        Task {
            do {
                let copy = try await places.bring(book)
                guard opening == book.id, openBook == nil else { return }
                opening = nil
                openBook = copy
            } catch is CancellationError {
            } catch {
                // The place's own trouble shows at the top of the page.
                if opening == book.id, place?.reach.trouble == nil { problem = ErrorText.reason(error) }
            }
        }
    }
}

/// A book in a place: its cover, whether it's here, and how far a download is.
private struct PlaceBookRow: View {
    let book: PlaceBook
    let place: any BookPlace
    let onOpen: () -> Void

    @Environment(LibraryStore.self) private var library
    @Environment(\.dynamicTypeSize) private var size
    @State private var art: UIImage?
    private let places = BookPlaces.shared

    init(book: PlaceBook, place: any BookPlace, onOpen: @escaping () -> Void) {
        self.book = book
        self.place = place
        self.onOpen = onOpen
    }

    var body: some View {
        let copy = place.copy(of: book, in: library)
        let isHere = copy.map { !$0.isAway } ?? false
        let arriving = progress(copy)
        let cover = copy.flatMap(library.coverImage) ?? art
        HStack(spacing: 8) {
            Button(action: onOpen) {
                Group {
                    // In large text the words get the whole row, or they break inside a word.
                    if size.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                picture(copy, cover, isHere: isHere)
                                Spacer(minLength: 0)
                                if arriving == nil, !isHere { arrow }
                            }
                            words(copy, arriving: arriving)
                        }
                    } else {
                        HStack(spacing: 14) {
                            picture(copy, cover, isHere: isHere)
                            words(copy, arriving: arriving)
                            Spacer(minLength: 0)
                            if arriving == nil, !isHere { arrow }
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(arriving != nil)
            .accessibilityHint(isHere ? "Opens it" : "Downloads and opens it")
            if arriving != nil {
                if key == .iCloud {
                    ProgressView()
                } else {
                    Button { places.stop(book.id) } label: {
                        Image(systemName: "stop.circle").font(.title3).foregroundStyle(Theme.accent).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Stop downloading \(book.title)")
                }
            }
        }
        .contextMenu {
            if let copy, isHere { BookFileMenuItems(book: copy) }
        }
        .task(id: cover == nil) {
            guard cover == nil else { return }
            art = await PlaceCovers.shared.cover(of: book, in: place)
        }
    }

    private var key: PlaceKey { place.key }

    private func picture(_ copy: LocalBook?, _ cover: UIImage?, isHere: Bool) -> some View {
        BookCoverView(title: copy?.title ?? book.title, author: book.authors.first, image: cover, width: 44)
            .opacity(isHere ? 1 : 0.7)
    }

    private func words(_ copy: LocalBook?, arriving: Double??) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(copy?.title ?? book.title)
                .font(Theme.display(16))
                .foregroundStyle(Theme.ink)
                .lineLimit(size.isAccessibilitySize ? nil : 2)
            Text(detail(copy, arriving: arriving))
                .font(.caption)
                .foregroundStyle(Theme.inkMuted)
                .lineLimit(size.isAccessibilitySize ? nil : 2)
            if let part = arriving.flatMap({ $0 }) { AuroraProgressBar(fraction: part) }
        }
        .multilineTextAlignment(.leading)
    }

    private var arrow: some View {
        Image(systemName: book.isAtHand ? "arrow.down.circle" : "icloud.and.arrow.down")
            .font(.title3)
            .foregroundStyle(Theme.accent)
            .accessibilityHidden(true)
    }

    /// Nil when it isn't on its way, `.some(nil)` until it's known how far.
    private func progress(_ copy: LocalBook?) -> Double?? {
        if let part = places.arriving[book.id] { return .some(part) }
        if let copy, case .iCloud(.downloading(let part)) = places.mark(for: copy) { return .some(part) }
        return nil
    }

    private func detail(_ copy: LocalBook?, arriving: Double??) -> String {
        if let arriving { return BookMarkLabel.downloading(arriving) }
        let author = book.authors.first ?? copy?.authors.first
        if let copy, !copy.isAway {
            let state = ComicRun.isFinished(copy) ? "Read" : copy.percent > 0.5 ? "\(Percent.whole(copy.percent))% \(copy.isAudio ? "heard" : "read")" : "On this \(DeviceName.casual)"
            return [author, state].compactMap { $0 }.joined(separator: " · ")
        }
        if places.failed[book.id] != nil { return "Couldn't download. Tap to try again." }
        let length = book.seconds.map { LogProgressSheet.hmWords(Int($0)) }
        let size = book.size > 0 ? ByteCountFormatter.string(fromByteCount: book.size, countStyle: .file) : book.isAtHand ? nil : "In iCloud"
        return [author, length, size].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Covers a place gave for its lists, kept while the app is open.
@MainActor
final class PlaceCovers {
    static let shared = PlaceCovers()
    private let kept = NSCache<NSString, UIImage>()
    private var none: Set<String> = []

    init() { kept.countLimit = 300 }

    func cover(of book: PlaceBook, in place: any BookPlace) async -> UIImage? {
        if let image = kept.object(forKey: book.id as NSString) { return image }
        guard !none.contains(book.id), let data = await place.cover(of: book, width: 200) else { return nil }
        guard let image = CoverImages.downsample(data, maxPixels: 300) else {
            none.insert(book.id)
            return nil
        }
        kept.setObject(image, forKey: book.id as NSString)
        return image
    }
}

import Foundation
import Observation

/// The app's own folder in the reader's Dropbox as a place: Apps > Book Worms. They put books
/// there, on a computer or in the Dropbox app; the app only reads.
@MainActor
@Observable
final class DropboxPlace: FetchingPlace {
    let id: UUID
    private(set) var reach = PlaceReach.unknown
    private(set) var books: [PlaceBook] = []
    /// Whose Dropbox it is.
    private(set) var email: String?

    @ObservationIgnored private var client: DropboxClient
    @ObservationIgnored private let store: DropboxStore
    @ObservationIgnored private var asking: Task<Void, Never>?

    fileprivate init(id: UUID, signIn: DropboxSignIn, store: DropboxStore) {
        self.id = id
        self.store = store
        client = store.client(signIn, for: id)
        email = signIn.email
        books = store.records.books(of: id)
    }

    var key: PlaceKey { PlaceKey(kind: .dropbox, id: id) }
    var name: String { "Dropbox" }

    fileprivate func signedIn(again signIn: DropboxSignIn) {
        client = store.client(signIn, for: id)
        email = signIn.email
        reach = .unknown
    }

    func refresh() async {
        if let asking { return await asking.value }
        let task = Task {
            do {
                let found = Dropbox.books(try await client.entries(), in: key)
                try Task.checkCancellation()
                reach = .ready
                if found != books {
                    books = found
                    store.records.save(found, for: id)
                }
            } catch {
                note(error)
            }
        }
        asking = task
        await task.value
        asking = nil
    }

    /// What a failure says about Dropbox. One about a single book says nothing.
    private func note(_ error: Error) {
        if let trouble = (error as? DropboxProblem)?.trouble {
            reach = .away(trouble)
        } else if reach == .unknown, !(error is CancellationError) {
            reach = .away(.notAnswering)
        }
    }

    func fetch(_ book: PlaceBook, into folder: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> FetchedBook {
        do {
            let fetched = try await take(book, into: folder, progress: progress)
            reach = .ready
            return fetched
        } catch {
            note(error)
            throw error
        }
    }

    private func take(_ book: PlaceBook, into folder: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> FetchedBook {
        let item = Dropbox.item(book)
        // Asked first: it answers at once without a connection, where a download would go on waiting.
        if item.isFolder {
            let files = Dropbox.parts(try await client.entries(in: item.id))
            guard !files.isEmpty else { throw DropboxProblem.gone }
            // Handed over as the folder it is there, so its name, discs and cover count as they do
            // for one picked in Files.
            let whole = folder.appendingPathComponent(CloudShelf.cleaned(book.title), isDirectory: true)
            let parts = files.map { file, place in part(file, at: place.reduce(whole) { $0.appendingPathComponent($1) }) }
            try await PlaceFiles.gather(parts, progress: progress)
            return FetchedBook(files: [whole])
        }
        let file = try await client.ask(Dropbox.Entry.self, Dropbox.about(item.id))
        let target = folder.appendingPathComponent(Dropbox.fileName(file))
        try await PlaceFiles.gather([part(file, at: target)], progress: progress)
        return FetchedBook(files: [target])
    }

    private func part(_ file: Dropbox.Entry, at target: URL) -> PlaceFiles.Part {
        PlaceFiles.Part(file: target, size: file.size) { [client] progress in
            try await client.download(file.id, to: target, progress: progress)
        }
    }

    func disconnect() {
        asking?.cancel()
        store.forget(self)
        let client = client
        Task { await client.signOut() }
    }
}

/// The reader's Dropbox, once they connected it: there is one at most.
@MainActor
@Observable
final class DropboxStore {
    private(set) var place: DropboxPlace?
    @ObservationIgnored fileprivate let records: PlaceRecords
    @ObservationIgnored private let transport: PlaceTransport
    /// This app's public key at Dropbox. Without one there is no Dropbox in the app.
    @ObservationIgnored private let key: String?

    init(key: String? = AppConfig.dropboxKey, transport: PlaceTransport = PlaceNetwork.shared, records: PlaceRecords? = nil) {
        self.key = key
        self.transport = transport
        let records = records ?? PlaceRecords("dropbox")
        self.records = records
        guard key != nil, let id = records.ids.first, let signIn = records.signIn(DropboxSignIn.self, of: id) else { return }
        place = DropboxPlace(id: id, signIn: signIn, store: self)
    }

    /// Whether it can be connected in this build.
    var isOffered: Bool { key != nil }

    /// Signs in on Dropbox's own page, which `show` opens; it returns the address Dropbox sent the
    /// reader back with. Nil when they changed their mind.
    func connect(show: (Dropbox.Visit) async throws -> URL) async throws -> DropboxPlace? {
        guard let key else { throw DropboxProblem.refused }
        let visit = Dropbox.Visit(key: key)
        guard let code = try visit.code(from: try await show(visit)) else { return nil }
        let signIn = try await DropboxClient.signIn(with: code, of: visit, transport: transport)
        let id = place?.id ?? UUID()
        guard records.keep(signIn, for: id, new: true) else { throw DropboxProblem.notKept }
        if let place {
            place.signedIn(again: signIn)
            return place
        }
        let new = DropboxPlace(id: id, signIn: signIn, store: self)
        place = new
        return new
    }

    fileprivate func client(_ signIn: DropboxSignIn, for id: UUID) -> DropboxClient {
        DropboxClient(signIn: signIn, key: key ?? "", transport: transport) { [records] in records.keep($0, for: id) }
    }

    fileprivate func forget(_ place: DropboxPlace) {
        self.place = nil
        records.forget(place.id)
    }
}

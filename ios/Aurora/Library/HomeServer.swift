import Foundation
import Observation

/// The reader's own Audiobookshelf server as a place. Books are downloaded and then read or played
/// from this device, so nothing here is needed once they are.
@MainActor
@Observable
final class HomeServer: FetchingPlace {
    let id: UUID
    private(set) var reach = PlaceReach.unknown
    private(set) var books: [PlaceBook] = []
    /// "192.168.1.20:13378", to tell two servers apart.
    private(set) var address: String
    private(set) var username: String

    @ObservationIgnored private var client: HomeServerClient
    @ObservationIgnored private let transport: PlaceTransport
    @ObservationIgnored private let store: HomeServerStore
    @ObservationIgnored private var asking: Task<Void, Never>?

    fileprivate init(id: UUID, signIn: HomeServerSignIn, store: HomeServerStore) {
        self.id = id
        self.store = store
        transport = store.transport
        client = HomeServerClient(signIn: signIn, transport: store.transport) { [weak store] in store?.keep($0, for: id) }
        address = ServerAddress.shown(signIn.address)
        username = signIn.username
        books = store.savedBooks(id)
    }

    var key: PlaceKey { PlaceKey(kind: .homeServer, id: id) }
    var name: String { "Home server" }

    /// As the reader would type it, for signing in again.
    var typedAddress: String { client.signIn.address.absoluteString }

    fileprivate func signedIn(again signIn: HomeServerSignIn) {
        client = HomeServerClient(signIn: signIn, transport: transport) { [weak store, id] in store?.keep($0, for: id) }
        address = ServerAddress.shown(signIn.address)
        username = signIn.username
        reach = .unknown
    }

    // MARK: - What it has

    func refresh() async {
        if let asking { return await asking.value }
        let task = Task {
            do {
                let found = try await list()
                reach = .ready
                if found != books {
                    books = found
                    store.save(found, for: id)
                }
            } catch {
                note(error)
            }
        }
        asking = task
        await task.value
        asking = nil
    }

    private func list() async throws -> [PlaceBook] {
        var found: [PlaceBook] = []
        for library in try await client.ask(Audiobookshelf.Libraries.self, Audiobookshelf.libraries).books {
            var seen = 0
            // A page number no real library gets to, so a server that repeats itself can't keep this going.
            for page in 0 ..< 200 {
                let answer = try await client.ask(Audiobookshelf.Page.self) { Audiobookshelf.items($0, library: library, page: page) }
                found += answer.items.flatMap { Audiobookshelf.books($0, in: key) }
                seen += answer.results.count
                if answer.results.count < Audiobookshelf.pageSize || seen >= answer.total ?? .max { break }
            }
        }
        // Two libraries can share a folder.
        var once = Set<String>()
        return found.filter { once.insert($0.id).inserted }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// What a failure says about the server. One about a single book says nothing.
    private func note(_ error: Error) {
        if let trouble = (error as? HomeServerProblem)?.trouble {
            reach = .away(trouble)
        } else if reach == .unknown, !(error is CancellationError) {
            reach = .away(.notAnswering)
        }
    }

    // MARK: - Bringing a book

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
        guard let (item, isAudio) = Audiobookshelf.item(book) else { throw HomeServerProblem.gone }
        // Asked first: it answers at once when the server is off, where a download would go on waiting.
        let whole = try await client.ask(Audiobookshelf.Whole.self) { Audiobookshelf.item($0, item) }
        let files = isAudio ? whole.media.tracks ?? [] : [whole.media.ebookFile].compactMap { $0 }
        guard !files.isEmpty else { throw HomeServerProblem.gone }
        let parts = try files.enumerated().map { index, file -> PlaceFiles.Part in
            guard let name = Audiobookshelf.fileName(file, of: book, number: index + 1) else { throw HomeServerProblem.cannotOpen }
            let target = folder.appendingPathComponent(name)
            return PlaceFiles.Part(file: target, size: file.metadata?.size) { [client] progress in
                try await client.download({ Audiobookshelf.file($0, item: item, file: file.ino) }, to: target, progress: progress)
            }
        }
        try await PlaceFiles.gather(parts, progress: progress)
        return FetchedBook(files: parts.map(\.file), chapters: isAudio ? whole.chapters : [])
    }

    func cover(of book: PlaceBook, width: Int) async -> Data? {
        guard reach.trouble == nil, let (item, _) = Audiobookshelf.item(book) else { return nil }
        return try? await client.data { Audiobookshelf.cover($0, item: item, width: width) }
    }

    func disconnect() {
        asking?.cancel()
        store.forget(self)
        let client = client
        Task { await client.signOut() }
    }
}

/// The home servers the reader has connected (kept in `PlaceRecords`).
@MainActor
@Observable
final class HomeServerStore {
    private(set) var servers: [HomeServer] = []
    @ObservationIgnored fileprivate let transport: PlaceTransport
    @ObservationIgnored private let records: PlaceRecords

    init(transport: PlaceTransport = PlaceNetwork.shared, records: PlaceRecords? = nil) {
        self.transport = transport
        let records = records ?? PlaceRecords("servers")
        self.records = records
        servers = records.ids.compactMap { id in
            records.signIn(HomeServerSignIn.self, of: id).map { HomeServer(id: id, signIn: $0, store: self) }
        }
    }

    /// Signs in to a server and adds it, or signs in again to one that is here already.
    func connect(_ typed: String, username: String, password: String) async throws -> HomeServer {
        let address = try ServerAddress.url(from: typed)
        let signIn = try await HomeServerClient.signIn(at: address, username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                                                       password: password, transport: transport)
        let known = servers.first { $0.address == ServerAddress.shown(address) && $0.username.lowercased() == signIn.username.lowercased() }
        let id = known?.id ?? UUID()
        guard records.keep(signIn, for: id, new: true) else { throw HomeServerProblem.notKept }
        if let known {
            known.signedIn(again: signIn)
            return known
        }
        let server = HomeServer(id: id, signIn: signIn, store: self)
        servers.append(server)
        return server
    }

    fileprivate func keep(_ renewed: HomeServerSignIn, for id: UUID) { records.keep(renewed, for: id) }

    fileprivate func forget(_ server: HomeServer) {
        servers.removeAll { $0.id == server.id }
        records.forget(server.id)
    }

    fileprivate func save(_ books: [PlaceBook], for id: UUID) { records.save(books, for: id) }
    fileprivate func savedBooks(_ id: UUID) -> [PlaceBook] { records.books(of: id) }
}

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
        let sizes = files.map { Double(max(1, $0.metadata?.size ?? 1)) }
        let total = sizes.reduce(0, +)
        try PlaceFiles.makeRoom(for: files.reduce(0) { $0 + ($1.metadata?.size ?? 0) })

        var fetched = FetchedBook(files: [], chapters: isAudio ? whole.chapters : [])
        var done = 0.0
        for (index, file) in files.enumerated() {
            guard let name = Audiobookshelf.fileName(file, of: book, number: index + 1) else { throw HomeServerProblem.cannotOpen }
            let target = folder.appendingPathComponent(name)
            let before = done
            // One of its parts may be here from a try that stopped halfway.
            if file.metadata?.size == nil || CloudFiles.size(of: target) != file.metadata?.size {
                try await client.download({ Audiobookshelf.file($0, item: item, file: file.ino) }, to: target) { part in
                    Task { @MainActor in progress((before + part * sizes[index]) / total) }
                }
            }
            try Task.checkCancellation()
            done += sizes[index]
            progress(done / total)
            fetched.files.append(target)
        }
        return fetched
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

/// The home servers the reader has connected. Their addresses and sign-ins are in the Keychain; a
/// list of ids and what each had when it last answered are files beside the library.
@MainActor
@Observable
final class HomeServerStore {
    private(set) var servers: [HomeServer] = []
    @ObservationIgnored fileprivate let transport: PlaceTransport
    @ObservationIgnored private let signIns: PlaceSignInStore
    @ObservationIgnored private let folder: URL

    init(transport: PlaceTransport = PlaceNetwork.shared, signIns: PlaceSignInStore? = nil,
         folder: URL = LibraryStore.rootDirectory.appendingPathComponent("Places", isDirectory: true)) {
        self.transport = transport
        let signIns = signIns ?? PlaceKeychain()
        self.signIns = signIns
        self.folder = folder
        let known = (try? JSONDecoder().decode([UUID].self, from: Data(contentsOf: index))) ?? []
        servers = known.compactMap { id in
            guard let data = signIns.read(id), let signIn = try? JSONDecoder().decode(HomeServerSignIn.self, from: data) else { return nil }
            return HomeServer(id: id, signIn: signIn, store: self)
        }
        // The Keychain outlives the app: a sign-in from before it was deleted and installed again
        // belongs to nothing here.
        for id in signIns.ids() where !known.contains(id) { signIns.delete(id) }
    }

    private var index: URL { folder.appendingPathComponent("servers.json") }
    private func list(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    /// Signs in to a server and adds it, or signs in again to one that is here already.
    func connect(_ typed: String, username: String, password: String) async throws -> HomeServer {
        let address = try ServerAddress.url(from: typed)
        let signIn = try await HomeServerClient.signIn(at: address, username: username.trimmingCharacters(in: .whitespacesAndNewlines),
                                                       password: password, transport: transport)
        let known = servers.first { $0.address == ServerAddress.shown(address) && $0.username.lowercased() == signIn.username.lowercased() }
        let id = known?.id ?? UUID()
        guard keep(signIn, for: id) else { throw HomeServerProblem.notKept }
        if let known {
            known.signedIn(again: signIn)
            return known
        }
        let server = HomeServer(id: id, signIn: signIn, store: self)
        servers.append(server)
        saveIndex()
        return server
    }

    @discardableResult
    fileprivate func keep(_ signIn: HomeServerSignIn, for id: UUID) -> Bool {
        guard let data = try? JSONEncoder().encode(signIn) else { return false }
        return signIns.write(data, for: id)
    }

    fileprivate func forget(_ server: HomeServer) {
        servers.removeAll { $0.id == server.id }
        signIns.delete(server.id)
        try? FileManager.default.removeItem(at: list(server.id))
        saveIndex()
    }

    private func saveIndex() { write(servers.map(\.id), to: index) }
    fileprivate func save(_ books: [PlaceBook], for id: UUID) { write(books, to: list(id)) }

    fileprivate func savedBooks(_ id: UUID) -> [PlaceBook] {
        (try? JSONDecoder().decode([PlaceBook].self, from: Data(contentsOf: list(id)))) ?? []
    }

    private func write(_ value: some Encodable, to file: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

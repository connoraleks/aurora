import Foundation

/// What the app remembers of the places of one kind that need a sign-in. The sign-ins, with any
/// address, are in the Keychain; a list of ids and what each place had when it last answered are
/// files beside the library.
@MainActor
final class PlaceRecords {
    private(set) var ids: [UUID] = []
    private let kind: String
    private let signIns: PlaceSignInStore
    private let folder: URL

    init(_ kind: String, signIns: PlaceSignInStore? = nil,
         folder: URL = LibraryStore.rootDirectory.appendingPathComponent("Places", isDirectory: true)) {
        self.kind = kind
        let signIns = signIns ?? PlaceKeychain(kind)
        self.signIns = signIns
        self.folder = folder
        ids = (try? JSONDecoder().decode([UUID].self, from: Data(contentsOf: index))) ?? []
        // The Keychain outlives the app: a sign-in from before it was deleted and installed again
        // belongs to nothing here.
        for id in signIns.ids() where !ids.contains(id) { signIns.delete(id) }
    }

    private var index: URL { folder.appendingPathComponent("\(kind).json") }
    private func list(_ id: UUID) -> URL { folder.appendingPathComponent("\(id.uuidString).json") }

    func signIn<T: Decodable>(_ type: T.Type, of id: UUID) -> T? {
        signIns.read(id).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    /// Keeps a sign-in: `new` for one the reader just made. A renewed one can arrive after its place
    /// was disconnected, and is dropped then. False when it couldn't be kept.
    @discardableResult
    func keep(_ signIn: some Encodable, for id: UUID, new: Bool = false) -> Bool {
        guard new || ids.contains(id), let data = try? JSONEncoder().encode(signIn), signIns.write(data, for: id) else { return false }
        if !ids.contains(id) {
            ids.append(id)
            write(ids, to: index)
        }
        return true
    }

    func books(of id: UUID) -> [PlaceBook] {
        (try? JSONDecoder().decode([PlaceBook].self, from: Data(contentsOf: list(id)))) ?? []
    }

    func save(_ books: [PlaceBook], for id: UUID) { write(books, to: list(id)) }

    func forget(_ id: UUID) {
        ids.removeAll { $0 == id }
        signIns.delete(id)
        try? FileManager.default.removeItem(at: list(id))
        write(ids, to: index)
    }

    private func write(_ value: some Encodable, to file: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

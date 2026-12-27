#if DEBUG
import Foundation

/// A pretend Dropbox, for tests and the sample library. It answers as the real one's published
/// guide says, and is no stand-in for trying that before a release (docs/release-checks.md).
///
///     -showcaseDropbox on       connected, with a few books
///     -showcaseDropbox none     not connected, and offered
///
/// Without either the sample library doesn't mention Dropbox, as a build without its key.
final class SampleDropbox: PlaceTransport, @unchecked Sendable {
    /// A file at its place ("/Dune/01.mp3"), or a folder.
    struct Item {
        var path: String
        var file: URL?
        var id: String { "id:" + path.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined() }
    }

    struct State {
        var items: [Item]
        var answers = true
        /// How often the connection drops at an address before it answers ("/oauth2/token").
        var drops: [String: Int] = [:]
        /// False when the app's folder isn't there: deleted, or not made yet.
        var hasFolder = true
        /// False once the reader took the app out of their Dropbox settings.
        var isAllowed = true
        var access = "access-1"
        var renewals = 0
        /// What the reader's page was opened with, so the code can be checked as Dropbox does.
        var challenge = ""
        /// "/2/files/list_folder", in the order they came.
        var asked: [String] = []
        var pace = Duration.zero
    }

    private let lock = NSLock()
    private var state: State

    init(items: [Item] = []) { state = State(items: items) }

    var now: State {
        get { lock.withLock { state } }
        set { lock.withLock { state = newValue } }
    }

    /// The reader's part on Dropbox's page: they say yes, or no.
    func visit(_ visit: Dropbox.Visit, agrees: Bool = true) -> URL {
        let asked = URLComponents(url: visit.page, resolvingAgainstBaseURL: false)?.queryItems ?? []
        now.challenge = asked.first { $0.name == "code_challenge" }?.value ?? ""
        return URL(string: "\(visit.redirect)?state=\(visit.state)&\(agrees ? "code=yes" : "error=access_denied")")!
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        try Task.checkCancellation()
        return try answer(request)
    }

    func download(_ request: URLRequest, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> HTTPURLResponse {
        for part in 1 ... 4 {
            try await Task.sleep(for: now.pace)
            progress(Double(part) / 4)
        }
        let (data, response) = try answer(request)
        if response.statusCode == 200 {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: file)
        }
        return response
    }

    private func answer(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        lock.withLock { self.state.asked.append(url.path) }
        let state = now
        guard state.answers else { throw URLError(.notConnectedToInternet) }
        if let left = state.drops[url.path], left > 0 {
            lock.withLock { self.state.drops[url.path] = left - 1 }
            throw URLError(.networkConnectionLost)
        }

        func say(_ status: Int, _ body: Any) throws -> (Data, HTTPURLResponse) {
            let data = try body as? Data ?? JSONSerialization.data(withJSONObject: body)
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else { throw URLError(.badServerResponse) }
            return (data, response)
        }
        let gone: [String: Any] = ["error_summary": "path/not_found/..", "error": [".tag": "path"]]

        if url.path == "/oauth2/token" {
            var form = URLComponents()
            form.percentEncodedQuery = request.httpBody.flatMap { String(data: $0, encoding: .utf8) }
            func field(_ name: String) -> String? { form.queryItems?.first { $0.name == name }?.value }
            guard state.isAllowed else { return try say(400, ["error": "invalid_grant"]) }
            if field("grant_type") == "authorization_code" {
                guard field("code") == "yes", field("code_verifier").map(Dropbox.Visit.fingerprint) == state.challenge else { return try say(400, ["error": "invalid_grant"]) }
                return try say(200, ["access_token": state.access, "refresh_token": "refresh", "expires_in": 14400, "token_type": "bearer"])
            }
            guard field("refresh_token") == "refresh" else { return try say(400, ["error": "invalid_grant"]) }
            lock.withLock {
                self.state.renewals += 1
                self.state.access = "access-\(self.state.renewals + 1)"
            }
            return try say(200, ["access_token": now.access, "expires_in": 14400, "token_type": "bearer"])
        }

        guard state.isAllowed, request.value(forHTTPHeaderField: "Authorization") == "Bearer \(state.access)" else {
            return try say(401, ["error_summary": "expired_access_token/.."])
        }
        let sent = request.httpBody ?? request.value(forHTTPHeaderField: "Dropbox-API-Arg").map { Data($0.utf8) } ?? Data()
        let asked = (try? JSONSerialization.jsonObject(with: sent)) as? [String: Any]
        let item = state.items.first { $0.id == asked?["path"] as? String }
        switch url.path {
        case "/2/users/get_current_account":
            return try say(200, ["email": "sam@example.com"])
        case "/2/auth/token/revoke":
            return try say(200, Data("null".utf8))
        case "/2/files/list_folder", "/2/files/list_folder/continue":
            // The cursor says which folder, and how much was given.
            let cursor = (asked?["cursor"] as? String)?.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            let folder = cursor?.first ?? asked?["path"] as? String ?? ""
            let start = cursor?.last.flatMap(Int.init) ?? 0
            guard folder.isEmpty ? state.hasFolder : state.items.contains(where: { $0.id == folder }) else { return try say(409, gone) }
            let top = state.items.first { $0.id == folder }?.path ?? ""
            let inside = state.items.filter { $0.path == top || $0.path.hasPrefix(top + "/") }
            let page = inside.dropFirst(start).prefix(3)
            return try say(200, ["entries": page.map(Self.entry), "cursor": "\(folder)|\(start + 3)", "has_more": start + 3 < inside.count])
        case "/2/files/get_metadata":
            guard let item else { return try say(409, gone) }
            return try say(200, Self.entry(item))
        case "/2/files/download":
            guard let file = item?.file else { return try say(409, gone) }
            return try say(200, Data(contentsOf: file))
        default:
            return try say(404, [String: Any]())
        }
    }

    private static func entry(_ item: Item) -> [String: Any] {
        var entry: [String: Any] = [".tag": item.file == nil ? "folder" : "file", "id": item.id, "name": (item.path as NSString).lastPathComponent,
                                    "path_lower": item.path.lowercased(), "path_display": item.path]
        if let file = item.file { entry["size"] = Int(CloudFiles.size(of: file)) }
        return entry
    }

    // MARK: - The sample library's Dropbox

    @MainActor
    static func store() -> DropboxStore {
        let wanted = Showcase.argument("-showcaseDropbox")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("showcase-dropbox", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        let records = PlaceRecords("dropbox", signIns: MemorySignIns(), folder: folder)
        let sample = SampleDropbox(items: shelf())
        sample.now.pace = .milliseconds(400)
        if wanted == "on" {
            records.keep(DropboxSignIn(accessToken: sample.now.access, refreshToken: "refresh", email: "sam@example.com"), for: UUID(), new: true)
        }
        return DropboxStore(key: wanted == nil ? nil : "sample", transport: sample, records: records)
    }

    private static func shelf() -> [Item] {
        let book = try? ShowcaseBook.download()
        return ["The Tidewater Almanac.epub", "The Lightkeeper's Song.epub", "Night Harbor 003.cbz", "Night Harbor 004.cbz", "Winter Rooms.m4b"].map { Item(path: "/\($0)", file: book) }
    }
}
#endif

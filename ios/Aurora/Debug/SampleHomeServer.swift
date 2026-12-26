#if DEBUG
import AVFoundation
import Foundation

/// A pretend Audiobookshelf server, for tests and the sample library: it answers as version 3.0.1
/// does, from its source. It is no stand-in for trying a real one before a release
/// (docs/release-checks.md).
///
///     -showcaseServer on        signed in, with a shelf of books
///     -showcaseServer away      the same, and the server doesn't answer
///     -showcaseServer none      not signed in; `books.local`, sam and lantern get in
final class SampleHomeServer: PlaceTransport, @unchecked Sendable {
    struct Item {
        var id: String
        var title: String
        var author: String
        var narrator: String?
        var isbn: String?
        /// Seconds, for an audiobook.
        var seconds: Double?
        /// An audiobook's parts, in order, and an ebook.
        var audio: [URL] = []
        var ebook: URL?
        var ebookFormat: String?
        var chapters: [(Double, String)] = []
    }

    private let lock = NSLock()
    private var state: State

    struct State {
        var items: [Item]
        var username = "sam"
        var password = "lantern"
        var answers = true
        var letsDownload = true
        /// The sign-in tokens that work now, and how many times one was given.
        var access = "access-1"
        var refresh = "refresh-1"
        var renewals = 0
        /// "POST /login", in the order they came.
        var asked: [String] = []
        /// How long each part of a download takes.
        var pace = Duration.zero
    }

    init(items: [Item] = []) { state = State(items: items) }

    var now: State {
        get { lock.withLock { state } }
        set { lock.withLock { state = newValue } }
    }

    // MARK: - Answering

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
        if response.statusCode == 200 { try data.write(to: file) }
        return response
    }

    private func answer(_ request: URLRequest) throws -> (Data, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        let method = request.httpMethod ?? "GET"
        lock.withLock { self.state.asked.append("\(method) \(url.path)") }
        let state = now
        guard state.answers else { throw URLError(.cannotConnectToHost) }

        func say(_ status: Int, _ body: Any = [String: Any]()) throws -> (Data, HTTPURLResponse) {
            let data = try body as? Data ?? JSONSerialization.data(withJSONObject: body)
            guard let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil) else { throw URLError(.badServerResponse) }
            return (data, response)
        }
        func user() -> [String: Any] {
            ["user": ["id": "u1", "username": state.username, "accessToken": now.access, "refreshToken": now.refresh, "permissions": ["download": state.letsDownload]] as [String: Any]]
        }

        let steps = url.pathComponents.filter { $0 != "/" }
        switch (method, steps.first) {
        case ("POST", "login"):
            let sent = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: String]
            guard sent?["username"] == state.username, sent?["password"] == state.password else { return try say(401, Data("Unauthorized".utf8)) }
            return try say(200, user())
        case ("POST", "auth"):
            guard request.value(forHTTPHeaderField: "x-refresh-token") == state.refresh else { return try say(401, ["error": "Invalid refresh token"]) }
            lock.withLock {
                self.state.renewals += 1
                self.state.access = "access-\(self.state.renewals + 1)"
                self.state.refresh = "refresh-\(self.state.renewals + 1)"
            }
            return try say(200, user())
        case ("POST", "logout"):
            return try say(200)
        default:
            break
        }

        guard request.value(forHTTPHeaderField: "Authorization") == "Bearer \(state.access)" else { return try say(401, Data("Unauthorized".utf8)) }
        if steps == ["api", "libraries"] {
            return try say(200, ["libraries": [["id": "lib-books", "mediaType": "book"], ["id": "lib-pods", "mediaType": "podcast"]]])
        }
        if steps == ["api", "libraries", "lib-books", "items"] {
            return try say(200, ["results": state.items.map(Self.listed), "total": state.items.count, "page": 0])
        }
        guard steps.count >= 3, steps[0] == "api", steps[1] == "items", let item = state.items.first(where: { $0.id == steps[2] }) else { return try say(404) }
        if steps.count == 3 { return try say(200, Self.whole(item)) }
        if steps.count == 6, steps[3] == "file", steps[5] == "download" {
            guard state.letsDownload else { return try say(403) }
            let files = item.audio + [item.ebook].compactMap { $0 }
            guard let index = Int(steps[4]).map({ $0 - 100 }), files.indices.contains(index) else { return try say(404) }
            return try say(200, Data(contentsOf: files[index]))
        }
        return try say(404)
    }

    private static func size(_ files: [URL]) -> Int { files.reduce(0) { $0 + Int(CloudFiles.size(of: $1)) } }

    private static func listed(_ item: Item) -> [String: Any] {
        var data: [String: Any] = ["title": item.title, "authorName": item.author]
        data["narratorName"] = item.narrator
        data["isbn"] = item.isbn
        var media: [String: Any] = ["metadata": data, "numTracks": item.seconds == nil ? 0 : max(1, item.audio.count), "size": size(item.audio.isEmpty ? [item.ebook].compactMap { $0 } : item.audio)]
        media["duration"] = item.seconds
        media["ebookFormat"] = item.ebookFormat ?? item.ebook?.pathExtension
        return ["id": item.id, "mediaType": "book", "isMissing": false, "isInvalid": false, "media": media]
    }

    private static func whole(_ item: Item) -> [String: Any] {
        func file(_ url: URL, _ index: Int) -> [String: Any] {
            ["ino": "\(100 + index)", "metadata": ["filename": url.lastPathComponent, "ext": ".\(url.pathExtension)", "size": size([url])] as [String: Any]]
        }
        var media: [String: Any] = [
            "tracks": item.audio.enumerated().map { file($1, $0) },
            "chapters": item.chapters.enumerated().map { ["id": $0, "start": $1.0, "end": $1.0 + 1, "title": $1.1] as [String: Any] },
        ]
        if let ebook = item.ebook { media["ebookFile"] = file(ebook, item.audio.count) }
        return ["id": item.id, "media": media]
    }

    // MARK: - The sample library's server

    /// The sample library never touches this device's Keychain or connected servers.
    @MainActor
    static func store() -> HomeServerStore? {
        guard LayoutHarness.mode?.hasPrefix("showcase") == true else { return nil }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("showcase-places", isDirectory: true)
        try? FileManager.default.removeItem(at: folder)
        let kept = MemorySignIns()
        let server = SampleHomeServer(items: shelf())
        server.now.pace = .milliseconds(400)
        let wanted = Showcase.argument("-showcaseServer") ?? "none"
        if wanted != "none" {
            let id = UUID()
            let signIn = HomeServerSignIn(address: URL(string: "http://books.local:13378")!, username: server.now.username, accessToken: server.now.access, refreshToken: server.now.refresh)
            if let data = try? JSONEncoder().encode(signIn) { kept.write(data, for: id) }
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? JSONEncoder().encode([id]).write(to: folder.appendingPathComponent("servers.json"))
            if wanted == "away" {
                // What it had when it last answered.
                let key = PlaceKey(kind: .homeServer, id: id)
                let page = try? JSONSerialization.data(withJSONObject: ["results": server.now.items.map(listed)])
                let items = page.flatMap { try? JSONDecoder().decode(Audiobookshelf.Page.self, from: $0) }?.items ?? []
                try? JSONEncoder().encode(items.flatMap { Audiobookshelf.books($0, in: key) }).write(to: folder.appendingPathComponent("\(id.uuidString).json"))
                server.now.answers = false
            }
        }
        return HomeServerStore(transport: server, signIns: kept, folder: folder)
    }

    private static func shelf() -> [Item] {
        let lantern = try? ShowcaseBook.download()
        let audio: [(String, String, String, Double)] = [
            ("The Lantern Keeper", "Mara Ellison", "Ruth Vance", 38_520), ("The Quiet Orchard", "Theo Lind", "Omar Pell", 29_880),
            ("Hollow Pines", "June Aldous", "Ruth Vance", 41_400), ("The Glass Meridian", "Asa Thorne", "Lena Ferro", 52_200),
            ("A Field Guide to Leaving", "Nora Quist", "Nora Quist", 21_600), ("Small Hours", "Leo Marsh", "Omar Pell", 25_920),
            ("The Paper Comet", "Wren Abernathy", "Dina Cole", 33_480), ("Winter Rooms", "Hana Voss", "Lena Ferro", 27_360),
            ("The Saltmarsh Letters", "Edie Crane", "Dina Cole", 45_000), ("Northbound", "Cal Renner", "Omar Pell", 30_600),
            ("The Clockmaker's Tide", "Asa Thorne", "Lena Ferro", 48_960),
        ]
        var items = audio.enumerated().map { Item(id: "a\($0)", title: $1.0, author: $1.1, narrator: $1.2, seconds: $1.3) }
        items.append(Item(id: "e1", title: "The Tidewater Almanac", author: "Ines Calder", ebook: lantern))
        items.append(Item(id: "e2", title: "The Lightkeeper's Song", author: "Mara Ellison", ebook: lantern))
        return items
    }

    /// Some quiet, as an audiobook file.
    static func quiet(seconds: Double, in folder: URL, named name: String = "01 Quiet.m4a") throws -> URL {
        let url = folder.appendingPathComponent(name)
        let file = try AVAudioFile(forWriting: url, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 16000, AVNumberOfChannelsKey: 1])
        let frames = AVAudioFrameCount(16000 * seconds)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames) else { throw URLError(.cannotCreateFile) }
        buffer.frameLength = frames
        try file.write(from: buffer)
        return url
    }
}

/// Sign-ins kept while the app is open, where there is no Keychain to use.
@MainActor
final class MemorySignIns: PlaceSignInStore {
    private var kept: [UUID: Data] = [:]
    nonisolated init() {}

    func read(_ id: UUID) -> Data? { kept[id] }
    @discardableResult func write(_ data: Data, for id: UUID) -> Bool { kept[id] = data; return true }
    func delete(_ id: UUID) { kept[id] = nil }
    func ids() -> [UUID] { Array(kept.keys) }
}
#endif

import CryptoKit
import Foundation

// What the app asks of Dropbox and what it makes of the answers. Pure, so it can be tested;
// `DropboxClient` sends the requests.
//
// The app is registered there for one folder of its own (Apps > Book Worms), so nothing else in the
// reader's Dropbox can be asked for, and it only asks to read. It has a public key and no secret:
// each sign-in proves itself with words made up for that one time (PKCE).

enum Dropbox {
    /// The page the reader signs in on, and what the app has to remember until they are back.
    struct Visit: Equatable {
        let key: String
        /// Sent when the code is exchanged; Dropbox was only shown its fingerprint.
        let verifier: String
        /// Comes back as it went, or the answer isn't to this visit.
        let state: String

        init(key: String) {
            self.key = key
            verifier = Self.words(48)
            state = Self.words(16)
        }

        var scheme: String { "db-\(key)" }
        var redirect: String { "\(scheme)://2/token" }

        var page: URL {
            var parts = URLComponents()
            parts.scheme = "https"
            parts.host = "www.dropbox.com"
            parts.path = "/oauth2/authorize"
            parts.queryItems = [
                .init(name: "client_id", value: key),
                .init(name: "response_type", value: "code"),
                .init(name: "redirect_uri", value: redirect),
                .init(name: "code_challenge", value: Self.fingerprint(verifier)),
                .init(name: "code_challenge_method", value: "S256"),
                .init(name: "token_access_type", value: "offline"),
                .init(name: "state", value: state),
            ]
            return parts.url!
        }

        /// The code in the address Dropbox sent the reader back with. Nil when they said no.
        func code(from answer: URL) throws -> String? {
            let items = URLComponents(url: answer, resolvingAgainstBaseURL: false)?.queryItems ?? []
            func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
            guard answer.scheme?.lowercased() == scheme.lowercased(), value("state") == state else { throw DropboxProblem.refused }
            if value("error") == "access_denied" { return nil }
            guard let code = value("code"), !code.isEmpty else { throw DropboxProblem.refused }
            return code
        }

        private static func words(_ bytes: Int) -> String {
            var random = SystemRandomNumberGenerator()
            return urlSafe(Data((0 ..< bytes).map { _ in UInt8.random(in: .min ... .max, using: &random) }))
        }

        static func fingerprint(_ words: String) -> String { urlSafe(Data(SHA256.hash(data: Data(words.utf8)))) }

        private static func urlSafe(_ data: Data) -> String {
            data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
        }
    }

    // MARK: - Asking

    static func exchange(_ code: String, of visit: Visit) -> URLRequest {
        form(["grant_type": "authorization_code", "code": code, "client_id": visit.key, "code_verifier": visit.verifier, "redirect_uri": visit.redirect])
    }

    static func renew(_ token: String, key: String) -> URLRequest {
        form(["grant_type": "refresh_token", "refresh_token": token, "client_id": key])
    }

    /// Ends the sign-in: the renewing one goes with it.
    static var signOut: URLRequest { ask("auth/token/revoke", nil) }
    static var account: URLRequest { ask("users/get_current_account", nil) }

    /// Everything in a folder and the folders in it. `""` is the app's own.
    static func list(_ folder: String = "") -> URLRequest { ask("files/list_folder", ["path": folder, "recursive": true, "limit": 2000]) }
    static func more(_ cursor: String) -> URLRequest { ask("files/list_folder/continue", ["cursor": cursor]) }
    static func about(_ id: String) -> URLRequest { ask("files/get_metadata", ["path": id]) }

    static func file(_ id: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://content.dropboxapi.com/2/files/download")!)
        // An id is plain letters, so it can go in a header as it is.
        request.setValue("{\"path\":\"\(id.filter { $0.isASCII && ($0.isLetter || $0.isNumber || ":-_".contains($0)) })\"}", forHTTPHeaderField: "Dropbox-API-Arg")
        return request
    }

    private static func ask(_ what: String, _ body: [String: Any]?) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.dropboxapi.com/2/\(what)")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body.flatMap { try? JSONSerialization.data(withJSONObject: $0) } ?? Data("null".utf8)
        request.timeoutInterval = 30
        return request
    }

    private static func form(_ fields: [String: String]) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.dropbox.com/oauth2/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var plain = CharacterSet.alphanumerics.intersection(CharacterSet(charactersIn: "\u{0}" ... "\u{7F}"))
        plain.insert(charactersIn: "-._~")
        request.httpBody = Data(fields.sorted { $0.key < $1.key }
            .map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: plain) ?? "")" }
            .joined(separator: "&").utf8)
        request.timeoutInterval = 30
        return request
    }

    // MARK: - Answers

    struct Tokens: Decodable {
        var access: String
        /// Not repeated when a sign-in is renewed: it stays the same one.
        var refresh: String?

        private enum CodingKeys: String, CodingKey { case access = "access_token", refresh = "refresh_token" }
    }

    struct Account: Decodable { var email: String? }

    struct Listing: Decodable {
        var entries: [Audiobookshelf.Lossy<Entry>]
        var cursor: String?
        var hasMore: Bool?

        private enum CodingKeys: String, CodingKey { case entries, cursor, hasMore = "has_more" }
    }

    /// A file or a folder.
    struct Entry: Decodable, Equatable {
        var tag: String
        var id: String
        var name: String
        /// Lowercased, and where it is. `name` has the real capitals.
        var path: String
        var size: Int64?

        var isFile: Bool { tag == "file" }
        /// Lowercased.
        var ext: String { (name as NSString).pathExtension.lowercased() }
        var folder: String { (path as NSString).deletingLastPathComponent }

        private enum CodingKeys: String, CodingKey { case tag = ".tag", id, name, path = "path_lower", size }
    }

    /// Whether an answer of 409 says that what was asked for isn't there.
    static func isGone(_ body: Data) -> Bool {
        ((try? JSONSerialization.jsonObject(with: body)) as? [String: Any]).flatMap { $0["error_summary"] as? String }?.contains("not_found") ?? false
    }

    // MARK: - Books

    /// The books among these files. An ebook, a comic or an M4B is one each. MP3s and the like in
    /// a folder are the parts of one audiobook, named by the folder, as when the reader picks a
    /// folder of them in Files; loose in the top folder each is its own.
    static func books(_ entries: [Entry], in key: PlaceKey) -> [PlaceBook] {
        let folders = Dictionary(entries.filter { !$0.isFile }.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var books: [PlaceBook] = []
        var parts: [String: [Entry]] = [:]
        for file in entries where file.isFile && !file.name.hasPrefix(".") {
            if isPart(file), let home = home(of: file) {
                parts[home, default: []].append(file)
            } else if AudioFiles.extensions.contains(file.ext) {
                books.append(PlaceBook(id: key.ref(file.id), title: AudioFiles.bookTitle(from: file.name), format: .audiobook, size: file.size ?? 0))
            } else if FolderScan.isBook(file.name) {
                let isEbook = file.ext == "epub"
                books.append(PlaceBook(id: key.ref(file.id), title: isEbook ? (file.name as NSString).deletingPathExtension : ComicName(parsing: file.name).title,
                                       format: isEbook ? .ebook : .comic, size: file.size ?? 0))
            }
        }
        for (path, files) in parts {
            guard let folder = folders[path] else { continue }
            books.append(PlaceBook(id: key.ref("\(folder.id)/\(folderMark)"), title: AudioFiles.bookTitle(from: folder.name), format: .audiobook,
                                   size: files.reduce(0) { $0 + ($1.size ?? 0) }))
        }
        return books.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Dropbox's id for a book, and whether it is a folder of parts.
    static func item(_ book: PlaceBook) -> (id: String, isFolder: Bool) {
        let steps = book.inside.split(separator: "/")
        return (steps.first.map(String.init) ?? "", steps.count == 2 && steps[1] == folderMark)
    }

    private static let folderMark = "parts"

    /// The files to fetch for a folder's audiobook, and where each goes inside the book's own
    /// folder: "CD 1/01.mp3". A cover picture beside the parts comes too.
    static func parts(_ entries: [Entry]) -> [(file: Entry, place: [String])] {
        let files = entries.filter { $0.isFile && !$0.name.hasPrefix(".") }
        let homes = files.filter(isPart).compactMap { home(of: $0) }
        // Folders inside it can hold books of their own; this one is on top.
        guard let top = homes.min(by: { $0.count < $1.count }) else { return [] }
        let parts = files.filter { isPart($0) && home(of: $0) == top }
        let covers = files.filter { $0.folder == top && ["jpg", "jpeg", "png"].contains($0.ext) && $0.size ?? 0 < 20_000_000 }
        let cover = covers.first { ["cover", "folder", "front"].contains(($0.name as NSString).deletingPathExtension.lowercased()) } ?? covers.first
        return (parts + [cover].compactMap { $0 }).map { file in
            let disc = file.folder == top ? [] : [CloudShelf.cleaned((file.folder as NSString).lastPathComponent)]
            return (file, disc + [fileName(file)])
        }
    }

    /// One of several files that make a book. An M4B is a whole one.
    private static func isPart(_ file: Entry) -> Bool { AudioFiles.extensions.contains(file.ext) && file.ext != "m4b" }

    /// The folder that is the book: the one a part is in, or the one above "CD 2". Nil in the top folder.
    private static func home(of file: Entry) -> String? {
        let folder = file.folder
        guard folder.count > 1 else { return nil }
        let name = (folder as NSString).lastPathComponent, above = (folder as NSString).deletingLastPathComponent
        let isDisc = name.range(of: #"^(cd|disc|disk|part)[ _-]*\d+$"#, options: .regularExpression) != nil
        return isDisc && above.count > 1 ? above : folder
    }

    /// A file's name as one step of a path here. Parts keep theirs: it says their order, and often
    /// the chapter.
    static func fileName(_ file: Entry) -> String {
        let name = CloudShelf.cleaned((file.name as NSString).deletingPathExtension)
        return "\(name.isEmpty ? "Book" : name).\(file.ext)"
    }
}

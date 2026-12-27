import Foundation

// What the app asks of an Audiobookshelf server and what it makes of the answers. Read from the
// source of version 3.0.1 (its published API pages say of themselves that they are out of date).
// Pure, so it can be tested; `HomeServerClient` sends the requests.

enum Audiobookshelf {
    // MARK: - Asking

    static func signIn(_ base: URL, username: String, password: String) -> URLRequest {
        var request = post(base, "login")
        // Or the server keeps the sign-in in a cookie, for browsers.
        request.setValue("true", forHTTPHeaderField: "x-return-tokens")
        request.httpBody = try? JSONEncoder().encode(["username": username, "password": password])
        return request
    }

    static func renew(_ base: URL, with token: String) -> URLRequest {
        var request = post(base, "auth/refresh")
        request.setValue(token, forHTTPHeaderField: "x-refresh-token")
        return request
    }

    static func signOut(_ base: URL, with token: String?) -> URLRequest {
        var request = post(base, "logout")
        if let token { request.setValue(token, forHTTPHeaderField: "x-refresh-token") }
        return request
    }

    static func libraries(_ base: URL) -> URLRequest { get(base, "api/libraries") }

    static let pageSize = 500

    static func items(_ base: URL, library: String, page: Int) -> URLRequest {
        get(base, "api/libraries/\(safe(library))/items", ["minified": "1", "limit": "\(pageSize)", "page": "\(page)", "sort": "media.metadata.title"])
    }

    static func item(_ base: URL, _ id: String) -> URLRequest { get(base, "api/items/\(safe(id))", ["expanded": "1"]) }

    static func file(_ base: URL, item: String, file: String) -> URLRequest {
        get(base, "api/items/\(safe(item))/file/\(safe(file))/download")
    }

    static func cover(_ base: URL, item: String, width: Int) -> URLRequest {
        get(base, "api/items/\(safe(item))/cover", ["width": "\(width)", "format": "jpeg"])
    }

    private static func post(_ base: URL, _ path: String) -> URLRequest {
        var request = get(base, path)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    private static func get(_ base: URL, _ path: String, _ query: [String: String] = [:]) -> URLRequest {
        var url = base.appendingPathComponent(path)
        if !query.isEmpty, var parts = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            url = parts.url ?? url
        }
        var request = URLRequest(url: url)
        // A server at home answers at once or isn't there.
        request.timeoutInterval = 15
        return request
    }

    /// An id the server gave goes in a path as one step of it, whatever is in it.
    private static func safe(_ id: String) -> String {
        String(id.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" })
    }

    // MARK: - Answers

    /// Any field the app doesn't need may be missing or of another kind: another version of the
    /// server shouldn't lose the reader their whole list.
    struct SignedIn: Decodable {
        struct User: Decodable {
            var username: String?
            var accessToken: String?
            var refreshToken: String?
            /// Before version 2.26: one that never ran out.
            var token: String?
            struct Permissions: Decodable { var download: Bool? }
            var permissions: Permissions?
        }

        var user: User
    }

    struct Libraries: Decodable {
        struct Library: Decodable {
            var id: String
            var mediaType: String?
        }

        var libraries: [Library]
        /// The ones with books. The others hold podcasts.
        var books: [String] { libraries.filter { $0.mediaType == nil || $0.mediaType == "book" }.map(\.id) }
    }

    struct Page: Decodable {
        var results: [Lossy<Item>]
        var total: Int?
        var items: [Item] { results.compactMap(\.value) }
    }

    struct Item: Decodable {
        struct Metadata: Decodable {
            var title: String?
            var subtitle: String?
            var authorName: String?
            var narratorName: String?
            var isbn: String?
        }

        struct Media: Decodable {
            var metadata: Metadata
            var numTracks: Int?
            var duration: Double?
            var size: Int64?
            var ebookFormat: String?
        }

        var id: String
        var isMissing: Bool?
        var isInvalid: Bool?
        var mediaType: String?
        var media: Media
    }

    /// One book with everything about its files.
    struct Whole: Decodable {
        struct File: Decodable {
            struct Metadata: Decodable {
                var filename: String?
                var ext: String?
                var size: Int64?
            }

            var ino: String
            var metadata: Metadata?

            private enum CodingKeys: String, CodingKey { case ino, metadata }

            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                // A file's number: some versions write it as text.
                ino = try (try? values.decode(String.self, forKey: .ino)) ?? String(values.decode(Int64.self, forKey: .ino))
                metadata = try? values.decode(Metadata.self, forKey: .metadata)
            }
        }

        struct Chapter: Decodable {
            var start: Double
            var title: String?
        }

        struct Media: Decodable {
            var tracks: [File]?
            var ebookFile: File?
            var chapters: [Lossy<Chapter>]?
        }

        var id: String
        var media: Media

        var chapters: [AudioMark] {
            (media.chapters ?? []).compactMap(\.value).enumerated().map { index, chapter in
                let title = chapter.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                return AudioMark(title: title.isEmpty ? "Chapter \(index + 1)" : title, start: chapter.start)
            }
        }
    }

    /// One entry that can't be read leaves the others.
    struct Lossy<Value: Decodable>: Decodable {
        let value: Value?
        init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
    }

    // MARK: - Books

    /// What the app can open. The server also takes MOBI and AZW3.
    static let ebooks: [String: PlaceBook.Format] = ["epub": .ebook, "pdf": .comic, "cbz": .comic, "cbr": .comic]

    /// An item can be an audiobook, an ebook, or both: then it is two books here, as everywhere
    /// in the app.
    static func books(_ item: Item, in key: PlaceKey) -> [PlaceBook] {
        let data = item.media.metadata
        guard item.isMissing != true, item.isInvalid != true, item.mediaType == nil || item.mediaType == "book",
              let title = data.title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return [] }
        let authors = people(data.authorName)
        let isbn = ISBN.isbn13(from: data.isbn)
        var books: [PlaceBook] = []
        if (item.media.numTracks ?? 0) > 0 {
            books.append(PlaceBook(id: key.ref("\(item.id)/audio"), title: title, authors: authors, isbn13: isbn, format: .audiobook,
                                   size: item.media.size ?? 0, seconds: item.media.duration, narrators: people(data.narratorName), isCataloged: true))
        }
        if let format = item.media.ebookFormat.flatMap({ ebooks[$0.lowercased()] }) {
            books.append(PlaceBook(id: key.ref("\(item.id)/ebook"), title: title, authors: authors, isbn13: isbn, format: format,
                                   // The size is the audio's when there is some.
                                   size: books.isEmpty ? item.media.size ?? 0 : 0, isCataloged: true))
        }
        return books
    }

    /// The server's id for a book, and which of its two it is.
    static func item(_ book: PlaceBook) -> (id: String, isAudio: Bool)? {
        let parts = book.inside.split(separator: "/")
        guard parts.count == 2, parts[1] == "audio" || parts[1] == "ebook" else { return nil }
        return (String(parts[0]), parts[1] == "audio")
    }

    /// "Terry Pratchett, Neil Gaiman": the server joins names with commas, and none has one inside.
    private static func people(_ line: String?) -> [String] {
        (line ?? "").components(separatedBy: ", ").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Names the app gives the files it fetches, never the server's own: they go into a path. An
    /// audiobook's parts are numbered in playing order; a comic's name says which issue it is.
    static func fileName(_ file: Whole.File, of book: PlaceBook, number: Int) -> String? {
        let given = file.metadata?.ext ?? (file.metadata?.filename as NSString?)?.pathExtension ?? ""
        let ext = given.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
        guard book.format == .audiobook else {
            return ebooks[ext] == nil ? nil : CloudShelf.fileName(for: LocalBook(away: book), ext: ext)
        }
        return AudioFiles.extensions.contains(ext) ? String(format: "%04d.%@", number, ext) : nil
    }
}

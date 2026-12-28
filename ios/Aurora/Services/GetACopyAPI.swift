import Foundation
import StoreKit

extension AuroraAPI {
    /// The "Get a copy" card for a book, or nil when there is nothing to offer (a comic, say).
    /// The website looks the book up on Open Library the first time anyone opens it.
    /// `usStorefront` tells the website this phone is on the US App Store, where the shops and
    /// the note about referral commissions show, so store links may carry referral codes.
    /// `downloads` says this build fetches a free ebook through Project Gutenberg's catalog.
    func getACopy(bookId: UUID, usStorefront: Bool) async throws -> GetACopy? {
        struct Response: Decodable { let card: GetACopy? }
        let data = try await webRequest(
            "api/v1/books/\(bookId.uuidString.lowercased())/copies",
            query: [URLQueryItem(name: "downloads", value: "gutenberg")]
                + (usStorefront ? [URLQueryItem(name: "storefront", value: "USA")] : [])
        )
        return try JSONDecoder().decode(Response.self, from: data).card
    }
}

extension CopyStorefront {
    /// Whether this reader's App Store is the US one. Debug builds can pretend with
    /// `-copyStorefront USA` (or any other code), for the simulator and the harness.
    static func allowsPurchaseLinks() async -> Bool {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "-copyStorefront"), i + 1 < args.count {
            return allowsPurchaseLinks(countryCode: args[i + 1])
        }
        #endif
        return allowsPurchaseLinks(countryCode: await Storefront.current?.countryCode)
    }
}

/// Fetches a free public-domain ebook straight from Project Gutenberg into the reader's own library
/// on this device, through its catalog for reading apps (`FreeEbookSource`). Book Worms' servers
/// never see or keep the file.
@MainActor
enum FreeEbookDownloader {
    enum Failure: LocalizedError {
        case notAllowed
        case unavailable(String)
        case tooBig
        /// The same ebook is already in the reader, reading for another book in their library.
        case linkedElsewhere(String)

        var errorDescription: String? {
            switch self {
            case .notAllowed:
                return "This ebook can't be downloaded here. You can get it from the site instead."
            case .unavailable(let name):
                return "\(name) didn't send the ebook. Try again in a moment, or get it from their site."
            case .tooBig:
                return "This ebook is too large to download here. You can get it from the site instead."
            case .linkedElsewhere(let title):
                return "“\(title)” is already in your reader, linked to another book in your library."
            }
        }
    }

    /// Illustrated editions run to tens of megabytes; nothing real is near this.
    static let maxBytes = 200 * 1024 * 1024

    /// Downloads the ebook and ties it to this book, putting the book on the reader's list when it
    /// isn't in their library yet. The file comes back ready to open.
    static func add(_ ebook: GetACopy.FreeEbook, for bookId: UUID, via: UsageStats.BookVia,
                    shelf: ShelfModel, library: LibraryStore, api: AuroraAPI) async throws -> LocalBook {
        let file = try await add(ebook, to: library)
        let known = shelf.entry(bookId: bookId)
        if let known, file.shelfEntryId == known.id { return file }
        // A link to a book since taken out of the library doesn't count.
        if let other = file.shelfEntryId, shelf.entries.contains(where: { $0.id == other }) { throw Failure.linkedElsewhere(file.title) }
        if let known {
            library.link(file.id, to: known, api: api)
        } else {
            _ = try await api.shelve(bookId: bookId, status: "want_to_read", via: via)
            let entry = try await api.ensureShelfEntry(bookId: bookId)
            library.link(file.id, to: entry, api: api)
            await shelf.refresh()
        }
        return library.book(id: file.id) ?? file
    }

    /// Says who is asking, as Gutenberg wants of every app.
    private static func request(_ url: URL, timeout: TimeInterval) -> URLRequest {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        request.setValue(FreeEbookSource.userAgent(version: version), forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func add(_ ebook: GetACopy.FreeEbook, to library: LibraryStore) async throws -> LocalBook {
        guard let entry = URL(string: ebook.catalogUrl), FreeEbookSource.canDownload(entry) else { throw Failure.notAllowed }
        let (catalog, answer) = try await URLSession.shared.data(for: request(entry, timeout: 20))
        guard let page = answer as? HTTPURLResponse, page.statusCode == 200, FreeEbookSource.isTrusted(page.url),
              let url = FreeEbookSource.epub(inCatalog: catalog, at: entry) else { throw Failure.unavailable(ebook.name) }

        let (downloaded, response) = try await URLSession.shared.download(for: request(url, timeout: 60))
        // The importer reads the file's type from its name.
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).epub")
        do {
            try FileManager.default.moveItem(at: downloaded, to: file)
        } catch {
            try? FileManager.default.removeItem(at: downloaded)
            throw error
        }
        defer { try? FileManager.default.removeItem(at: file) }

        guard let http = response as? HTTPURLResponse, http.statusCode == 200, FreeEbookSource.isTrusted(http.url) else {
            throw Failure.unavailable(ebook.name)
        }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size <= maxBytes else { throw Failure.tooBig }
        let handle = try FileHandle(forReadingFrom: file)
        let start = (try? handle.read(upToCount: 4)) ?? Data()
        try? handle.close()
        guard FreeEbookSource.looksLikeEPUB(start) else { throw Failure.unavailable(ebook.name) }

        do {
            switch try await BookImporter.importBook(from: file, into: library) {
            case .added(let book), .alreadyInLibrary(let book): return book
            }
        } catch {
            throw PublicationError.from(error)
        }
    }
}

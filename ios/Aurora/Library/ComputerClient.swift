import Foundation

enum ComputerProblem: LocalizedError, Equatable {
    case notAnswering(PlaceKind)
    /// The computer was disconnected, or the borrowed book isn't the reader's to open any more.
    case letGo(PlaceKind)
    case gone(PlaceKind)
    case troubled, cannotOpen

    var errorDescription: String? {
        switch self {
        case .notAnswering(let kind): PlaceTrouble.notAnswering.explained(kind)
        case .letGo(.loan): "This book isn't yours to open right now. Open it again from your club's library."
        case .letGo(let kind): PlaceTrouble.signedOut.explained(kind)
        case .gone(.loan): "This book isn't on its owner's computer any more."
        case .gone: "Your computer doesn't have this book any more."
        case .troubled: "The computer had a problem of its own. Try again in a moment."
        case .cannotOpen: "This book is in a format Book Worms can't open."
        }
    }

    /// An answer from something in between, for a computer that is off.
    static func isOff(_ status: Int) -> Bool { [502, 503, 504].contains(status) || (520 ... 530).contains(status) }

    /// What it says about the computer as a whole, if anything.
    var trouble: PlaceTrouble? {
        switch self {
        case .notAnswering: .notAnswering
        case .letGo: .signedOut
        default: nil
        }
    }
}

/// Talks to one computer with Book Worms at home on it (home-server/lend.mjs): the reader's own, or
/// a clubmate's for a book borrowed from it. The database gives a ticket for an hour, and says where
/// the computer is; the file comes straight from there.
@MainActor
final class ComputerClient {
    private let kind: PlaceKind
    private let transport: PlaceTransport
    private let ask: () async throws -> BookLending.Ticket?
    private let pass = ComputerPass()
    /// How much of a book goes at once: ways in from outside don't let a big one through whole.
    private static let part = 8_000_000

    init(_ kind: PlaceKind, transport: PlaceTransport, ask: @escaping () async throws -> BookLending.Ticket?) {
        self.kind = kind
        self.transport = transport
        self.ask = ask
    }

    struct Listing: Decodable, Sendable {
        struct Book: Decodable, Sendable {
            let key: String
            let title: String
            let authors: [String]
            let narrators: [String]
            let isbn: String?
            let cataloged: Bool
            let format: PlaceBook.Format
            let size: Int64
            /// Its name among the reader's iCloud books there.
            let copy: String?
        }

        let books: [Book]
        /// A Mac signed in to the reader's iCloud has them by itself.
        let readsICloud: Bool
        let takesCopies: Bool
    }

    func books() async throws -> Listing { try await value(Listing.self, "books") }

    /// A book's file or files, in order, into `folder`.
    func fetch(_ book: PlaceBook, key: String, into folder: URL, progress: @escaping @MainActor (Double) -> Void) async throws -> FetchedBook {
        let parts = try await files(key).map { file -> PlaceFiles.Part in
            let ext = file.ext.lowercased()
            let name: String
            if book.format == .audiobook {
                guard AudioFiles.extensions.contains(ext) else { throw ComputerProblem.cannotOpen }
                name = String(format: "%04d.%@", file.number, ext)
            } else {
                guard ["epub", "pdf", "cbz", "cbr"].contains(ext) else { throw ComputerProblem.cannotOpen }
                name = CloudShelf.fileName(for: LocalBook(away: book), ext: ext)
            }
            let target = folder.appendingPathComponent(name)
            return PlaceFiles.Part(file: target, size: file.size) { [self] progress in
                _ = try await send("books/\(key)/\(file.number)") { try await self.transport.download($0, to: target, progress: progress) } answer: { $0 }
            }
        }
        try await PlaceFiles.gather(parts, progress: progress)
        return FetchedBook(files: parts.map(\.file))
    }

    /// Puts a copy of one of the reader's iCloud books there, going on from what it has of it.
    /// Never over a phone plan.
    func put(_ file: URL, as name: String) async throws {
        struct Have: Decodable, Sendable { let have: Int64 }
        let size = CloudFiles.size(of: file)
        let reading = try FileHandle(forReadingFrom: file)
        defer { try? reading.close() }
        var from: Int64 = 0
        // Each part once, and a few more for the times it has another idea of where we are.
        for _ in 0 ..< Int(size) / Self.part + 8 {
            try Task.checkCancellation()
            try reading.seek(toOffset: UInt64(from))
            guard let part = try reading.read(upToCount: Self.part), !part.isEmpty else { break }
            let data = try await send("copies", name, query: ["size": "\(size)", "from": "\(from)"]) { request in
                var request = request
                request.httpMethod = "PUT"
                request.httpBody = part
                request.allowsExpensiveNetworkAccess = false
                request.allowsConstrainedNetworkAccess = false
                return try await self.transport.data(for: request)
            } answer: { $0.1 }.0
            guard let have = (try? JSONDecoder().decode(Have.self, from: data))?.have, have >= 0, have <= size else { throw ComputerProblem.troubled }
            if have == size { return }
            from = have
        }
        throw ComputerProblem.troubled
    }

    /// The files of the borrowed book its ticket is for, to read from there as they are needed.
    func borrowed() async throws -> [RemoteFile] {
        let files = try await files("borrowed")
        pass.renew = { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                if (try? await self.letIn(again: true)) == nil { self.pass.close() }
            }
        }
        return files.map { RemoteFile(number: $0.number, ext: $0.ext.lowercased(), size: $0.size, pass: pass, transport: transport) }
    }

    // MARK: - Asking

    private struct Listed: Decodable, Sendable { let number: Int, ext: String, size: Int64 }

    /// Asked before a file itself: it answers at once when the computer is off, where a download
    /// would go on waiting.
    private func files(_ key: String) async throws -> [Listed] {
        struct Files: Decodable, Sendable { let files: [Listed] }
        let files = try await value(Files.self, "books/\(key)").files
        guard !files.isEmpty else { throw ComputerProblem.gone(kind) }
        return files
    }

    private func value<T: Decodable & Sendable>(_ type: T.Type, _ path: String) async throws -> T {
        let data = try await send(path) { try await self.transport.data(for: $0) } answer: { $0.1 }.0
        return try await Task.detached(priority: .userInitiated) {
            guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw ComputerProblem.troubled }
            return value
        }.value
    }

    /// Sends a request with the ticket, once more with a new one if its hour was up.
    private func send<T>(_ path: String, _ name: String? = nil, query: [String: String] = [:], _ send: (URLRequest) async throws -> T, answer: (T) -> HTTPURLResponse) async throws -> T {
        for isLast in [false, true] {
            let (base, ticket) = try await letIn(again: isLast)
            var url = base.appendingPathComponent(path)
            // One step, whatever is in it.
            if let name { url.appendPathComponent(name.replacingOccurrences(of: "/", with: " ")) }
            if !query.isEmpty { url.append(queryItems: query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }) }
            var request = URLRequest(url: url)
            request.timeoutInterval = 30
            request.setValue("Bearer \(ticket)", forHTTPHeaderField: "Authorization")
            let got: T
            do {
                got = try await send(request)
            } catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                throw ComputerProblem.notAnswering(kind)
            }
            switch answer(got).statusCode {
            case 200 ..< 300: return got
            case 401 where !isLast: continue
            case 401: throw ComputerProblem.letGo(kind)
            case 404: throw ComputerProblem.gone(kind)
            case let status where ComputerProblem.isOff(status): throw ComputerProblem.notAnswering(kind)
            default: throw ComputerProblem.troubled
            }
        }
        throw ComputerProblem.letGo(kind)
    }

    private func letIn(again: Bool) async throws -> (base: URL, ticket: String) {
        if let known = pass.now, !again { return known }
        guard let given = try await ask() else { throw ComputerProblem.letGo(kind) }
        // Its owner's program says where it is: only over https, or inside a home.
        guard let base = given.address.flatMap({ try? ServerAddress.url(from: $0) }) else { throw ComputerProblem.notAnswering(kind) }
        pass.take(base, given.ticket)
        return (base, given.ticket)
    }
}

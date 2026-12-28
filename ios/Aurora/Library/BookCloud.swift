import Foundation

/// Where a book that is shared with a club is kept: its owner's own iCloud. `CloudShares` is the
/// real one, and `SampleShares` stands in for it in tests and the sample library.
///
/// A copy has a `key` of its own, which our database keeps with the address `put` gives.
protocol BookCloud: Sendable {
    /// Puts a book's files, in order, in the reader's iCloud and gives the address others open it
    /// at. Asked again with the same key it goes on from what is there. `reader` tells apart two
    /// accounts that use one iCloud.
    func put(_ files: [URL], as key: UUID, by reader: UUID, progress: @escaping @Sendable (Double) -> Void) async throws -> URL
    /// The copies in the reader's iCloud, and since when each is there.
    func kept(by reader: UUID) async throws -> [UUID: Date]
    func remove(_ key: UUID, by reader: UUID) async throws
    /// Goes in to somebody's copy.
    func join(_ address: URL) async throws -> SharedCopy
}

enum CloudProblem: LocalizedError, Equatable {
    case notAnswering, signedOut
    /// The reader's own iCloud has no room.
    case full
    /// The borrowed book isn't the reader's to open any more.
    case letGo
    case gone, troubled, cannotOpen

    var errorDescription: String? {
        switch self {
        case .notAnswering: PlaceTrouble.notAnswering.explained(.loan)
        case .signedOut: PlaceTrouble.signedOut.explained(.loan)
        case .full: "Your iCloud storage is full. Make some room, then try again."
        case .letGo: "This book isn't yours to open right now. Open it again from your club's library."
        case .gone: "This book isn't in its owner's iCloud any more. They can share it again."
        case .troubled: "iCloud had a problem of its own. Try again in a moment."
        case .cannotOpen: "This book is in a format Book Worms can't open."
        }
    }

    /// The next book won't fare better.
    var stopsAll: Bool { [.notAnswering, .signedOut, .full].contains(self) }
}

/// A clubmate's book in their iCloud: what files it has, and the way to get pieces of them. iCloud
/// can't give a stretch of a file, so a book is kept there cut in pieces.
struct SharedCopy: Sendable {
    struct File: Codable, Equatable, Sendable {
        let ext: String
        let size: Int64

        func pieces(of size: Int64) -> Int64 { (self.size + size - 1) / size }
    }

    typealias Done = @Sendable (Result<Data, Error>) -> Void

    let files: [File]
    /// How big a piece is. The last one of a file is what is left.
    let piece: Int64
    /// Gets some pieces of a file in one go. It answers without needing one of Swift's own threads:
    /// those may all be the ones that wait for it (`RemoteFile`).
    let get: @Sendable (_ file: Int, _ pieces: ClosedRange<Int64>, _ done: @escaping Done) -> Void

    /// What this app cuts a book into: a page turn waits for one or two.
    static let piece: Int64 = 2 << 20
    /// How many pieces go in one request.
    static let atOnce: Int64 = 4

    /// Saves one of its files, for a book that is taken offline.
    func save(_ file: Int, to target: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        guard files.indices.contains(file), FileManager.default.createFile(atPath: target.path, contents: nil) else { throw CloudProblem.troubled }
        let count = files[file].pieces(of: piece)
        let writing = try FileHandle(forWritingTo: target)
        defer { try? writing.close() }
        var next: Int64 = 0
        while next < count {
            try Task.checkCancellation()
            let run = next ... min(count, next + Self.atOnce) - 1
            let data = try await withCheckedThrowingContinuation { answer in get(file, run) { answer.resume(with: $0) } }
            try writing.write(contentsOf: data)
            next = run.upperBound + 1
            progress(Double(next) / Double(count))
        }
        guard CloudFiles.size(of: target) == files[file].size else { throw CloudProblem.troubled }
    }
}

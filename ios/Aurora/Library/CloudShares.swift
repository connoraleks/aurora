import CloudKit

/// Books that are lent to a club, in their owner's iCloud (docs/book-lending.md).
///
/// Each is a zone of its own in the owner's private database: a root record that says what files
/// it has, and a record for every piece of them. The root is shared by its address, for reading
/// only, so nobody has to be invited or to accept anything. The address is all it takes to get in:
/// our database keeps it and gives it with a copy, and iCloud knows nothing of the copies.
///
/// The root is shared and never the zone itself. Only its owner's app can end that.
final class CloudShares: BookCloud {
    static let shared = CloudShares()

    // Made when it is first needed: a build without the iCloud entitlement can't have one.
    private static let container = CKContainer(identifier: CloudLibrary.container)

    /// In the console these are the schema: a new name has to be deployed before a release.
    private enum Name {
        static let book = "SharedBook", piece = "BookPiece"
        static let endings = "endings", sizes = "sizes", pieceSize = "pieceSize", data = "data"
        static let root = "book", share = "share"

        static func piece(_ number: Int64, of file: Int) -> String { "\(file)-\(number)" }
    }

    /// Over this it waits for Wi-Fi.
    private static let big: Int64 = 50 << 20

    // MARK: - Yours

    func put(_ files: [URL], as key: UUID, by reader: UUID, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let about = files.map { SharedCopy.File(ext: $0.pathExtension.lowercased(), size: CloudFiles.size(of: $0)) }
        let total = about.reduce(0) { $0 + $1.size }
        guard !about.isEmpty, about.allSatisfy({ $0.size > 0 }) else { throw CloudProblem.cannotOpen }
        let config = CKOperation.Configuration()
        config.qualityOfService = .userInitiated
        config.allowsCellularAccess = total <= Self.big
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 600
        return try await Self.inWords {
            try await Self.container.privateCloudDatabase.configuredWith(configuration: config) { database in
                try await Self.put(files, about, in: Self.zone(key, reader), of: database, progress: progress)
            }
        }
    }

    private static func put(_ files: [URL], _ about: [SharedCopy.File], in zone: CKRecordZone.ID, of database: CKDatabase, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let rootID = CKRecord.ID(recordName: Name.root, zoneID: zone)
        _ = try await patiently { try await database.save(CKRecordZone(zoneID: zone)) }
        var root = try await found([rootID], in: database).first
        if let there = root, read(there)?.files != about {
            // Another file than the one that is there. It starts over.
            _ = try await patiently { try await database.deleteRecordZone(withID: zone) }
            _ = try await patiently { try await database.save(CKRecordZone(zoneID: zone)) }
            root = nil
        }
        let book: CKRecord
        if let root {
            book = root
        } else {
            let new = CKRecord(recordType: Name.book, recordID: rootID)
            new[Name.endings] = about.map(\.ext)
            new[Name.sizes] = about.map(\.size)
            new[Name.pieceSize] = SharedCopy.piece
            guard let saved = try await save([new], in: database).first else { throw CloudProblem.troubled }
            book = saved
        }

        let pieces = about.enumerated().flatMap { file, facts in (0 ..< facts.pieces(of: SharedCopy.piece)).map { (file: file, number: $0) } }
        func id(_ piece: (file: Int, number: Int64)) -> CKRecord.ID { CKRecord.ID(recordName: Name.piece(piece.number, of: piece.file), zoneID: zone) }
        var there = Set<CKRecord.ID>()
        // A new one has none, and iCloud answers for so many at a time.
        if root != nil {
            for run in pieces.runs(of: 200) { there.formUnion(try await found(run.map(id), in: database, fields: []).map(\.recordID)) }
        }
        var done = there.count
        progress(Double(done) / Double(pieces.count))
        for run in pieces.filter({ !there.contains(id($0)) }).runs(of: Int(SharedCopy.atOnce)) {
            try Task.checkCancellation()
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("sharing-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: folder) }
            let records = try run.map { piece in
                let cut = folder.appendingPathComponent(Name.piece(piece.number, of: piece.file))
                try data(of: files[piece.file], piece: piece.number).write(to: cut)
                let record = CKRecord(recordType: Name.piece, recordID: id(piece))
                record[Name.data] = CKAsset(fileURL: cut)
                record.setParent(rootID)
                return record
            }
            _ = try await save(records, in: database)
            done += run.count
            progress(Double(done) / Double(pieces.count))
        }
        return try await address(of: book, in: database)
    }

    private static func data(of file: URL, piece: Int64) throws -> Data {
        let reading = try FileHandle(forReadingFrom: file)
        defer { try? reading.close() }
        try reading.seek(toOffset: UInt64(piece * SharedCopy.piece))
        guard let data = try reading.read(upToCount: Int(SharedCopy.piece)), !data.isEmpty else { throw CloudProblem.troubled }
        return data
    }

    /// Lets others in, once everything is there.
    private static func address(of root: CKRecord, in database: CKDatabase) async throws -> URL {
        if let known = root.share, let share = try await found([known.recordID], in: database).first as? CKShare, share.publicPermission == .readOnly, let url = share.url {
            return url
        }
        let share = CKShare(rootRecord: root, shareID: CKRecord.ID(recordName: Name.share, zoneID: root.recordID.zoneID))
        // Whoever has the address is shown this name by iCloud, so it doesn't say which book it is.
        share[CKShare.SystemFieldKey.title] = "Shared book"
        share.publicPermission = .readOnly
        let saved = try await save([root, share], in: database)
        guard let url = saved.compactMap({ $0 as? CKShare }).first?.url else { throw CloudProblem.troubled }
        return url
    }

    func kept(by reader: UUID) async throws -> [UUID: Date] {
        try await Self.inWords {
            let database = Self.container.privateCloudDatabase
            let mine = try await database.allRecordZones().compactMap { zone in Self.key(of: zone.zoneID, reader).map { ($0, zone.zoneID) } }
            guard !mine.isEmpty else { return [:] }
            let roots = try await Self.found(mine.map { CKRecord.ID(recordName: Name.root, zoneID: $0.1) }, in: database, fields: [])
            let since = Dictionary(roots.map { ($0.recordID.zoneID, $0.creationDate ?? Date()) }, uniquingKeysWith: { first, _ in first })
            // One without a root is just being made.
            return Dictionary(mine.map { ($0.0, since[$0.1] ?? Date()) }, uniquingKeysWith: { first, _ in first })
        }
    }

    func remove(_ key: UUID, by reader: UUID) async throws {
        do {
            try await Self.inWords { _ = try await Self.container.privateCloudDatabase.deleteRecordZone(withID: Self.zone(key, reader)) }
        } catch CloudProblem.gone {}
    }

    private static func front(_ reader: UUID) -> String { "book-\(reader.uuidString)-" }
    private static func zone(_ key: UUID, _ reader: UUID) -> CKRecordZone.ID { CKRecordZone.ID(zoneName: front(reader) + key.uuidString, ownerName: CKCurrentUserDefaultName) }
    private static func key(of zone: CKRecordZone.ID, _ reader: UUID) -> UUID? {
        zone.zoneName.hasPrefix(front(reader)) ? UUID(uuidString: String(zone.zoneName.dropFirst(front(reader).count))) : nil
    }

    // MARK: - A clubmate's

    func join(_ address: URL) async throws -> SharedCopy {
        try await Self.inWords {
            try await Self.container.configuredWith(configuration: Self.quick) { container in
                let about = try await Self.patiently { try await container.shareMetadata(for: address) }
                guard let rootID = about.hierarchicalRootRecordID else { throw CloudProblem.gone }
                // Two readers can use one iCloud: then it is in their own part of it.
                let isTheirs = about.participantRole == .owner
                if !isTheirs, about.participantStatus != .accepted { _ = try await Self.patiently { try await container.accept(about) } }
                let database = isTheirs ? Self.container.privateCloudDatabase : Self.container.sharedCloudDatabase
                var root: CKRecord?
                // Having joined can take a moment to go around.
                for wait in [0.0, 0.5, 1.5] where root == nil {
                    if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
                    root = try await Self.found([rootID], in: database).first
                }
                guard let root, let (files, size) = Self.read(root) else { throw CloudProblem.gone }
                return SharedCopy(files: files, piece: size) { file, pieces, done in Self.fetch(file, pieces, in: rootID.zoneID, of: database, done) }
            }
        }
    }

    private static func fetch(_ file: Int, _ pieces: ClosedRange<Int64>, in zone: CKRecordZone.ID, of database: CKDatabase, _ done: @escaping SharedCopy.Done) {
        let ids = pieces.map { CKRecord.ID(recordName: Name.piece($0, of: file), zoneID: zone) }
        let got = Pieces()
        let asking = CKFetchRecordsOperation(recordIDs: ids)
        asking.configuration = quick
        asking.desiredKeys = [Name.data]
        asking.perRecordResultBlock = { id, result in
            got.add(id, result.flatMap { record in
                Result {
                    guard let file = (record[Name.data] as? CKAsset)?.fileURL else { throw CloudProblem.gone }
                    // iCloud leaves it on the disk. It is read, and gone.
                    defer { try? FileManager.default.removeItem(at: file) }
                    return try Data(contentsOf: file)
                }
            })
        }
        asking.fetchRecordsResultBlock = { result in
            done(Result {
                do {
                    let all = try got.inOrder(ids)
                    try result.get()
                    return all
                } catch { throw words(error) }
            })
        }
        database.add(asking)
    }

    /// Written by the operation's own thread, one piece after the other, and read when it is over.
    private final class Pieces: @unchecked Sendable {
        private let lock = NSLock()
        private var got: [CKRecord.ID: Result<Data, Error>] = [:]

        func add(_ id: CKRecord.ID, _ result: Result<Data, Error>) { lock.withLock { got[id] = result } }

        func inOrder(_ ids: [CKRecord.ID]) throws -> Data {
            try lock.withLock { try ids.reduce(into: Data()) { all, id in all += try got[id]?.get() ?? Data() } }
        }
    }

    private static let quick: CKOperation.Configuration = {
        let config = CKOperation.Configuration()
        config.qualityOfService = .userInitiated
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 60
        return config
    }()

    private static func read(_ root: CKRecord) -> (files: [SharedCopy.File], piece: Int64)? {
        guard let endings = root[Name.endings] as? [String], let sizes = root[Name.sizes] as? [Int64], let piece = root[Name.pieceSize] as? Int64,
              (1 ... 50 << 20).contains(piece), !endings.isEmpty, endings.count == sizes.count, sizes.allSatisfy({ $0 > 0 }) else { return nil }
        return (zip(endings, sizes).map { SharedCopy.File(ext: $0, size: $1) }, piece)
    }

    // MARK: - Asking iCloud

    /// Those of the records that are there. `fields` leaves out what isn't needed of them.
    private static func found(_ ids: [CKRecord.ID], in database: CKDatabase, fields: [String]? = nil) async throws -> [CKRecord] {
        let answers = try await patiently { try await database.records(for: ids, desiredKeys: fields) }
        return try ids.compactMap { id in
            do {
                return try answers[id]?.get()
            } catch let error as CKError where [.unknownItem, .zoneNotFound].contains(error.code) {
                return nil
            }
        }
    }

    private static func save(_ records: [CKRecord], in database: CKDatabase) async throws -> [CKRecord] {
        try await patiently {
            let answers = try await database.modifyRecords(saving: records, deleting: [], savePolicy: .changedKeys, atomically: true).saveResults
            var saved: [CKRecord] = [], problem: Error?
            for id in records.map(\.recordID) {
                do {
                    if let record = try answers[id]?.get() { saved.append(record) }
                } catch {
                    // The others only say that one of them failed.
                    if problem == nil || (problem as? CKError)?.code == .batchRequestFailed { problem = error }
                }
            }
            if let problem { throw problem }
            return saved
        }
    }

    /// iCloud says when to come back, if it is busy.
    private static func patiently<T>(_ ask: () async throws -> T) async throws -> T {
        for _ in 0 ..< 3 {
            do {
                return try await ask()
            } catch let error as CKError {
                guard let wait = error.retryAfterSeconds, wait <= 30 else { throw error }
                try await Task.sleep(for: .seconds(max(wait, 0.5)))
            }
        }
        return try await ask()
    }

    private static func inWords<T>(_ ask: () async throws -> T) async throws -> T {
        do { return try await ask() } catch { throw words(error) }
    }

    private static func words(_ error: Error) -> Error {
        guard let error = error as? CKError else { return error }
        switch error.code {
        case .operationCancelled: return CancellationError()
        case .notAuthenticated, .accountTemporarilyUnavailable, .managedAccountRestricted: return CloudProblem.signedOut
        case .networkUnavailable, .networkFailure, .serviceUnavailable, .requestRateLimited, .zoneBusy: return CloudProblem.notAnswering
        case .quotaExceeded: return CloudProblem.full
        case .unknownItem, .zoneNotFound, .userDeletedZone, .assetNotAvailable: return CloudProblem.gone
        case .permissionFailure, .participantMayNeedVerification: return CloudProblem.letGo
        case .partialFailure: return error.partialErrorsByItemID?.values.first.map(words) ?? CloudProblem.troubled
        default: return CloudProblem.troubled
        }
    }
}

private extension Array {
    func runs(of size: Int) -> [ArraySlice<Element>] { stride(from: 0, to: count, by: size).map { self[$0 ..< Swift.min($0 + size, count)] } }
}

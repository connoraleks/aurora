import CryptoKit
import Foundation

/// Reading and writing the app's folder in the reader's iCloud. Everything here can wait on
/// iCloud, so none of it runs on the main thread. `root` is the iCloud container; tests and the
/// sample library use an ordinary folder.
struct CloudFiles: Sendable {
    let root: URL

    /// What the reader sees in iCloud Drive as "Book Worms".
    var documents: URL { root.appendingPathComponent("Documents", isDirectory: true) }
    /// iCloud keeps what is outside Documents in step too, and shows it to nobody.
    var records: URL { root.appendingPathComponent("Records", isDirectory: true) }

    enum Problem: LocalizedError {
        case notDownloaded, notSaved

        var errorDescription: String? {
            switch self {
            case .notDownloaded: "This book couldn't be downloaded from iCloud. Check your connection and try again."
            case .notSaved: "This book couldn't be saved to iCloud."
            }
        }
    }

    /// Runs `work` where it may wait for as long as iCloud takes.
    static func away<T>(at priority: DispatchQoS.QoSClass = .utility, _ work: @escaping () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: priority).async { done.resume(with: Result(catching: work)) }
        }
    }

    func prepare() throws {
        for folder in [documents, records] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    func url(_ path: String) -> URL { documents.appendingPathComponent(path) }

    static func size(of url: URL) -> Int64 {
        ((try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    // MARK: Books

    /// Copies a book into the folder, under a name nothing else has. A file of the same name and
    /// size is the same file, put there by another device.
    /// - Parameter listed: the sizes of the files iCloud has, downloaded here or not.
    func store(_ local: URL, as name: String, listed: [String: Int64]) throws -> CloudFile {
        let size = Self.size(of: local)
        for number in 1 ... 500 {
            let path = CloudShelf.numbered(name, number)
            if let there = listed[path] {
                if there == size { return CloudFile(path: path, size: size, isUploaded: false) }
                continue
            }
            let target = url(path)
            guard !FileManager.default.fileExists(atPath: target.path) else {
                if Self.size(of: target) == size { return CloudFile(path: path, size: size, isUploaded: false) }
                continue
            }
            try coordinateWriting(at: target, options: .forReplacing) { try FileManager.default.copyItem(at: local, to: $0) }
            return CloudFile(path: path, size: size, isUploaded: false)
        }
        throw Problem.notSaved
    }

    /// Waits for a book to come down from iCloud, then copies it to `destination`. Cancel the
    /// coordinator to stop waiting.
    func take(_ path: String, to destination: URL, with coordinator: NSFileCoordinator) throws {
        let source = url(path)
        try? FileManager.default.startDownloadingUbiquitousItem(at: source)
        var failed: NSError?
        var copyError: Error?
        coordinator.coordinate(readingItemAt: source, options: [], error: &failed) { readable in
            do { try FileManager.default.copyItem(at: readable, to: destination) } catch { copyError = error }
        }
        guard failed == nil, copyError == nil, FileManager.default.fileExists(atPath: destination.path) else { throw Problem.notDownloaded }
    }

    func remove(_ path: String) throws {
        try coordinateWriting(at: url(path), options: .forDeleting) { try FileManager.default.removeItem(at: $0) }
    }

    /// Gives back the space of iCloud's own copy on this device. The file stays in iCloud.
    func evict(_ path: String) {
        try? FileManager.default.evictUbiquitousItem(at: url(path))
    }

    // MARK: Records

    static func recordName(for key: String) -> String {
        SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() + ".json"
    }

    func write(_ record: CloudRecord) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(record)
        try coordinateWriting(at: records.appendingPathComponent(Self.recordName(for: record.key)), options: .forReplacing) {
            try data.write(to: $0, options: .atomic)
        }
    }

    /// The records already on this device; the others are asked for and read next time.
    /// `complete` is false while one is still on its way.
    func readRecords(_ listed: [CloudFile]) -> (records: [CloudRecord], complete: Bool) {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var found: [CloudRecord] = []
        var complete = true
        for file in listed where file.ext == "json" {
            let url = records.appendingPathComponent(file.path)
            guard file.isDownloaded else {
                complete = false
                try? FileManager.default.startDownloadingUbiquitousItem(at: url)
                continue
            }
            // What is here is read meanwhile; the newest is listed again once it has come.
            if !file.isCurrent { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
            settleConflict(at: url)
            var failed: NSError?
            NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &failed) { readable in
                if let data = try? Data(contentsOf: readable), let record = try? decoder.decode(CloudRecord.self, from: data) { found.append(record) }
            }
        }
        return (found, complete)
    }

    /// Two devices wrote the record at once. iCloud has picked one, the same one everywhere, and
    /// keeps the other until told it isn't needed.
    private func settleConflict(at url: URL) {
        guard let others = NSFileVersion.unresolvedConflictVersionsOfItem(at: url), !others.isEmpty else { return }
        for other in others { other.isResolved = true }
        try? NSFileVersion.removeOtherVersionsOfItem(at: url)
    }

    private func coordinateWriting(at url: URL, options: NSFileCoordinator.WritingOptions, _ work: (URL) throws -> Void) throws {
        var failed: NSError?
        var workError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &failed) { target in
            do { try work(target) } catch { workError = error }
        }
        if let error = workError ?? failed { throw error }
    }
}

/// What is in the folder now, downloaded or not.
struct CloudListing: Equatable, Sendable {
    var books: [CloudFile] = []
    var records: [CloudFile] = []
}

/// Watches the folder and says what is in it, first when it knows it all and then at each change.
@MainActor
protocol CloudWatch: AnyObject {
    var onListing: ((CloudListing) -> Void)? { get set }
    func start()
    func stop()
}

/// The real one: iCloud's own list of the container, which knows files this device hasn't downloaded.
@MainActor
final class CloudContainerWatch: CloudWatch {
    var onListing: ((CloudListing) -> Void)?
    private let container: String
    private let query = NSMetadataQuery()
    private var observers: [NSObjectProtocol] = []

    init(root: URL) {
        container = root.lastPathComponent
        query.searchScopes = [NSMetadataQueryUbiquitousDocumentsScope, NSMetadataQueryUbiquitousDataScope]
        query.predicate = NSPredicate(format: "%K LIKE '*'", NSMetadataItemFSNameKey)
        query.notificationBatchingInterval = 1
    }

    func start() {
        guard observers.isEmpty else { return }
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: query, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.report() }
            })
        }
        query.start()
    }

    func stop() {
        query.stop()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
    }

    private func report() {
        query.disableUpdates()
        defer { query.enableUpdates() }
        var listing = CloudListing()
        for case let item as NSMetadataItem in query.results {
            guard let path = item.value(forAttribute: NSMetadataItemPathKey) as? String,
                  let (area, inside) = Self.place(of: path, container: container) else { continue }
            let state = item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String
            let turnedAway = (item.value(forAttribute: NSMetadataUbiquitousItemUploadingErrorKey) as? NSError)?.code == CocoaError.Code.ubiquitousFileNotUploadedDueToQuota.rawValue
            let file = CloudFile(
                path: inside,
                size: (item.value(forAttribute: NSMetadataItemFSSizeKey) as? NSNumber)?.int64Value ?? 0,
                isDownloaded: state != NSMetadataUbiquitousItemDownloadingStatusNotDownloaded,
                isCurrent: state == nil || state == NSMetadataUbiquitousItemDownloadingStatusCurrent,
                isUploaded: (item.value(forAttribute: NSMetadataUbiquitousItemIsUploadedKey) as? NSNumber)?.boolValue ?? true,
                downloaded: (item.value(forAttribute: NSMetadataUbiquitousItemPercentDownloadedKey) as? NSNumber).map { $0.doubleValue / 100 },
                isTurnedAway: turnedAway,
                changedAt: item.value(forAttribute: NSMetadataItemFSContentChangeDateKey) as? Date
            )
            switch area {
            case "Documents" where FolderScan.isBook(file.name): listing.books.append(file)
            case "Records": listing.records.append(file)
            default: break
            }
        }
        onListing?(listing)
    }

    /// "…/iCloud~com~x/Documents/Comics/Saga 1.cbz" → ("Documents", "Comics/Saga 1.cbz"). By
    /// name, because the same folder is written with and without "/private" in front.
    nonisolated static func place(of path: String, container: String) -> (area: String, inside: String)? {
        let parts = path.split(separator: "/").map(String.init)
        guard let at = parts.lastIndex(of: container), parts.count > at + 2 else { return nil }
        var inside = Array(parts[(at + 2)...])
        inside[inside.count - 1] = FolderScan.realName(inside[inside.count - 1])
        return (parts[at + 1], inside.joined(separator: "/"))
    }
}

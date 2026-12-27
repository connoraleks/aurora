#if DEBUG
import Foundation

/// An ordinary folder in iCloud's place, for tests and the sample library: what is in it is what
/// "iCloud" has. Call `report()` after changing it by hand, as another device would.
@MainActor
final class FolderWatch: CloudWatch {
    var onListing: ((CloudListing) -> Void)?
    /// Files, by path, that act as not downloaded, still on their way up, or turned away.
    var away: Set<String> = []
    var uploading: Set<String> = []
    var turnedAway: Set<String> = []
    private let files: CloudFiles

    init(files: CloudFiles) { self.files = files }

    func start() { report() }
    func stop() {}

    func report() {
        onListing?(CloudListing(books: list(files.documents).filter { FolderScan.isBook($0.name) }, records: list(files.records)))
    }

    private func list(_ folder: URL) -> [CloudFile] {
        let paths = (try? FileManager.default.subpathsOfDirectory(atPath: folder.path)) ?? []
        return paths.sorted().compactMap { path in
            var isFolder: ObjCBool = false
            let url = folder.appendingPathComponent(path)
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), !isFolder.boolValue else { return nil }
            return CloudFile(path: path, size: CloudFiles.size(of: url), isDownloaded: !away.contains(path),
                             isUploaded: !uploading.contains(path) && !turnedAway.contains(path), isTurnedAway: turnedAway.contains(path),
                             changedAt: (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date)
        }
    }

    /// `-showcaseCloud ask|on`: the sample library with a folder in iCloud's place, before the
    /// question and after a yes (books in every state a row can show).
    static func startSample(_ state: String, library: LibraryStore) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("showcase-icloud", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
        let files = CloudFiles(root: root)
        try? files.prepare()
        // Nothing can be read in these: they are for their rows.
        let names = ["The Tidewater Almanac - Ines Calder.epub", "Small Hours - Leo Marsh.epub", "Harbor Lights 003 (2024).cbz"]
        for (number, name) in names.enumerated() { try? Data(repeating: 1, count: 2_000_000 + number).write(to: files.url(name)) }
        let watch = FolderWatch(files: files)
        watch.away = Set(names)
        let cloud = CloudLibrary.shared
        cloud.forgetChoice(of: ShowcaseFixtures.me)
        cloud.connect(library: library, reader: ShowcaseFixtures.me, api: nil)
        cloud.start(files: files, watch: watch)
        if state == "on" { cloud.choose(true) }
    }
}
#endif

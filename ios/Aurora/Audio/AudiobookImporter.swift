import AVFoundation
import UIKit
import UniformTypeIdentifiers

enum AudiobookImportError: LocalizedError {
    case protected
    case noAudio
    case unreadable

    var errorDescription: String? {
        switch self {
        case .protected:
            return "This audiobook is DRM-protected (for example from Audible or Apple Books), so it can't be played here. You can still log your listening with Log progress."
        case .noAudio:
            return "No audiobook files were found there. Book Worms plays M4B, M4A and MP3 files."
        case .unreadable:
            return "This audio file couldn't be opened. It may be damaged, or in a format Book Worms can't play."
        }
    }
}

/// Copies an audiobook into the app's private library and reads what its files say about
/// themselves: length, chapter marks, title, author and cover. One M4B, several MP3s
/// picked together, or a folder of them all become one book. The files never leave the
/// phone; only the listener's place is shared.
enum AudiobookImporter {
    /// The folder an audiobook's files are kept in, inside `LibraryStore.booksDirectory`.
    static func folderName(for id: UUID) -> String { "\(id.uuidString).audio" }

    /// What a book's files are called in there, by their endings in playing order.
    static func trackNames(_ endings: [String]) -> [String] {
        endings.enumerated().map { String(format: "%04d.%@", $0 + 1, $1) }
    }

    /// Whether a picked or shared item is an audiobook: an audio file, or a folder holding some.
    static func isAudiobook(_ url: URL) -> Bool {
        if AudioFiles.isAudio(url) { return true }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return false }
        return !audioFiles(in: url).isEmpty
    }

    @MainActor
    static func importAudiobook(from sources: [URL], into library: LibraryStore, filling waiting: BookImporter.Waiting? = nil) async throws -> BookImporter.ImportResult {
        let id = UUID()
        let folder = LibraryStore.booksDirectory.appendingPathComponent(folderName(for: id), isDirectory: true)

        // Files from the document picker or "Open in" are security-scoped; a folder's
        // scope covers everything inside it.
        let scoped = sources.filter { $0.startAccessingSecurityScopedResource() }
        defer { scoped.forEach { $0.stopAccessingSecurityScopedResource() } }

        do {
            let staged = try await Task.detached(priority: .userInitiated) {
                try stage(sources, into: folder)
            }.value
            let facts = try await read(staged)

            let identifier = "audio:\(staged.bytes)-\(Int(facts.totalSeconds.rounded()))"
            let existing = library.existing(identifier: identifier, title: facts.title, matchTitle: false, besides: waiting?.id)
            // Taken off this device to save space, and handed over again by the reader.
            let handedOver = waiting == nil && existing?.isAway == true
            if let existing, !handedOver {
                try? FileManager.default.removeItem(at: folder)
                return .alreadyInLibrary(existing)
            }

            var coverFileName: String?
            if let data = facts.cover ?? staged.coverData,
               let image = CoverImages.downsample(data, maxPixels: 1600) ?? UIImage(data: data),
               let jpeg = image.jpegData(compressionQuality: 0.85)
            {
                let name = "\(id.uuidString).jpg"
                if (try? jpeg.write(to: LibraryStore.coversDirectory.appendingPathComponent(name))) != nil {
                    coverFileName = name
                }
            }

            var book = LocalBook(
                id: id,
                fileName: folderName(for: id),
                title: facts.title,
                authors: facts.authors,
                identifier: identifier,
                coverFileName: coverFileName,
                addedAt: Date()
            )
            book.audio = LocalAudio(tracks: facts.tracks, chapters: facts.chapters, narrators: facts.narrators.isEmpty ? nil : facts.narrators)
            if handedOver, let existing {
                library.fill(existing.id, with: book, known: true)
                return .alreadyInLibrary(library.book(id: existing.id) ?? existing)
            }
            return BookImporter.finish(book, in: library, filling: waiting)
        } catch {
            try? FileManager.default.removeItem(at: folder)
            throw error
        }
    }

    // MARK: - Copying the files in

    struct Staged {
        /// The copies, in playing order, with the names the files had.
        var files: [(url: URL, originalName: String)]
        var bytes: Int
        /// The folder's own name, when a folder was picked.
        var folderName: String?
        /// A picture found beside the files (cover.jpg and the like).
        var coverData: Data?
    }

    /// Every audio file under `folder`, in playing order ("CD1/01" before "CD2/01").
    static func audioFiles(in folder: URL) -> [URL] {
        guard let walker = FileManager.default.enumerator(
            at: folder, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else { return [] }
        var found: [URL] = []
        for case let url as URL in walker where AudioFiles.isAudio(url) {
            found.append(url)
            if found.count >= 2000 { break }
        }
        let base = folder.standardizedFileURL.path
        return found.sorted {
            let a = String($0.standardizedFileURL.path.dropFirst(base.count))
            let b = String($1.standardizedFileURL.path.dropFirst(base.count))
            return a.localizedStandardCompare(b) == .orderedAscending
        }
    }

    private static func stage(_ sources: [URL], into folder: URL) throws -> Staged {
        var files: [URL] = []
        var folderName: String?
        var coverData: Data?
        var loose: [URL] = []
        for source in sources {
            if (try? source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                files += audioFiles(in: source)
                folderName = folderName ?? source.lastPathComponent
                coverData = coverData ?? coverPicture(in: source)
            } else if AudioFiles.isAudio(source) {
                loose.append(source)
            }
        }
        files += AudioFiles.sorted(loose)
        guard !files.isEmpty else { throw AudiobookImportError.noAudio }

        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var staged = Staged(files: [], bytes: 0, folderName: folderName, coverData: coverData)
        for (source, name) in zip(files, trackNames(files.map { $0.pathExtension.lowercased() })) {
            let destination = folder.appendingPathComponent(name)
            try copy(source, to: destination)
            // The share sheet leaves a copy of its own in the app's Inbox: one copy is enough.
            if BookImporter.isInboxCopy(source) { try? FileManager.default.removeItem(at: source) }
            staged.bytes += (try? destination.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            staged.files.append((destination, source.lastPathComponent))
        }
        return staged
    }

    /// Copies one file, waiting for iCloud to download it first if it has to.
    static func copy(_ source: URL, to destination: URL) throws {
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: source, options: [], error: &coordinationError) { readable in
            do { try FileManager.default.copyItem(at: readable, to: destination) } catch { copyError = error }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
    }

    /// "cover.jpg" or "folder.jpg" beside the files, else the first picture there.
    private static func coverPicture(in folder: URL) -> Data? {
        guard let items = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { return nil }
        let pictures = items.filter { ["jpg", "jpeg", "png"].contains($0.pathExtension.lowercased()) }
        let named = pictures.first { ["cover", "folder", "front"].contains($0.deletingPathExtension().lastPathComponent.lowercased()) }
        guard let url = named ?? AudioFiles.sorted(pictures).first else { return nil }
        var data: Data?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { readable in
            data = try? Data(contentsOf: readable)
        }
        return data
    }

    // MARK: - Reading what the files say

    struct Facts {
        var title: String
        var authors: [String]
        var narrators: [String]
        var tracks: [AudioTrack]
        var chapters: [AudioMark]
        var cover: Data?

        var totalSeconds: Double { tracks.reduce(0) { $0 + $1.seconds } }
    }

    private struct FileFacts {
        var seconds: Double
        var title: String?
        var album: String?
        var artist: String?
        var albumArtist: String?
        var composer: String?
        var artwork: Data?
        /// The file's own chapter marks, in seconds from its start.
        var chapters: [AudioMark]
    }

    static func read(_ staged: Staged) async throws -> Facts {
        var files: [FileFacts] = []
        for file in staged.files {
            // Exact lengths: MP3s only estimate theirs otherwise, and chapters are placed by them.
            files.append(try await read(AVURLAsset(url: file.url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])))
        }
        return try facts(files, names: staged.files.map(\.url.lastPathComponent), originalNames: staged.files.map(\.originalName), folderName: staged.folderName)
    }

    /// The same for a clubmate's audiobook, from their computer. A few files at a time: each takes
    /// some questions there and back, and a book can have hundreds.
    static func read(_ remote: [RemoteFile], progress: @escaping @Sendable (Double) -> Void) async throws -> Facts {
        var found: [Int: FileFacts] = [:]
        try await withThrowingTaskGroup(of: (Int, FileFacts).self) { group in
            for (index, file) in remote.enumerated() {
                if index >= 6, let (number, facts) = try await group.next() { found[number] = facts }
                progress(Double(found.count) / Double(remote.count))
                group.addTask {
                    let audio = RemoteAudio(file)
                    do { return (index, try await read(audio.asset)) } catch { throw audio.problem ?? error }
                }
            }
            for try await (number, facts) in group { found[number] = facts }
        }
        let names = trackNames(remote.map(\.ext))
        return try facts(remote.indices.compactMap { found[$0] }, names: names, originalNames: names, folderName: nil)
    }

    private static func facts(_ files: [FileFacts], names: [String], originalNames: [String], folderName: String?) throws -> Facts {
        guard let first = files.first else { throw AudiobookImportError.noAudio }
        let tracks = zip(names, files).map { AudioTrack(fileName: $0, seconds: $1.seconds) }
        let timeline = AudioTimeline(tracks: tracks)

        // One file: its own marks. Several: a chapter per file, or each file's own marks
        // when the parts are themselves chaptered.
        var chapters: [AudioMark] = []
        if files.count == 1 {
            chapters = first.chapters
        } else if files.contains(where: { $0.chapters.count > 1 }) {
            for (index, file) in files.enumerated() {
                if file.chapters.isEmpty {
                    chapters.append(AudioMark(title: file.title ?? "Part \(index + 1)", start: timeline.starts[index]))
                } else {
                    chapters += file.chapters.map { AudioMark(title: $0.title, start: timeline.starts[index] + $0.start) }
                }
            }
        } else {
            let tagged = files.compactMap { $0.title?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            // Tags name the chapters only when every file has its own; rips often repeat the book's name.
            let titles = tagged.count == files.count && Set(tagged).count == files.count
                ? tagged
                : AudioFiles.chapterTitles(fileNames: originalNames)
            chapters = titles.enumerated().map { AudioMark(title: $1, start: timeline.starts[$0]) }
        }

        let fallbackName = folderName ?? originalNames.first ?? "Audiobook"
        let tagTitle = files.count == 1 ? (first.album ?? first.title) : first.album
        let title = tagTitle?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty ?? AudioFiles.bookTitle(from: fallbackName)
        let author = (first.albumArtist ?? first.artist)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
        let narrator = first.composer?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty

        return Facts(
            title: title,
            authors: author.map(people) ?? [],
            narrators: narrator.map(people) ?? [],
            tracks: tracks,
            chapters: chapters,
            cover: files.lazy.compactMap(\.artwork).first
        )
    }

    /// "Frank Herbert; Brian Herbert" is two people. A comma is left alone ("Tolkien, J.R.R.").
    private static func people(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == ";" || $0 == "/" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    private static func read(_ asset: AVURLAsset) async throws -> FileFacts {
        let duration: CMTime
        let protected: Bool
        let playable: Bool
        do {
            (duration, protected, playable) = try await asset.load(.duration, .hasProtectedContent, .isPlayable)
        } catch {
            throw AudiobookImportError.unreadable
        }
        if protected { throw AudiobookImportError.protected }
        guard playable, duration.seconds.isFinite, duration.seconds > 0 else { throw AudiobookImportError.unreadable }

        let common = (try? await asset.load(.commonMetadata)) ?? []
        let all = (try? await asset.load(.metadata)) ?? []
        var facts = FileFacts(seconds: duration.seconds, chapters: [])
        facts.title = await string(common, .commonIdentifierTitle)
        facts.album = await string(common, .commonIdentifierAlbumName)
        facts.artist = await string(common, .commonIdentifierArtist)
        facts.artwork = await data(common, .commonIdentifierArtwork)
        facts.albumArtist = await firstString(all, [.iTunesMetadataAlbumArtist, .id3MetadataBand])
        facts.composer = await firstString(all, [.iTunesMetadataComposer, .id3MetadataComposer])
        facts.chapters = await chapterMarks(asset, length: duration.seconds)
        return facts
    }

    private static func chapterMarks(_ asset: AVURLAsset, length: Double) async -> [AudioMark] {
        var groups = (try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: Locale.preferredLanguages)) ?? []
        if groups.isEmpty, let locale = (try? await asset.load(.availableChapterLocales))?.first {
            groups = (try? await asset.loadChapterMetadataGroups(withTitleLocale: locale, containingItemsWithCommonKeys: [])) ?? []
        }
        var marks: [AudioMark] = []
        for (index, group) in groups.enumerated() {
            let start = group.timeRange.start.seconds
            guard start.isFinite, start >= 0, start < length, start >= (marks.last?.start ?? 0) else { continue }
            let title = await string(group.items, .commonIdentifierTitle)?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty
            marks.append(AudioMark(title: title ?? "Chapter \(index + 1)", start: start))
        }
        return marks.count > 1 ? marks : []
    }

    private static func string(_ items: [AVMetadataItem], _ identifier: AVMetadataIdentifier) async -> String? {
        guard let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: identifier).first else { return nil }
        return try? await item.load(.stringValue)
    }

    private static func firstString(_ items: [AVMetadataItem], _ identifiers: [AVMetadataIdentifier]) async -> String? {
        for identifier in identifiers {
            if let value = await string(items, identifier), !value.isEmpty { return value }
        }
        return nil
    }

    private static func data(_ items: [AVMetadataItem], _ identifier: AVMetadataIdentifier) async -> Data? {
        guard let item = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: identifier).first else { return nil }
        return try? await item.load(.dataValue)
    }
}

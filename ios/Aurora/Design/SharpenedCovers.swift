import CryptoKit
import UIKit

/// Sharpened covers, kept on the phone so each one is made once.
///
/// Every sharpening pass (CoverUpscaler) opens a new session, and Apple's full-quality model
/// writes about 69 MB of temporary files each time one opens. Kept only in memory, the same
/// covers were sharpened again on every launch, and by each screen that asked at the same
/// moment: iOS logged 1 GB of writes in 8 minutes (2026-12-23).
actor SharpenedCovers {
    static let shared = SharpenedCovers(
        directory: (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory)
            .appendingPathComponent("SharpenedCovers", isDirectory: true)
    ) { await CoverUpscaler.upscale($0) }

    private let directory: URL
    /// The folder's size limit in bytes; the pictures saved longest ago go first.
    private let byteLimit: Int
    private let sharpen: @Sendable (UIImage) async -> UIImage?
    private var running: [String: Task<UIImage?, Never>] = [:]

    init(directory: URL, byteLimit: Int = 100_000_000, sharpen: @escaping @Sendable (UIImage) async -> UIImage?) {
        self.directory = directory
        self.byteLimit = byteLimit
        self.sharpen = sharpen
    }

    /// The sharpened copy of `small`, the cover at `url`: the kept one, the one being made for
    /// another screen, or a new one. Nil when the phone can't sharpen it.
    func image(for url: URL, small: UIImage) async -> UIImage? {
        let name = Self.fileName(for: url, small: small)
        if let task = running[name] { return await task.value }
        let file = directory.appendingPathComponent(name)
        // Decoded here, off the main thread, not when it's first drawn.
        if let data = try? Data(contentsOf: file), let kept = CoverImages.downsample(data, maxPixels: 4096) { return kept }
        let task = Task { await sharpen(small) }
        running[name] = task
        let big = await task.value
        running[name] = nil
        if let big { save(big, to: file) }
        return big
    }

    /// Cover URLs never change content (a new cover gets a new URL). The size is part of the
    /// name because one cover can come in more than one (our stored copy, Open Library's own).
    private static func fileName(for url: URL, small: UIImage) -> String {
        let digest = SHA256.hash(data: Data(url.absoluteString.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
        return "\(digest)-\(small.cgImage?.width ?? 0)x\(small.cgImage?.height ?? 0).jpg"
    }

    private func save(_ image: UIImage, to file: URL) {
        guard let data = image.jpegData(compressionQuality: 0.9) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
        prune()
    }

    private func prune() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys)) else { return }
        var kept = files.compactMap { file -> (file: URL, bytes: Int, saved: Date)? in
            guard let values = try? file.resourceValues(forKeys: keys) else { return nil }
            return (file, values.fileSize ?? 0, values.contentModificationDate ?? .distantPast)
        }
        .sorted { $0.saved < $1.saved }
        var total = kept.reduce(0) { $0 + $1.bytes }
        while total > byteLimit, !kept.isEmpty {
            let oldest = kept.removeFirst()
            try? FileManager.default.removeItem(at: oldest.file)
            total -= oldest.bytes
        }
    }
}

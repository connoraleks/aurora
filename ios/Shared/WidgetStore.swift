import Foundation
import ImageIO
import UIKit

/// Reads and writes `WidgetSnapshot` in the App Group shared by the app and its widgets.
///
/// App Groups need a paid Apple Developer team, so the group id comes from the build
/// (`AURORA_APP_GROUP` in Config/Secrets.xcconfig, surfaced as `AuroraAppGroup` in Info.plist).
/// Without it everything here is a no-op and the widgets show a setup note: the app still builds
/// and runs on a free Personal Team.
enum WidgetStore {
    static var groupId: String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: "AuroraAppGroup") as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
    }

    static var container: URL? {
        groupId.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
    }

    static var isAvailable: Bool { container != nil }

    private static var snapshotURL: URL? { container?.appendingPathComponent("widget-snapshot.json") }
    /// Logs made from a widget that haven't reached the server yet (see `WidgetActions`).
    static var pendingURL: URL? { container?.appendingPathComponent("widget-pending-logs.json") }
    /// Logs taken back with Undo that may already be saved, waiting to be deleted.
    static var pendingUndosURL: URL? { container?.appendingPathComponent("widget-pending-undos.json") }
    /// The signed-in reader's access token for widget saves (see `WidgetAuth`).
    static var authURL: URL? { container?.appendingPathComponent("widget-auth.json") }
    /// Your app theme for the "My theme" background (see `WidgetAppTheme`).
    static var themeURL: URL? { container?.appendingPathComponent("widget-theme.json") }
    /// Covers from a plain folder instead of the App Group: set only by the preview renderer
    /// (scripts/render-widgets.sh), which runs outside the app and has no group.
    static var coversOverride: URL?
    static var coversDirectory: URL? { coversOverride ?? container?.appendingPathComponent("WidgetCovers", isDirectory: true) }

    static func read() -> WidgetSnapshot? {
        guard let url = snapshotURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    /// Returns false when nothing changed (so the caller can skip reloading timelines).
    @discardableResult
    static func write(_ snapshot: WidgetSnapshot, force: Bool = false) -> Bool {
        guard let url = snapshotURL else { return false }
        if !force, let current = read(), current.reading == snapshot.reading, current.lastLog == snapshot.lastLog, current.goal == snapshot.goal, current.streak == snapshot.streak,
           current.rings == snapshot.rings, current.finished == snapshot.finished, current.days == snapshot.days,
           current.shelves == snapshot.shelves, current.shelfBooks == snapshot.shelfBooks {
            return false
        }
        guard let data = try? encoder.encode(snapshot) else { return false }
        try? data.write(to: url, options: .atomic)
        return true
    }

    /// A saved cover, decoded no bigger than `maxPixels` on its longest side. Covers are saved
    /// large for the Cover widget, and WidgetKit refuses to draw an image with more pixels than
    /// the widget itself, so each widget asks for the size it draws.
    static func coverImage(_ file: String?, maxPixels: Int = 900) -> UIImage? {
        guard let file, let dir = coversDirectory else { return nil }
        let url = dir.appendingPathComponent(file)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, maxPixels),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }

    /// The longest side, in pixels, for a 2:3 cover filling a `size`-point tile at `scale`:
    /// as sharp as the tile can show, capped at twice the tile's pixel count (600x900 covers drew
    /// fine in small widgets, about 2x their pixels; WidgetKit drops images far past that).
    static func coverPixels(filling size: CGSize, scale: CGFloat) -> Int {
        let needed = max(size.height, size.width * 1.5) * scale
        // A 2:3 picture whose longest side is L covers L*L*2/3 pixels.
        let allowed = (2 * size.width * size.height * scale * scale * 1.5).squareRoot()
        return max(300, Int(min(needed, allowed).rounded(.down)))
    }

    /// The longest side, in pixels, for a whole cover fitted into `size` points: its height for a
    /// book, its width for art wider than it is tall (a square audiobook tile, a wraparound).
    static func coverPixels(fitting size: CGSize, scale: CGFloat) -> Int {
        max(300, Int((max(size.height, min(size.width, size.height * 1.5)) * scale).rounded(.down)))
    }

    static func readPending() -> [WidgetLog] {
        guard let url = pendingURL, let data = try? Data(contentsOf: url) else { return [] }
        return (try? decoder.decode([WidgetLog].self, from: data)) ?? []
    }

    static func writePending(_ logs: [WidgetLog]) {
        guard let url = pendingURL else { return }
        if logs.isEmpty {
            try? FileManager.default.removeItem(at: url)
        } else if let data = try? encoder.encode(logs) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func readPendingUndos() -> [WidgetUndo] {
        guard let url = pendingUndosURL, let data = try? Data(contentsOf: url) else { return [] }
        return (try? decoder.decode([WidgetUndo].self, from: data)) ?? []
    }

    static func writePendingUndos(_ undos: [WidgetUndo]) {
        guard let url = pendingUndosURL else { return }
        if undos.isEmpty {
            try? FileManager.default.removeItem(at: url)
        } else if let data = try? encoder.encode(undos) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func readTheme() -> WidgetAppTheme? {
        guard let url = themeURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(WidgetAppTheme.self, from: data)
    }

    /// Nil removes it (the app's own look). Returns false when nothing changed.
    @discardableResult
    static func writeTheme(_ theme: WidgetAppTheme?) -> Bool {
        guard let url = themeURL, theme != readTheme() else { return false }
        if let theme, let data = try? encoder.encode(theme) {
            try? data.write(to: url, options: .atomic)
        } else {
            try? FileManager.default.removeItem(at: url)
        }
        return true
    }

    static func readAuth() -> WidgetAuth? {
        guard let url = authURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(WidgetAuth.self, from: data)
    }

    /// Nil removes it (signed out).
    static func writeAuth(_ auth: WidgetAuth?) {
        guard let url = authURL else { return }
        guard let auth, let data = try? encoder.encode(auth) else {
            try? FileManager.default.removeItem(at: url)
            return
        }
        guard auth != readAuth() else { return }
        // Readable once the phone has been unlocked since it started, like the widgets themselves.
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

import Foundation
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
    static var coversDirectory: URL? { container?.appendingPathComponent("WidgetCovers", isDirectory: true) }

    static func read() -> WidgetSnapshot? {
        guard let url = snapshotURL, let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }

    /// Returns false when nothing changed (so the caller can skip reloading timelines).
    @discardableResult
    static func write(_ snapshot: WidgetSnapshot, force: Bool = false) -> Bool {
        guard let url = snapshotURL else { return false }
        if !force, let current = read(), current.reading == snapshot.reading, current.lastLog == snapshot.lastLog, current.goal == snapshot.goal, current.streak == snapshot.streak,
           current.rings == snapshot.rings, current.finished == snapshot.finished {
            return false
        }
        guard let data = try? encoder.encode(snapshot) else { return false }
        try? data.write(to: url, options: .atomic)
        return true
    }

    static func coverImage(_ file: String?) -> UIImage? {
        guard let file, let dir = coversDirectory else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent(file).path)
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

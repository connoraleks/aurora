import Foundation

/// What the "Log Audible Screenshot" Shortcuts action's notification can be answered with: the
/// share sheet's Undo, Move back / Keep and "Which book?" as the notification's buttons. It
/// travels with the notification, so a press works after the app was closed.
enum AudibleNote: Codable, Equatable {
    case saved(AudibleLog.Choice)
    /// Earlier than your place, which was at this percent.
    case earlier(AudibleLog.Choice, at: Double)
    /// Likeliest first, with each book's title.
    case which([AudibleLog.Choice], titles: [String])

    struct Button: Equatable {
        var id: String
        var title: String
    }

    enum Answer: Equatable {
        case undo(AudibleLog.Choice)
        /// Save it there, even though it's earlier.
        case save(AudibleLog.Choice)
        case keep
        /// The book is known now; its place still follows the usual rules (AudibleLog.settle).
        case pick(AudibleLog.Choice)
    }

    /// iOS shows no more than four.
    var buttons: [Button] {
        switch self {
        case .saved: return [.init(id: "undo", title: AudibleShare.undo)]
        case .earlier(_, let percent):
            return [.init(id: "move-back", title: AudibleShare.moveBack), .init(id: "keep", title: AudibleShare.keep(percent))]
        case .which(_, let titles):
            return titles.prefix(4).enumerated().map { .init(id: "book-\($0.offset)", title: $0.element) }
        }
    }

    func answer(to button: String) -> Answer? {
        guard let index = buttons.firstIndex(where: { $0.id == button }) else { return nil }
        switch self {
        case .saved(let choice): return .undo(choice)
        case .earlier(let choice, _): return index == 0 ? .save(choice) : .keep
        case .which(let choices, _): return choices.indices.contains(index) ? .pick(choices[index]) : nil
        }
    }

    // MARK: - With the notification

    static let key = "audible"

    var stored: String { (try? JSONEncoder().encode(self)).map { String(decoding: $0, as: UTF8.self) } ?? "" }

    init?(stored: String) {
        guard let note = try? JSONDecoder().decode(AudibleNote.self, from: Data(stored.utf8)) else { return nil }
        self = note
    }

    /// The log that saved this place, among the book's logs (newest first). Nil when it's gone.
    static func logId(for place: AudibleLog.Place, in logs: [(id: Int, format: String, percent: Double, position: Int?)]) -> Int? {
        logs.first { $0.format == "audiobook" && abs($0.percent - place.percent) < 0.01 && $0.position == place.positionSeconds }?.id
    }
}

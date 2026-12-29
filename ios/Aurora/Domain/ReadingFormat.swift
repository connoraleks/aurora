import Foundation

/// How a reader reads a book. A copy with none hasn't been said: it's never filled in for them.
/// The words match LABELS.format in src/domain/settings.ts.
enum ReadingFormat: String, CaseIterable, Identifiable {
    case physical, ebook, audiobook

    var id: String { rawValue }

    var label: String {
        switch self {
        case .physical: "Paper"
        case .ebook: "Ebook"
        case .audiobook: "Audiobook"
        }
    }
}

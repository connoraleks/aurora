import SwiftUI

/// Book files opened from another app ("Open in Book Worms"), waiting for the Library to add
/// them. iOS hands over several files one at a time, so the Library takes what has gathered.
/// They wait here through the launch and a sign-in too.
@MainActor @Observable final class IncomingFiles {
    static let shared = IncomingFiles()

    private(set) var waiting: [URL] = []

    func arrived(_ url: URL) { waiting.append(url) }

    func take() -> [URL] {
        defer { waiting = [] }
        return waiting
    }
}

extension View {
    /// On the reader and the player, which cover the whole app: a file opened from another app
    /// closes them, or the Library would be adding it out of sight.
    func closesForIncomingFile() -> some View { modifier(ClosesForIncomingFile()) }
}

private struct ClosesForIncomingFile: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.onChange(of: IncomingFiles.shared.waiting.isEmpty) { _, none in
            if !none { dismiss() }
        }
    }
}

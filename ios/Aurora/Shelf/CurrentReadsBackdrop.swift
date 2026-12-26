import SwiftUI

extension View {
    /// Home's and Library's backdrop: the cover of the book you're reading (the one Home leads
    /// with), with the others you're reading and what's up next glowing along the bottom. A
    /// theme across your app shows its color and your theme book instead (AmbientBackground's `yours`).
    /// CurrentReadsBackdrop on the website.
    func currentReadsBackdrop() -> some View { modifier(CurrentReadsBackdrop()) }
}

private struct CurrentReadsBackdrop: ViewModifier {
    @Environment(ShelfModel.self) private var shelf
    @Environment(LibraryStore.self) private var library
    @State private var cover: UIImage?
    @State private var glow: [UIImage] = []

    private var others: [ShelfEntry] { Array((Array(shelf.reading.dropFirst()) + shelf.upNext).prefix(6)) }

    func body(content: Content) -> some View {
        content
            .ambientBackground(cover: cover, shelf: glow, yours: true)
            .task(id: shelf.reading.first?.id) {
                guard let current = shelf.reading.first else {
                    cover = nil
                    return
                }
                let art = await coverArt(for: current)
                if !Task.isCancelled { withAnimation { cover = art } }
            }
            .task(id: others.map(\.id)) {
                var loaded: [UIImage] = []
                for entry in others {
                    if let art = await coverArt(for: entry) { loaded.append(art) }
                }
                if !Task.isCancelled { withAnimation { glow = loaded } }
            }
    }

    private func coverArt(for entry: ShelfEntry) async -> UIImage? {
        if let image = library.entryCover(for: entry) { return image }
        guard let url = entry.coverUrl.flatMap(URL.init) else { return nil }
        return await CoverLoader.image(for: url)
    }
}

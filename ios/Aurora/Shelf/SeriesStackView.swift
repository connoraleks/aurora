import SwiftUI

/// One series of your Library opened from its automatic stack (Stack series): every book of
/// it you have, in reading order, with "2 of 5 read · Next up" and "+ Add" slots for the ones
/// you don't have yet. New books of the series join by themselves. Mirrors /shelf?series=<key>
/// on the web.
struct SeriesStackView: View {
    let api: AuroraAPI
    let seriesKey: String
    /// Only books or only comics, as the Library was showing when the stack was opened.
    let kind: BookcaseKind?
    let layout: BookcaseLayout
    let localCover: (ShelfEntry) -> UIImage?
    let inApp: (ShelfEntry) -> Bool
    @Environment(ShelfModel.self) private var shelf
    @Environment(BookActions.self) private var actions
    @Environment(\.dismiss) private var dismiss
    /// Your shelf style, as the Library last loaded it: the series stands on the same boards.
    @AppStorage(ShelfLook.storageKey) private var shelfLookStored = ""
    @State private var gaps: [String: [MissingSeriesBook]] = [:]

    private var entries: [ShelfEntry] {
        Bookcase.filter(shelf.entries, kind: kind).filter { SeriesShelf.placement($0.bookcaseSeries)?.key == seriesKey }
    }

    /// The series' one shelf, as arranging by series shows it.
    private var sections: [Bookcase.Section<ShelfEntry>] {
        Bookcase.sections(entries, sort: .series, missing: gaps).filter { $0.id == "series-\(seriesKey)" }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Every book of this series in your library, in reading order. Books you add later join the stack by themselves.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                if sections.isEmpty {
                    EmptyNote("No books of this series here.", detail: "They may have moved to another series.")
                }
                BookcaseSectionsView(sections: sections, layout: layout, route: { $0 }, library: shelf.entries, localCover: localCover, inApp: inApp,
                                     eager: true, ownEntry: { $0 }, shelfLook: ShelfLook(stored: shelfLookStored))
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 900)
            .frame(maxWidth: .infinity)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        // The gaps ("+ Add" slots) reload with the shelf: they follow `shelf.version` below.
        .refreshable { await shelf.refresh() }
        .navigationTitle(sections.first?.title ?? "Series")
        .task(id: shelf.version) {
            guard !entries.isEmpty else { return }
            if let loaded = try? await api.seriesGaps(for: entries) { gaps = loaded }
        }
        // The last book left the series (removed, or its series was changed): back to the Library.
        .onChange(of: entries.isEmpty) { _, empty in
            if empty { dismiss() }
        }
    }
}

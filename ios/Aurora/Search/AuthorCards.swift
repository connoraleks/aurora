import SwiftUI

/// What a tap on an author's page does with a book from the catalog.
struct AuthorTileTaps {
    /// The tile being added or opened.
    let busy: String?
    let open: (AuthorTile) -> Void
    let want: (AuthorTile) -> Void
}

// MARK: - Up next

/// The book after the one you're on, in the series you're in the middle of.
struct AuthorUpNextCard: View {
    let next: AuthorSpace.UpNext
    let taps: AuthorTileTaps
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let tile = next.tile
        let row = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 16))
        row {
            AuthorTileLink(tile: tile, taps: taps).frame(width: 80)
            VStack(alignment: .leading, spacing: 4) {
                Text("UP NEXT")
                    .font(.caption2.weight(.semibold))
                    .tracking(1)
                    .foregroundStyle(Theme.accent)
                    .accessibilityLabel("Up next")
                    .accessibilityAddTraits(.isHeader)
                Text(tile.title)
                    .font(Theme.display(20))
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Text(next.line)
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                action(tile).padding(.top, 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Theme.accent.opacity(0.4), lineWidth: 1))
    }

    @ViewBuilder private func action(_ tile: AuthorTile) -> some View {
        if tile.status != nil {
            Label("In Want to read", systemImage: "bookmark.fill")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.ink)
        } else {
            Button { taps.want(tile) } label: {
                if taps.busy == tile.id { ProgressView().controlSize(.small) } else { Text("Want to read") }
            }
            .buttonStyle(.smallPill(selected: true))
            .disabled(taps.busy != nil)
            .accessibilityLabel("Want to read \(tile.title)")
            .accessibilityInputLabels(["Want to read"])
        }
    }
}

// MARK: - A series

/// A series in order, side by side: yours ticked off, the rest dimmed.
struct AuthorSeriesCard: View {
    let series: AuthorSpace.Series
    let taps: AuthorTileTaps
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var scaledWidth: CGFloat = 84

    var body: some View {
        let count = Text("\(series.read) of \(series.total) read").font(.subheadline).monospacedDigit().foregroundStyle(Theme.inkMuted)
        BookPageCard(title: series.name) {
            if !typeSize.isAccessibilitySize { count.fixedSize() }
        } content: {
            if typeSize.isAccessibilitySize { count }
            strip
        }
    }

    private var strip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 16) {
                    ForEach(series.tiles) { tile in
                        VStack(alignment: .leading, spacing: 10) {
                            AuthorTileLink(tile: tile, dimmed: tile.status == nil, taps: taps)
                            // A space keeps the row even where a book has no number.
                            Text(tile.seriesLabel.isEmpty ? " " : tile.seriesLabel)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(Theme.inkMuted)
                                .lineLimit(1)
                                .accessibilityHidden(true)
                        }
                        .frame(width: min(scaledWidth, 150))
                        .id(tile.id)
                    }
                }
            }
            // The shadows and marks of the covers spill past the row; the card cuts them at its edge.
            .scrollClipDisabled()
            .bleedsToPageEdge(20)
            // A long series opens where you are in it: the last one you read in view, and the edge
            // of the one before it, so it's plain there's more that way.
            .onChange(of: [series.place, series.tiles.count], initial: true) {
                guard series.place > 0 else { return }
                proxy.scrollTo(series.tiles[series.place].id, anchor: UnitPoint(x: 0.14, y: 0.5))
            }
        }
    }
}

// MARK: - Friends

/// Which friends read this author, and what they liked best.
struct AuthorFriendsCard: View {
    let friends: AuthorPage.Friends

    var body: some View {
        HStack(spacing: 14) {
            HStack(spacing: -8) {
                ForEach(friends.people) { SmallAvatar(url: $0.avatarUrl, name: $0.displayName, size: 32) }
            }
            Text(friends.line)
                .font(.subheadline)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }
}

// MARK: - The rest

/// The books that aren't part of a series, in the order you pick.
struct AuthorBooksCard: View {
    let title: String
    let tiles: [AuthorTile]
    let taps: AuthorTileTaps
    /// How many show before "Show all".
    private static let first = 12
    @State private var sort = AuthorSort.read
    @State private var showsAll = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .caption) private var scaledWidth: CGFloat = 84

    var body: some View {
        let sorted = sort.sorted(tiles)
        // One or two more than fit are simply shown.
        let shown = showsAll || sorted.count <= Self.first + 3 ? sorted : Array(sorted.prefix(Self.first))
        BookPageCard(title: title) {
            if tiles.count > 3 && !typeSize.isAccessibilitySize { sortMenu }
        } content: {
            if tiles.count > 3 && typeSize.isAccessibilitySize { sortMenu }
            CoverGridLayout(minimum: min(scaledWidth, 180), maximum: .infinity, spacing: 18, rowSpacing: 20) {
                ForEach(shown) { AuthorBookTile(tile: $0, taps: taps) }
            }
            if shown.count < sorted.count {
                Button("Show all \(sorted.count)") { Motion.run { showsAll = true } }
                    .buttonStyle(.smallPill)
                    .frame(maxWidth: .infinity)
                    .padding(.top, 4)
            }
        }
    }

    private var sortMenu: some View {
        Menu {
            Picker("Order", selection: $sort) {
                ForEach(AuthorSort.allCases) { Text($0.label).tag($0) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(sort.label)
                Image(systemName: "chevron.up.chevron.down").font(.caption2.weight(.semibold))
            }
            .font(.subheadline)
            .accentWords()
            .foregroundStyle(.pageAccent)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        // Tall enough to tap, without making the title's line taller.
        .padding(.vertical, -12)
        .accessibilityLabel("\(sort.label), change the order")
        .accessibilityInputLabels([sort.label, "Order"])
    }
}

/// A standalone book: its cover, its title, and your stars or the year it came out.
private struct AuthorBookTile: View {
    let tile: AuthorTile
    let taps: AuthorTileTaps

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            AuthorTileLink(tile: tile, taps: taps)
                .overlay(alignment: .bottomTrailing) {
                    if tile.status == nil, tile.candidate != nil {
                        CoverAddButton(busy: taps.busy == tile.id, spoken: "Want to read \(tile.title)") { taps.want(tile) }
                            // The circle's edge just past the corner, like the marks on yours.
                            .offset(x: 12, y: 12)
                    }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(tile.title).font(.caption.weight(.medium)).foregroundStyle(Theme.ink).lineLimit(1)
                if let rating = tile.rating, rating > 0 {
                    Stars(rating: rating, size: 10)
                } else {
                    Text(fact ?? " ").font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                }
            }
            // The cover says the title and whether it's yours.
            .accessibilityHidden(true)
        }
    }

    private var fact: String? {
        if let status = tile.status, status != "finished" { return SearchMatch.statusLabel(status) }
        return tile.year.map(String.init)
    }
}

// MARK: - A cover

/// Opens the book: its page when Book Worms has one, else it's looked up and made first.
private struct AuthorTileLink: View {
    let tile: AuthorTile
    var dimmed = false
    let taps: AuthorTileTaps

    var body: some View {
        link
            .accessibilityLabel(tile.spoken)
            .accessibilityInputLabels([tile.title])
    }

    @ViewBuilder private var link: some View {
        if let bookId = tile.bookId {
            NavigationLink(value: BookRoute(bookId: bookId)) { AuthorTileCover(tile: tile, dimmed: dimmed) }
                .zoomsFromCover(of: bookId)
                .bookMenu(bookId: bookId, title: tile.title, author: tile.authors.first, coverURL: tile.coverURL, known: tile.entry)
        } else {
            Button { taps.open(tile) } label: { AuthorTileCover(tile: tile, dimmed: dimmed) }
                .buttonStyle(.plain)
        }
    }
}

/// The cover as a book, ticked once it's read, with a bookmark while it waits in Want to read.
private struct AuthorTileCover: View {
    let tile: AuthorTile
    let dimmed: Bool

    private var mark: String? {
        switch tile.status {
        case "finished": "checkmark"
        case "want_to_read": "bookmark.fill"
        default: nil
        }
    }

    var body: some View {
        BookCoverView(title: tile.title, author: tile.authors.first, url: tile.coverURL, lit: true)
            .compositingGroup()
            .saturation(dimmed ? 0.65 : 1)
            .opacity(dimmed ? 0.45 : 1)
            .overlay(alignment: .bottomTrailing) {
                if let mark {
                    Image(systemName: mark)
                        // In a circle on the cover: at one size, so it never spills out.
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Theme.accentInk)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Theme.accent))
                        .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                        .offset(x: 6, y: 6)
                        .transition(.scale(scale: 0.4).combined(with: .opacity))
                }
            }
            .contentShape(Rectangle())
    }
}

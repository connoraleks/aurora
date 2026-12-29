import SwiftUI

/// "Get a copy" on the book page: a friend's paper copy to borrow, a free public-domain ebook
/// when there is one, then Libby and hoopla for borrowing with a library card, then stores that sell ebooks and audiobooks without DRM, with what we
/// know about each, then Kindle, Audible and Apple Books, marked as locked to their own apps.
/// The same card as the website's (src/app/(app)/books/[bookId]/get-a-copy.tsx); the page passes in only
/// what this phone may show (`GetACopy.shown`).
///
/// A book the reader hasn't started gets the `.short` card under the summary: the first
/// stores, with the rest behind "All N stores". Once they're reading it, it is a `.row` of
/// the "More" card that opens to the whole list.
struct GetACopyCard: View {
    enum Style {
        case short, row
    }

    /// Nil for a comic, which only has what friends would lend.
    let card: GetACopy?
    /// Friends' copies the reader could borrow, before everything else.
    var offers: [FriendCopy] = []
    var style: Style = .short
    /// Downloads the free ebook into the reader's library and ties it to this book.
    let addFreeEbook: (GetACopy.FreeEbook) async throws -> Void

    @State private var error: String?

    var body: some View {
        Group {
            switch style {
            case .short:
                BookPageCard(title: "Get a copy") {
                    if let card, !card.foldPurchases, card.shopCount > 0 {
                        Text("Opens the store's site").font(.caption).foregroundStyle(Theme.inkFaint)
                    }
                } content: {
                    list(short: true)
                }
            case .row:
                BookMoreRow(icon: "bag", label: "Get a copy", value: rowValue) {
                    list(short: false)
                }
            }
        }
        .errorAlert($error)
    }

    @ViewBuilder
    private func list(short: Bool) -> some View {
        if !offers.isEmpty { BorrowOffers(copies: offers, today: Lending.today()) }
        if let card { GetACopyList(card: card, short: short, error: $error, addFreeEbook: addFreeEbook) }
    }

    /// What the row holds, of what this phone may show: "Free ebook and stores", "Stores and
    /// free copies", "Libraries and stores", and so on. Matches the website's row.
    private var rowValue: String {
        if !offers.isEmpty { return "A friend would lend it" }
        guard let card else { return "" }
        let stores = card.shopCount > 0
        if card.freeEbook != nil { return stores ? "Free ebook and stores" : "Free ebook" }
        // Apple Books outside the US counts with the free copies, as it always has.
        let free = card.freeGroups.contains { !$0.isLibrary && !$0.links.isEmpty }
        if free { return stores ? "Stores and free copies" : "Free copies" }
        let library = card.freeGroups.contains { $0.isLibrary && !$0.links.isEmpty }
        if library { return stores ? "Libraries and stores" : "Libraries" }
        return "Stores"
    }
}

/// The free ebook and the stores, one under the other in the card or the row.
private struct GetACopyList: View {
    let card: GetACopy
    let short: Bool
    @Binding var error: String?
    let addFreeEbook: (GetACopy.FreeEbook) async throws -> Void

    /// How many store rows the short card shows before "All N stores".
    private static let shortStores = 2

    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var adding = false
    @State private var showsShops = false

    var body: some View {
        if let note = card.note { CopyNoteView(note: note) }
        if let ebook = card.freeEbook { freeEbook(ebook) }
        ForEach(card.freeGroups) { group($0) }
        if card.shopCount > 0 {
            if card.foldPurchases {
                RowDivider()
                shopsToggle
                if showsShops { shops }
            } else if short, card.shopCount > Self.shortStores, !showsShops {
                // The first stores, whichever groups they're in; the rest wait behind one row.
                VStack(alignment: .leading, spacing: 6) {
                    // Under the libraries, so the first stores don't read as more places to borrow.
                    if !card.freeGroups.isEmpty { groupTitle("Stores") }
                    rows(Array(card.shops.flatMap(\.links).prefix(Self.shortStores)))
                }
                allStoresToggle
                footnote
            } else {
                shops
            }
        }
    }

    // MARK: The free ebook

    private func freeEbook(_ ebook: GetACopy.FreeEbook) -> some View {
        VStack(spacing: 8) {
            Button {
                add(ebook)
            } label: {
                if adding {
                    HStack(spacing: 8) {
                        ProgressView().tint(Theme.primaryInk)
                        Text("Downloading…")
                    }
                } else {
                    Label("Add the free ebook", systemImage: "arrow.down.circle")
                }
            }
            .buttonStyle(.pillWide)
            .disabled(adding)
            .accessibilityHint("Downloads it from \(ebook.name) into your reader")
            Text(source(ebook))
                .font(.caption)
                .foregroundStyle(Theme.inkMuted)
                .tint(Theme.inkMuted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
        }
    }

    /// "From Project Gutenberg. It opens in the reader on this phone.", with the name linked.
    private func source(_ ebook: GetACopy.FreeEbook) -> AttributedString {
        var name = AttributedString(ebook.name)
        if let page = URL(string: ebook.pageUrl), page.scheme == "https" {
            name.link = page
            name.underlineStyle = .single
        }
        return AttributedString("From ") + name + AttributedString(". It opens in the reader on this \(DeviceName.casual).")
    }

    private func add(_ ebook: GetACopy.FreeEbook) {
        adding = true
        UsageStats.storeOpened(ebook.source)
        Task {
            do {
                try await addFreeEbook(ebook)
            } catch {
                self.error = ErrorText.reason(error)
            }
            adding = false
        }
    }

    // MARK: Stores

    /// "All 6 stores": swaps the first stores for the whole list, in its groups.
    private var allStoresToggle: some View {
        Button {
            Motion.run { showsShops = true }
        } label: {
            HStack(spacing: 6) {
                Text("All \(card.shopCount) stores").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkFaint)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows every store")
    }

    private var shopsToggle: some View {
        Button {
            Motion.run { showsShops.toggle() }
        } label: {
            HStack(spacing: 6) {
                // At accessibility sizes the count goes under the words ("an-other editio-n").
                AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 6))) {
                    Text("Buy another edition").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                    Text("\(card.shopCount) stores").font(.subheadline).foregroundStyle(Theme.inkFaint)
                }
                if typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkFaint)
                    .rotationEffect(.degrees(showsShops ? 90 : 0))
            }
            .frame(minHeight: 40)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(showsShops ? "Expanded" : "Collapsed")
    }

    @ViewBuilder
    private var shops: some View {
        ForEach(card.shops) { group($0) }
        footnote
    }

    /// The note on buying (how a bought file gets into the app). Stays in view beside the links it covers.
    @ViewBuilder
    private var footnote: some View {
        if !card.purchaseFootnote.isEmpty {
            RowDivider()
            Text(card.purchaseFootnote)
                .font(.caption)
                .foregroundStyle(Theme.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func rows(_ links: [GetACopy.Link]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(links.enumerated()), id: \.element.id) { index, link in
                if index > 0 { RowDivider() }
                row(link)
            }
        }
    }

    private func groupTitle(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.8)
            .foregroundStyle(Theme.inkFaint)
            .accessibilityAddTraits(.isHeader)
    }

    private func group(_ group: GetACopy.Group) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            groupTitle(group.title)
            if let note = group.note { CopyNoteView(note: note) }
            rows(group.links)
        }
    }

    private func row(_ link: GetACopy.Link) -> some View {
        Button {
            if let url = link.destination {
                UsageStats.storeOpened(link.id)
                openURL(url)
            }
        } label: {
            StoreRowLabel(monogram: link.monogram, name: Text(link.name), detail: link.detail) {
                CopyTagView(label: link.tagLabel, tone: link.look)
            }
        }
        .buttonStyle(.plain)
        .disabled(link.destination == nil)
        .accessibilityLabel("\(link.name). \(link.detail). \(link.tagLabel).")
        .accessibilityHint("Opens its app or your browser")
        .accessibilityAddTraits(.isLink)
    }
}

private extension GetACopy.Tone {
    var ink: Color {
        switch self {
        case .good: Theme.success
        case .warn: Theme.accent
        case .plain: Theme.inkMuted
        }
    }

    var wash: Color {
        switch self {
        case .good: Theme.successSoft
        case .warn: Theme.accentSoft
        case .plain: Theme.surfaceSunken
        }
    }
}

/// A tinted line of advice: green when a copy will work here, amber when it might not,
/// grey for a plain fact.
private struct CopyNoteView: View {
    let note: GetACopy.Note

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .fill(note.look.ink)
                .frame(width: 8, height: 8)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] + 3 }
                .accessibilityHidden(true)
            (Text(note.lead.map { "\($0) " } ?? "").fontWeight(.semibold) + Text(note.text))
                .font(.footnote)
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(note.look.wash)
        )
    }
}

/// "Free", "DRM-free", "Usually DRM-free", "Check store" or "Has DRM".
private struct CopyTagView: View {
    let label: String
    let tone: GetACopy.Tone

    var body: some View {
        Text(label)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(tone.ink)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(Capsule().fill(tone.wash))
    }
}

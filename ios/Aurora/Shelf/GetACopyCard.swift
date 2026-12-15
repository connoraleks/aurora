import SwiftUI

/// "Get a copy" on the book page: a free public-domain ebook when there is one, then stores
/// that sell ebooks and audiobooks without DRM, with what we know about each, then Kindle,
/// Audible and Apple Books, marked as locked to their own apps. The same card
/// as the website's (src/app/(app)/books/[bookId]/get-a-copy.tsx); the page passes in only
/// what this phone may show (`GetACopy.shown`).
struct GetACopyCard: View {
    let card: GetACopy
    /// Downloads the free ebook into the reader's library and ties it to this book.
    let addFreeEbook: (GetACopy.FreeEbook) async throws -> Void

    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var adding = false
    @State private var showsShops = false
    @State private var error: String?

    var body: some View {
        BookPageCard(title: "Get a copy") {
            if !card.foldPurchases, card.shopCount > 0 {
                Text("Opens the store's site").font(.caption).foregroundStyle(Theme.inkFaint)
            }
        } content: {
            if let note = card.note { CopyNoteView(note: note) }
            if let ebook = card.freeEbook { freeEbook(ebook) }
            ForEach(card.freeGroups) { group($0) }
            if card.shopCount > 0 {
                if card.foldPurchases {
                    RowDivider()
                    shopsToggle
                    if showsShops { shops }
                } else {
                    shops
                }
            }
        }
        .errorAlert($error)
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

    /// "From Standard Ebooks. It opens in the reader on this phone.", with the name linked.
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
                self.error = error.localizedDescription
            }
            adding = false
        }
    }

    // MARK: Stores

    private var shopsToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) { showsShops.toggle() }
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
        if !card.purchaseFootnote.isEmpty {
            RowDivider()
            Text(card.purchaseFootnote)
                .font(.caption)
                .foregroundStyle(Theme.inkFaint)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func group(_ group: GetACopy.Group) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(group.title.uppercased())
                .font(.caption.weight(.semibold))
                .tracking(0.8)
                .foregroundStyle(Theme.inkFaint)
                .accessibilityAddTraits(.isHeader)
            if let note = group.note { CopyNoteView(note: note) }
            VStack(spacing: 0) {
                ForEach(Array(group.links.enumerated()), id: \.element.id) { index, link in
                    if index > 0 { RowDivider() }
                    row(link)
                }
            }
        }
    }

    private func row(_ link: GetACopy.Link) -> some View {
        Button {
            if let url = link.destination {
                UsageStats.storeOpened(link.id)
                openURL(url)
            }
        } label: {
            let ax = typeSize.isAccessibilitySize
            HStack(alignment: ax ? .top : .center, spacing: 12) {
                Text(link.monogram)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Theme.ink)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.surfaceSunken))
                    .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Theme.line))
                VStack(alignment: .leading, spacing: 2) {
                    Text(link.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    Text(link.detail)
                        .font(.caption)
                        .foregroundStyle(Theme.inkMuted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    // At accessibility sizes the tag goes under the words, which get the width.
                    if ax { CopyTagView(label: link.tagLabel, tone: link.look).padding(.top, 4) }
                }
                Spacer(minLength: 4)
                if !ax { CopyTagView(label: link.tagLabel, tone: link.look) }
                Image(systemName: "arrow.up.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.inkFaint)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(link.destination == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(link.name). \(link.detail). \(link.tagLabel).")
        .accessibilityHint("Opens in your browser")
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
        case .good: Theme.success.opacity(0.14)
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

import SwiftUI

/// "Let anyone open my page": the same switch on the library card and in Settings → Privacy,
/// with what it does under its name. Saved as it's flipped; while your reading is set to "Only
/// me" it says the page stays closed instead.
struct PublicPageToggle: View {
    let api: AuroraAPI
    @Binding var isOn: Bool
    let shelfVisibility: String
    @State private var failed = false

    private var closed: Bool { shelfVisibility == "only_me" }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle(PublicPage.switchLabel, isOn: Binding(get: { isOn && !closed }, set: { save($0) }))
                .tint(Theme.accent)
                .frame(minHeight: 44)
                .disabled(closed)
                .accessibilityHint(PublicPage.hint(shelfVisibility: shelfVisibility))
            Text(PublicPage.hint(shelfVisibility: shelfVisibility))
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            if failed {
                Text("Couldn't save that. Check your connection and try again.")
                    .font(.footnote)
                    .foregroundStyle(Theme.danger)
            }
        }
    }

    private func save(_ on: Bool) {
        isOn = on
        failed = false
        Task {
            do {
                try await api.savePublicPage(on)
            } catch {
                // Still the old choice on the account: show that, not one that didn't save.
                if isOn == on { isOn = !on }
                failed = true
            }
        }
    }
}

/// The books on a reader's public page: what they're reading, their Top 8 and their latest
/// ones. In the app it stands in for the bookcase of someone whose library isn't shared with
/// you, so you see what a visitor without an account sees.
struct PublicPageBooks: View {
    let page: PublicPage
    let firstName: String
    let theme: PageTheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if page.isEmpty {
                Text("\(firstName) hasn't added any books yet.")
                    .font(.footnote).foregroundStyle(Theme.inkMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel()
            }
            if !page.reading.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    PageSectionTitle(text: "Reading now", theme: theme)
                    ForEach(page.reading) { readingRow($0) }
                }
            }
            if !page.topBooks.isEmpty {
                TopEightView(books: page.topBooks, isMe: false, firstName: firstName, theme: theme)
            }
            if !page.finished.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    PageSectionTitle(text: page.finishedHeading, theme: theme)
                    CoverGridLayout.eight {
                        ForEach(page.finished) { finishedBook($0) }
                    }
                }
            }
        }
    }

    private func readingRow(_ item: PublicPage.ReadingBook) -> some View {
        let large = typeSize.isAccessibilitySize
        return BookPageLink(bookId: item.book.id) {
            AnyLayout(large ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))) {
                // The text beside it says the same.
                cover(item.book, width: 56).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.book.title).pageHeading(18).foregroundStyle(Theme.ink).lineLimit(large ? nil : 2)
                    if let author = item.book.authors.first {
                        Text(author).font(.subheadline).foregroundStyle(Theme.inkMuted).lineLimit(large ? nil : 1)
                    }
                    HStack(spacing: 10) {
                        AuroraProgressBar(fraction: Double(item.percent) / 100)
                        Text("\(item.percent)%").font(.footnote.monospacedDigit()).foregroundStyle(Theme.inkMuted)
                            .accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .glassPanel(padding: 14)
            .accessibilityElement(children: .combine)
        }
    }

    private func finishedBook(_ item: PublicPage.FinishedBook) -> some View {
        VStack(spacing: 6) {
            BookPageLink(bookId: item.id, fromCover: true) { cover(item.book) }
                .accessibilityLabel(item.book.title)
            if let rating = item.rating { Stars(rating: rating, size: 10) }
        }
    }

    private func cover(_ book: SpaceBook, width: CGFloat? = nil) -> some View {
        BookCoverView(title: book.title, author: book.authors.first, url: book.coverUrl.flatMap(URL.init(string:)), width: width)
    }
}

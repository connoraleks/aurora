import SwiftUI

/// Anything that stands for a book on a club screen (a list row, a "Discussing …" line) and
/// opens its book page. The website links the same things to /books/<id>.
struct BookPageLink<Label: View>: View {
    let bookId: UUID
    @ViewBuilder var label: () -> Label

    var body: some View {
        NavigationLink(value: BookRoute(bookId: bookId)) {
            label().contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the book's page")
    }
}

/// A book's cover beside its `BookTitleLink`: the same tap, and held, the book menu (as on
/// every cover in the app). VoiceOver skips it, because the title next to it already says the
/// book and opens the page.
struct BookCoverLink: View {
    let bookId: UUID
    let book: BookSummary
    let width: CGFloat

    var body: some View {
        BookPageLink(bookId: bookId) {
            BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: width)
        }
        .bookMenu(bookId: bookId, title: book.title, author: book.authors.first, coverURL: book.coverURL)
        .accessibilityHidden(true)
    }
}

/// A book's name as a heading that opens its page. The chevron follows the last word, so it
/// reads as something to tap.
struct BookTitleLink: View {
    let bookId: UUID
    let title: String
    let size: CGFloat

    var body: some View {
        BookPageLink(bookId: bookId) {
            (Text(title).foregroundStyle(Theme.ink)
                // The no-break space keeps the chevron on the last word's line.
                + Text("\u{00A0}")
                + Text(Image(systemName: "chevron.right")).font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkFaint))
                .font(Theme.display(size))
                .lineLimit(3)
                .multilineTextAlignment(.leading)
        }
        .accessibilityLabel(title)
    }
}

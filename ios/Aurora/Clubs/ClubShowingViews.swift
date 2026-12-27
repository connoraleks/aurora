import SwiftUI

/// "Share" in the header of a club's open round or its Up next: a picture, and a link that shows
/// the books and lets someone join. The screen holds the sheet, so unfolding the phone while it's
/// open doesn't close it.
struct ClubShareButton: View {
    let busy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(ClubShowing.Share.button, systemImage: "square.and.arrow.up")
        }
        .buttonStyle(.smallPill)
        .disabled(busy)
    }
}

/// What a shared link shows before you join: what the club is choosing or has up next, and each
/// book, a tap from its page. No member is named, and no vote is shown.
struct ClubShowingCard: View {
    let clubName: String
    let showing: ClubShowing

    var body: some View {
        SectionCard(title: showing.heading(clubName: clubName), subtitle: showing.line) {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(showing.books) { shown in
                    row(shown)
                    if shown.id != showing.books.last?.id { RowDivider() }
                }
                if let rest = showing.rest {
                    Text(rest).font(.footnote).foregroundStyle(Theme.inkMuted)
                }
            }
        }
    }

    private func row(_ shown: ClubShowing.ShownBook) -> some View {
        let book = shown.book
        return BookPageLink(bookId: book.id, fromCover: true) {
            HStack(spacing: 12) {
                BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    if !book.authors.isEmpty {
                        Text(book.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted)
                    }
                    if !shown.facts.isEmpty { Text(shown.facts).font(.caption).foregroundStyle(Theme.inkFaint) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
        }
        .bookMenu(bookId: book.id, title: book.title, author: book.authors.first, coverURL: book.coverURL)
    }
}

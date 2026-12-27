import SwiftUI

/// One book the club wants: its cover, title and author, and the faces and names of who wants
/// it. On Club wishlists and on Next book vote, with what each adds beside it (the website's
/// src/components/wished-book.tsx).
struct WishedBookRow: View {
    let book: WishlistOverlap
    let club: AuroraAPI.ClubDetail?
    /// How many lists are in, for "2 of 3".
    let lists: Int

    var body: some View {
        NavigationLink(value: BookRoute(bookId: book.bookId)) {
            WishedBookLabel(book: book, club: club, lists: lists)
        }
        .zoomsFromCover(of: book.bookId)
        .bookMenu(bookId: book.bookId, title: book.title, author: book.authors.first, coverURL: book.coverURL)
    }
}

/// What the row shows, on its own where it can't open the book's page ("Nominate a book").
struct WishedBookLabel: View {
    let book: WishlistOverlap
    let club: AuroraAPI.ClubDetail?
    let lists: Int

    var body: some View {
        HStack(spacing: 12) {
            BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: 40)
            VStack(alignment: .leading, spacing: 4) {
                Text(book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                    .lineLimit(2).multilineTextAlignment(.leading)
                Text(book.authors.joined(separator: ", ")).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(1)
                HStack(spacing: 6) {
                    HStack(spacing: -6) {
                        ForEach(book.wantedBy.prefix(5), id: \.self) { id in
                            MiniAvatar(url: avatar(of: id), name: name(of: id), size: 20)
                        }
                    }
                    whoWants
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
    }

    /// "3 of 3 · Sam, Priya": first names, so every row reads the same, and only the count where
    /// they would be cut off (the faces beside it say who). VoiceOver reads the full names.
    private var whoWants: some View {
        let count = "\(book.wantedCount) of \(lists)"
        let names = book.wantedBy.map(name(of:))
        let short = names.map(Words.firstName).joined(separator: ", ")
        return ViewThatFits(in: .horizontal) {
            Text("\(count) · \(short)")
            Text(count)
        }
        .font(.caption2).foregroundStyle(Theme.inkFaint).lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) · \(names.joined(separator: ", "))")
    }

    private func name(of id: UUID) -> String { club?.name(of: id) ?? "Member" }
    private func avatar(of id: UUID) -> String? { club?.members.first { $0.userId == id }?.profile?.avatarUrl }
}

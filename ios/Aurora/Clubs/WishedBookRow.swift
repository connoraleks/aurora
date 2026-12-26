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
        .zoomsFromCover(of: book.bookId)
        .bookMenu(bookId: book.bookId, title: book.title, author: book.authors.first, coverURL: book.coverURL)
    }

    /// "3 of 3 · Sam Lee, Priya Shah": first names where that's too long, and only the count where
    /// even those would be cut off (the faces beside it say who).
    private var whoWants: some View {
        let count = "\(book.wantedCount) of \(lists)"
        let names = book.wantedBy.map(name(of:))
        let full = "\(count) · \(names.joined(separator: ", "))"
        let short = names.map { $0.split(separator: " ").first.map(String.init) ?? $0 }.joined(separator: ", ")
        return ViewThatFits(in: .horizontal) {
            Text(full)
            Text("\(count) · \(short)")
            Text(count)
        }
        .font(.caption2).foregroundStyle(Theme.inkFaint).lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(full)
    }

    private func name(of id: UUID) -> String { club?.name(of: id) ?? "Member" }
    private func avatar(of id: UUID) -> String? { club?.members.first { $0.userId == id }?.profile?.avatarUrl }
}

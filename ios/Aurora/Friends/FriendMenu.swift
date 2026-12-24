import SwiftUI

extension View {
    /// Holding a friend, wherever they show with what they're reading (Reading now on Home, the
    /// Friends bar and list): their profile, a message, that book, their guestbook. The website's is
    /// `FriendMenu` (src/components/friend-menu.tsx). `corner` and `margin` as in `heldMenu`.
    func friendMenu(_ person: Person, bookId: UUID?, corner: CGFloat = 14, margin: CGFloat = 8) -> some View {
        heldMenu(corner: corner, margin: margin) { FriendMenuItems(person: person, bookId: bookId) }
    }

    /// The same menu, lifting `preview` instead of the view itself.
    func friendMenu(_ person: Person, bookId: UUID?, @ViewBuilder preview: @escaping () -> some View) -> some View {
        contentShape(Rectangle())
            .contextMenu { FriendMenuItems(person: person, bookId: bookId) } preview: { preview() }
    }
}

private struct FriendMenuItems: View {
    let person: Person
    /// The book they're on, or were on last.
    let bookId: UUID?

    var body: some View {
        NavigationLink(value: PersonRoute(username: person.username)) {
            Label("View profile", systemImage: "person.crop.circle")
        }
        NavigationLink(value: ChatRoute.friend(person.username)) {
            Label("Message", systemImage: "bubble.left")
        }
        if let bookId {
            NavigationLink(value: BookRoute(bookId: bookId)) {
                Label("View book", systemImage: "book.closed")
            }
        }
        NavigationLink(value: PersonRoute(username: person.username, section: .guestbook)) {
            Label("Sign guestbook", systemImage: "signature")
        }
    }
}

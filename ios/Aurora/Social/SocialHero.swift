import SwiftUI

/// The top of a Social half, in the shape of a book page's header (BookPageHero): covers of
/// what friends or your clubs are reading fanned on the left, a serif title, a line of
/// numbers, a sentence, and your friends' photos. Same as SocialHero on the website
/// (src/components/social-hero.tsx).
struct SocialHero: View {
    let title: String
    var meta: String?
    var description: String?
    var books: [BookSummary]
    var people: [Person] = []

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes the covers go above, so the words keep the whole width.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 14))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 18))
        layout {
            if !books.isEmpty { CoverFan(books: Array(books.prefix(3))) }
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(Theme.display(30))
                    .foregroundStyle(Theme.ink)
                    .accessibilityAddTraits(.isHeader)
                if let meta, !meta.isEmpty {
                    Text(meta).font(.subheadline).foregroundStyle(Theme.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let description {
                    Text(description).font(.subheadline).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !people.isEmpty { avatars.padding(.top, 2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var avatars: some View {
        HStack(spacing: -7) {
            ForEach(people.prefix(6)) { person in
                NavigationLink(value: PersonRoute(username: person.username)) {
                    SmallAvatar(url: person.avatarUrl, name: person.displayName, size: 32)
                        .overlay(Circle().stroke(Theme.bg, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(person.displayName)
            }
            if people.count > 6 {
                Text("+\(people.count - 6)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.inkMuted)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(Theme.surfaceSunken))
                    .background(Circle().fill(Theme.bg))
                    .overlay(Circle().stroke(Theme.bg, lineWidth: 2))
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Your friends")
    }
}

/// Up to three covers, the front one where a book's page has its cover.
private struct CoverFan: View {
    let books: [BookSummary]
    private let width: CGFloat = 84

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(books.enumerated().reversed()), id: \.element.id) { index, book in
                BookCoverView(title: book.title, author: book.authors.first, url: book.coverURL, width: width)
                    .rotationEffect(.degrees(index == 0 ? -2 : Double(index) * 5))
                    .offset(x: CGFloat(index) * 14, y: CGFloat(index) * 6)
                    .opacity(index == 0 ? 1 : index == 1 ? 0.9 : 0.75)
                    .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
            }
        }
        .padding(.trailing, CGFloat(books.count - 1) * 14)
        .padding(.bottom, CGFloat(books.count - 1) * 6)
        .accessibilityHidden(true)
    }
}

extension Array where Element == BookSummary {
    /// Each book once, in order, for the hero's covers and the backdrop.
    func distinctBooks(limit: Int = 6) -> [BookSummary] {
        var seen = Set<UUID>()
        var out: [BookSummary] = []
        for book in self where seen.insert(book.id).inserted {
            out.append(book)
            if out.count == limit { break }
        }
        return out
    }
}

extension View {
    /// The app backdrop tinted by a cover, as on a book's page: loads the art for `url`
    /// and keeps the last one while the next loads. `shelf` is the books that glow along the
    /// bottom in "Cover glow" (up to six; empty and the cover glows there itself).
    /// `yours`: only your own current books, so a "Book cover" theme takes their place (AmbientBackground).
    func coverBackdrop(_ url: URL?, shelf: [URL] = [], ignoresAppTheme: Bool = false, yours: Bool = false) -> some View {
        modifier(CoverBackdropModifier(url: url, shelf: Array(shelf.prefix(6)), ignoresAppTheme: ignoresAppTheme, yours: yours))
    }
}

private struct CoverBackdropModifier: ViewModifier {
    let url: URL?
    var shelf: [URL] = []
    var ignoresAppTheme = false
    var yours = false
    @State private var image: UIImage?
    @State private var shelfImages: [UIImage] = []

    func body(content: Content) -> some View {
        content
            .ambientBackground(cover: image, shelf: shelfImages, ignoresAppTheme: ignoresAppTheme, yours: yours)
            .task(id: url) {
                guard let url else { return }
                if let loaded = await CoverLoader.image(for: url) { image = loaded }
            }
            .task(id: shelf) {
                var loaded: [UIImage] = []
                for url in shelf {
                    if let art = await CoverLoader.image(for: url) { loaded.append(art) }
                }
                withAnimation { shelfImages = loaded }
            }
    }
}

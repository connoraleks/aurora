import SwiftUI

/// The author line on a book's page: each name opens that author's page (underlined like the
/// page's other links).
struct AuthorLinks: View {
    let authors: [String]

    var body: some View {
        FlowLayout(spacing: 4) {
            ForEach(Array(authors.enumerated()), id: \.offset) { i, name in
                NavigationLink(value: AuthorRoute(name: name)) {
                    (Text(name).underline() + Text(i < authors.count - 1 ? "," : ""))
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(minHeight: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(name)
                .accessibilityHint("Opens this author's books")
            }
        }
    }
}

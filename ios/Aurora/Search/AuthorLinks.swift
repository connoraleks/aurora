import SwiftUI

/// The author line on a book's page, a club's current book and its discussion: each name opens
/// that author's page (underlined like the page's other links).
struct AuthorLinks: View {
    let authors: [String]
    var font = Font.subheadline
    /// Plain words after the names, like "Finish by Jan 4".
    var trailing: String?

    var body: some View {
        NameFlow(spacing: 4) {
            ForEach(Array(authors.enumerated()), id: \.offset) { i, name in
                NavigationLink(value: AuthorRoute(name: name)) {
                    (Text(name).underline() + Text(i < authors.count - 1 ? "," : ""))
                        .font(font)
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
            if let trailing {
                Text(authors.isEmpty ? trailing : "· \(trailing)")
                    .font(font)
                    .foregroundStyle(Theme.inkMuted)
                    .frame(minHeight: 28)
                    .accessibilityLabel(trailing)
            }
        }
    }
}

/// Names side by side, wrapping to the next line. Unlike `FlowLayout`, a name wider than the
/// whole line (an organisation, or large text on a club's narrow card) wraps inside it.
private struct NameFlow: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = frames(in: width, subviews)
        return CGSize(width: width.isFinite ? width : frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, frames(in: bounds.width, subviews)) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(width: frame.width, height: nil))
        }
    }

    private func frames(in width: CGFloat, _ subviews: Subviews) -> [CGRect] {
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0
        return subviews.map { view in
            var size = view.sizeThatFits(.unspecified)
            if size.width > width { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if x + size.width > width, x > 0 {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            defer {
                x += size.width + spacing
                rowHeight = max(rowHeight, size.height)
            }
            return CGRect(origin: CGPoint(x: x, y: y), size: size)
        }
    }
}

import SwiftUI

/// A long panel cut to its first `height` points, with a button under it that opens the rest.
/// A profile's bookcase uses it when other panels follow, so quotes and the guestbook aren't
/// screens further down (the website does the same: src/components/folded-bookcase.tsx).
///
/// While folded the content sits in a scroll view that can't scroll: that clips what's drawn
/// and what can be tapped to the same edge, which a plain `clipped()` doesn't. A panel that
/// already fits (or nearly: within most of another row) is shown whole, with no button.
struct FoldedPanel<Content: View>: View {
    let height: CGFloat
    /// The button's words, such as "See all 14 books".
    let label: String
    @Binding var isOpen: Bool
    @ViewBuilder var content: Content
    /// The content's own height, measured once it's laid out.
    @State private var fullHeight: CGFloat = 0

    private var folds: Bool { fullHeight > height + 160 }

    var body: some View {
        if isOpen {
            content
        } else {
            VStack(spacing: 14) {
                ScrollView {
                    content
                        .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { fullHeight = $0 }
                        // Room for the covers' shadows at the sides, which the scroll view would cut.
                        .padding(.horizontal, 12)
                }
                .scrollDisabled(true)
                .scrollIndicators(.hidden)
                .frame(height: folds || fullHeight == 0 ? height : fullHeight)
                .mask {
                    // The last rows fade out, so the cut reads as "more below".
                    LinearGradient(stops: [
                        .init(color: .black, location: 0),
                        .init(color: .black, location: folds ? 0.84 : 1),
                        .init(color: folds ? .clear : .black, location: 1),
                    ], startPoint: .top, endPoint: .bottom)
                }
                // After the mask: a mask is only as wide as what it's put on, and before it
                // the ends of a shelf's board were cut off.
                .padding(.horizontal, -12)
                if folds {
                    Button(label) { withAnimation { isOpen = true } }
                        .buttonStyle(.smallPill)
                }
            }
        }
    }
}

import SwiftUI

// The parts of the Bookcase look step (Customize your page) that the Make it yours walkthrough
// shows too, and the shelf styles in the Library's options.

/// A titled group of choices in one row of a form or on a card.
struct ChoiceGroup<Content: View>: View {
    let title: String
    var detail: String?
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title).font(.subheadline.weight(.medium)).foregroundStyle(Theme.ink)
                if let detail { Text(detail).font(.subheadline).foregroundStyle(Theme.inkMuted) }
            }
            content
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
    }
}

/// One choice: at least 44 points each way, outlined, with a heavier outline when picked.
struct OutlinedChoice<Content: View>: View {
    let label: String
    let selected: Bool
    let action: () -> Void
    @ViewBuilder let content: Content

    var body: some View {
        Button(action: action) {
            content
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 12).stroke(selected ? Theme.ink : Theme.line, lineWidth: selected ? 2 : 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Which boards your books stand on.
struct ShelfStyleChoices: View {
    @Binding var look: ShelfLook

    var body: some View {
        // Three across and then two: beside a form's margins five would squeeze the names on a phone.
        ChoiceGroup(title: "Shelf style") { ShelfStyleTiles(style: $look.shelf, across: 3) }
    }
}

/// The boards your books can stand on, each drawn with a few books on it. The website's are in
/// src/components/shelf-style-tiles.tsx.
struct ShelfStyleTiles: View {
    @Binding var style: ShelfLook.Style
    /// The ones on offer: a club's room always has a shelf.
    var styles: [ShelfLook.Style] = ShelfLook.Style.allCases
    let across: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Larger text needs the room for the names.
        let columns = typeSize > .xLarge ? min(across, 3) : across
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(styles) { choice in
                OutlinedChoice(label: choice.label, selected: style == choice, action: { style = choice }) {
                    VStack(spacing: 6) {
                        ShelfSample(style: choice) { ShelfSpines() }.padding(.horizontal, across > 3 ? 0 : 8)
                        Text(choice.label).font(.caption).lineLimit(1).minimumScaleFactor(0.8)
                            .foregroundStyle(style == choice ? Theme.ink : Theme.inkMuted)
                    }
                    .padding(.top, 4)
                }
            }
        }
    }
}

extension ShelfLabel {
    /// What the big sample shelf's label says when that edge is picked: what goes there, as it
    /// stands for every book on it. Nil on a thin edge.
    static func sample(_ look: ShelfLook) -> ShelfLabel? {
        look.edge == .labels ? .book(title: "Book title", author: nil, status: "finished", percent: 100, rating: 9) : nil
    }
}

/// The front of each shelf: labels set into a tall board, or a thin board with the stars or the name under it.
/// Only offered with a shelf style.
struct ShelfEdgeChoices: View {
    @Binding var look: ShelfLook
    @Environment(\.dynamicTypeSize) private var typeSize
    private static let rating = 9

    var body: some View {
        // The largest text needs a choice's whole width, or its words break in the middle.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
        ChoiceGroup(title: "Shelf edge") {
            layout {
                ForEach(ShelfLook.Edge.allCases) { edge in
                    OutlinedChoice(label: edge.label, selected: look.edge == edge, action: { look.edge = edge }) {
                        VStack(spacing: 6) {
                            VStack(alignment: .leading, spacing: 8) {
                                ShelfSample(style: look.shelf, label: edge == .labels ? .book(title: "Dune", author: nil, status: "finished", percent: 100, rating: Self.rating) : nil) {
                                    ShelfSpines().frame(maxWidth: .infinity)
                                }
                                switch edge {
                                case .labels: EmptyView()
                                case .thin: Stars(rating: Self.rating, size: 10).padding(.leading, 6)
                                case .names: ThinName(title: "Dune").padding(.leading, 6)
                                }
                            }
                            .frame(maxWidth: 140)
                            .accessibilityHidden(true)
                            Spacer(minLength: 0)
                            Text(edge.label).font(.caption).multilineTextAlignment(.center).foregroundStyle(look.edge == edge ? Theme.ink : Theme.inkMuted)
                        }
                        .padding(.top, 4)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Text("Labels put each book’s title and stars on the shelf. Thin shelves show one thing below every book: its rating, with progress for what you’re reading, or its name.")
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// What's behind the shelves: only offered with a shelf style, since a back needs a board to end on.
struct ShelfBackChoices: View {
    @Binding var look: ShelfLook

    var body: some View {
        ChoiceGroup(title: "Shelf back") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 2), spacing: 8) {
                ForEach(ShelfLook.Back.allCases) { back in
                    OutlinedChoice(label: back.label, selected: look.back == back, action: { look.back = back }) {
                        VStack(spacing: 6) {
                            ShelfSample(style: look.shelf, back: back) {
                                ShelfSpines()
                                KeepsakeView(keepsake: .hourglass, decorative: true).frame(width: 22, height: 33)
                            }
                            .padding(.horizontal, 8)
                            Text(back.label).font(.caption).foregroundStyle(look.back == back ? Theme.ink : Theme.inkMuted)
                        }
                        .padding(.top, 4)
                    }
                }
            }
            Text("What's behind your books and keepsakes, so pale ones stand out. Blur follows your background color, and Color your cards.")
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

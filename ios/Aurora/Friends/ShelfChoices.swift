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
    let across: Int
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // Larger text needs the room for the names.
        let columns = typeSize > .xLarge ? min(across, 3) : across
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(ShelfLook.Style.allCases) { choice in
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

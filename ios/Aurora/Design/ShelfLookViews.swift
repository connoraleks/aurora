import SwiftUI

// Shelf look and keepsakes, drawn: the boards under the rows of a cover grid, and the small
// objects standing among the books. The website draws the same things
// (src/components/shelf-look.tsx and the shelf rules in globals.css).

extension ShelfLook.Tint {
    var color: Color { Color(UIColor(hex: hex)).opacity(opacity) }
}

/// One keepsake, drawn standing on the bottom edge of its space and centered in it. It fits
/// the width it's given (a 48 by 72 box) and is never taller than the space.
struct KeepsakeView: View {
    let keepsake: Keepsake
    /// True when something beside it already names it.
    var decorative = false

    var body: some View {
        Canvas { context, size in
            let boxWidth = CGFloat(KeepsakeArt.boxWidth), boxHeight = CGFloat(KeepsakeArt.boxHeight)
            let scale = min(size.width / boxWidth, size.height / boxHeight)
            // Stand on the bottom edge, centered.
            let move = CGAffineTransform(translationX: (size.width - boxWidth * scale) / 2, y: size.height - boxHeight * scale)
                .scaledBy(x: scale, y: scale)
            for layer in keepsake.art {
                let path = Self.path(layer.d).applying(move)
                if let stroke = layer.stroke {
                    context.stroke(path, with: .color(Color(UIColor(hex: stroke))),
                                   style: StrokeStyle(lineWidth: CGFloat(layer.width ?? 1) * scale, lineCap: .round, lineJoin: .round))
                } else if let fill = layer.fill {
                    context.fill(path, with: .color(Color(UIColor(hex: fill)).opacity(layer.opacity ?? 1)))
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel(keepsake.label)
        .accessibilityAddTraits(.isImage)
        .accessibilityHidden(decorative)
    }

    /// A layer's path in the drawing's own 48 by 72 box.
    static func path(_ d: String) -> Path {
        var path = Path()
        for step in BookplateRules.steps(d) {
            switch step {
            case .move(let p): path.move(to: p)
            case .line(let p): path.addLine(to: p)
            case .curve(let to, let c1, let c2): path.addCurve(to: to, control1: c1, control2: c2)
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}

/// A board: the lit line along its top, its front face, the dark edge under it and a soft
/// shadow. As wide as the space it's given, `ShelfLook.boardHeight` tall.
struct ShelfBoard: View {
    let material: ShelfLook.Material
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(LinearGradient(colors: [material.faceFrom.color, material.faceTo.color], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) { Rectangle().fill(material.top.color).frame(height: ShelfLook.boardTop) }
            .overlay(alignment: .bottom) { Rectangle().fill(material.edge.color).frame(height: 1) }
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            .frame(height: ShelfLook.boardHeight)
            .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.22), radius: 5, y: 5)
            .accessibilityHidden(true)
    }
}

/// A short run of shelf for the editor: whatever stands on it, with the board under it (no
/// board for the plain look).
struct ShelfSample<Content: View>: View {
    let style: ShelfLook.Style
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 3) { content }
            if let material = style.material {
                ShelfBoard(material: material)
            } else {
                Color.clear.frame(height: ShelfLook.boardHeight)
            }
        }
    }
}

/// Three book spines, to show a board with something on it.
struct ShelfSpines: View {
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.inkMuted).frame(width: 9, height: 32)
            RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 11, height: 40)
            RoundedRectangle(cornerRadius: 2).fill(Theme.inkFaint).frame(width: 9, height: 28)
        }
        .accessibilityHidden(true)
    }
}

// MARK: In a cover grid

private struct ShelfGapKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

private struct CoverGridColumnsKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    /// Extra room under each cover of a grid that stands on boards, so the board fits between
    /// the cover and its progress bar or stars. 0 without boards.
    var shelfGap: CGFloat {
        get { self[ShelfGapKey.self] }
        set { self[ShelfGapKey.self] = newValue }
    }

    /// How many columns the cover grid around a tile has (0 until it has been measured).
    var coverGridColumns: Int {
        get { self[CoverGridColumnsKey.self] }
        set { self[CoverGridColumnsKey.self] = newValue }
    }
}

/// Where each tile of a cover grid sits, so the grid can draw a board under every row.
struct ShelfTileKey: PreferenceKey {
    struct Tile: Equatable {
        let bounds: Anchor<CGRect>
        /// The height of what stands in the tile, as a share of its width: 1.5 for a cover.
        let stand: CGFloat
    }

    static let defaultValue: [Tile] = []

    static func reduce(value: inout [Tile], nextValue: () -> [Tile]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    /// Marks a tile of a cover grid: what stands in it is `stand` times as tall as the tile is wide.
    func shelfTile(stand: CGFloat = 1.5) -> some View {
        anchorPreference(key: ShelfTileKey.self, value: .bounds) { [ShelfTileKey.Tile(bounds: $0, stand: stand)] }
    }
}

/// The boards under a cover grid: one per row, right under what stands there, running the
/// grid's whole width and a little past it.
struct ShelfBoards: View {
    let material: ShelfLook.Material
    let tiles: [ShelfTileKey.Tile]
    /// How far a board reaches past the grid on each side.
    var bleed: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            ForEach(Self.rows(tiles.map { tile in
                let rect = proxy[tile.bounds]
                return rect.minY + rect.width * tile.stand
            }), id: \.self) { y in
                ShelfBoard(material: material)
                    .frame(width: proxy.size.width + bleed * 2)
                    .offset(x: -bleed, y: y)
            }
        }
        .allowsHitTesting(false)
    }

    /// One board per row: the tiles' standing lines, to the nearest point, without repeats.
    static func rows(_ lines: [CGFloat]) -> [CGFloat] {
        Array(Set(lines.map { $0.rounded() })).sorted()
    }
}

/// A keepsake standing among the books of a cover grid. It takes a cover's space in a row
/// with covers, and a shorter one in a row of keepsakes alone (the section's last rows, when
/// a keepsake starts one): as tall as that row's tallest keepsake, so no cover's height is
/// left empty above it.
struct KeepsakeTile: View {
    let keepsake: Keepsake
    /// Its place among the section's tiles, and the place of the section's first keepsake.
    let index: Int
    let firstKeepsake: Int
    /// Every keepsake of the section, in order (this one among them).
    let all: [Keepsake]
    /// No boards: a soft shadow under it instead, like a cover's.
    var plain = false
    /// Tapped: see it up close (KeepsakeSheet). A gesture, not a Button, so the tile stays
    /// the grid's own child and the boards still find it.
    var onTap: (() -> Void)? = nil
    /// Your own bookcase: its sheet can move it, which VoiceOver says.
    var movable = false
    @Environment(\.shelfGap) private var gap
    @Environment(\.coverGridColumns) private var columns

    /// How tall its space is, as a share of its width.
    private var stand: CGFloat { CGFloat(ShelfLook.stand(index: index, firstKeepsake: firstKeepsake, keepsakes: all, columns: columns)) }

    var body: some View {
        Color.clear
            .aspectRatio(1 / stand, contentMode: .fit)
            .overlay {
                // The drawing is a little narrower than a cover and stands on the bottom edge.
                // Its box is as tall as a cover's, so in a short row its empty top reaches above the tile.
                GeometryReader { proxy in
                    let width = proxy.size.width * CGFloat(ShelfLook.keepsakeWidth)
                    ZStack(alignment: .bottom) {
                        if plain {
                            Ellipse().fill(.black.opacity(0.45)).frame(width: width * 0.8, height: 8).blur(radius: 5).offset(y: 3)
                        }
                        KeepsakeView(keepsake: keepsake, decorative: true).frame(width: width, height: width * 1.5)
                    }
                    .position(x: proxy.size.width / 2, y: proxy.size.height - width * 0.75)
                }
            }
            .padding(.bottom, gap)
            .contentShape(Rectangle())
            .keepsakeTap(keepsake, movable: movable, onTap: onTap)
            .shelfTile(stand: stand)
    }
}

extension View {
    /// A tap on a keepsake shows it up close, and VoiceOver says what it is. A gesture, not a
    /// Button, so a cover grid's tile stays the grid's own child. Nil: it only stands there.
    func keepsakeTap(_ keepsake: Keepsake, movable: Bool, onTap: (() -> Void)?) -> some View {
        onTapGesture { onTap?() }
            .accessibilityElement()
            .accessibilityLabel(keepsake.label)
            .accessibilityHint(onTap == nil ? "" : movable ? "Shows it up close, to move it or put it away" : "Shows it up close")
            .accessibilityAddTraits(onTap == nil ? .isImage : [.isImage, .isButton])
            .accessibilityAction { onTap?() }
    }
}

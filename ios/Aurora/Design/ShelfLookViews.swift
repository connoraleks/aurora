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
        Path(drawing: d)
    }
}

/// A board: the lit line along its top, its front face, the dark edge under it and a soft
/// shadow. As wide as the space it's given; taller where it carries labels (ShelfFace).
struct ShelfBoard: View {
    let material: ShelfLook.Material
    var height: CGFloat = ShelfLook.boardHeight
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        RoundedRectangle(cornerRadius: 2, style: .continuous)
            .fill(LinearGradient(colors: [material.faceFrom.color, material.faceTo.color], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .top) { Rectangle().fill(material.top.color).frame(height: ShelfLook.boardTop) }
            .overlay(alignment: .bottom) { Rectangle().fill(material.edge.color).frame(height: 1) }
            .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
            .frame(height: height)
            .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.22), radius: 5, y: 5)
            .accessibilityHidden(true)
    }
}

/// A short run of shelf for the editor: whatever stands on it, with the board under it (no
/// board for the plain look), a label set into that when given one, and the shelf's back behind
/// it, if it has one.
struct ShelfSample<Content: View>: View {
    let style: ShelfLook.Style
    var back: ShelfLook.Back = .plain
    var label: ShelfLabel?
    var labelAlignment: Alignment = .center
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .bottom, spacing: 3) { content }
                // One soft shade around all of it.
                .compositingGroup()
                .shelfShade()
                // With a back the sample is as wide as its board. The little room above what stands
                // there is kept without one too, so samples side by side line up.
                .frame(maxWidth: back == .plain || style == .plain ? nil : .infinity)
                .padding(.top, 6)
                .background { ShelfPanelHere() }
            if let material = style.material {
                if let label, let face = ShelfFace(style: style, edge: .labels, typeSize: typeSize) {
                    // About as wide as a cover, however wide the sample is.
                    ShelfEdgeLabel(label: label, face: face)
                        .frame(maxWidth: 128)
                        .padding(.horizontal, 6)
                        .frame(maxWidth: .infinity, alignment: labelAlignment)
                        .background { ShelfBoard(material: material, height: face.height) }
                } else {
                    ShelfBoard(material: material)
                }
            } else {
                Color.clear.frame(height: ShelfLook.boardHeight)
            }
        }
        .shelfBack(ShelfLook(shelf: style, back: back))
    }
}

/// Three book spines, to show a board with something on it.
struct ShelfSpines: View {
    @Environment(\.shelfBackPaint) private var back

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            // Light on a shelf's back, whatever the page's own text color is.
            RoundedRectangle(cornerRadius: 2).fill(back == nil ? Theme.inkMuted : ShelfBackPaint.ink(0.88)).frame(width: 9, height: 32)
            RoundedRectangle(cornerRadius: 2).fill(Theme.accent).frame(width: 11, height: 40)
            RoundedRectangle(cornerRadius: 2).fill(back == nil ? Theme.inkFaint : ShelfBackPaint.ink(0.6)).frame(width: 9, height: 28)
        }
        .accessibilityHidden(true)
    }
}

// MARK: The shelf back

/// What a shelf's back is drawn with (ShelfLook.Back): a soft shade around each thing on the shelf
/// (ShelfShade), or a panel behind the row in a deep shade of the page's color or in the shelf's
/// own wood (ShelfBackView). The website draws the same from `data-back` (the shelf back rules in
/// globals.css).
struct ShelfBackPaint: Equatable {
    enum Kind: Equatable { case haze, panel, planks }

    let kind: Kind
    /// Top to bottom. `from` also fills the empty place of a series book you don't have.
    let from: Color
    let to: Color
    /// What the soft shade is drawn in: over a theme's color a veil that lets the page's glow
    /// through, on the app's own page its own tone.
    let haze: Color

    /// How far a back rises above what stands on the shelf.
    var rise: CGFloat { kind == .haze ? 18 : 12 }
    /// The color of the soft shade (Blur), or nil when the back is a panel.
    var shade: Color? { kind == .haze ? haze : nil }
    /// Light text on any back, in either mode (the website's --shelf-back-ink).
    static let ink = Color(UIColor(hex: AppTheme.shelfBackInk))
    static func ink(_ strength: Double) -> Color { ink.opacity(strength) }

    /// Nil without a shelf style, or with no back. `theme` is the page's (nil: the app's own look).
    init?(_ look: ShelfLook, on theme: PageTheme?) {
        guard look.shelf != .plain, look.back != .plain else { return nil }
        if look.back == .wood, let wood = look.shelf.backWood {
            kind = .planks
            from = wood.from.color
            to = wood.to.color
            haze = from
        } else {
            // Blur follows the page's color and Color the cards'; the app's own look has one tone for both.
            let tone = (look.back == .color ? theme?.shelfColor : theme?.shelfBack)
                ?? (night: AppTheme.ownShelfBackNight, paper: AppTheme.ownShelfBackPaper)
            kind = look.back == .blur ? .haze : .panel
            from = Theme.dynamic(light: UIColor(hex: tone.paper), dark: UIColor(hex: tone.night))
            to = Theme.dynamic(light: UIColor(hex: AppTheme.mix(tone.paper, "#ffffff", 0.08)), dark: UIColor(hex: AppTheme.mix(tone.night, "#ffffff", 0.08)))
            haze = theme?.shelfHaze ?? from.opacity(AppTheme.shelfHazeShare)
        }
    }
}

private struct ShelfBackPaintKey: EnvironmentKey {
    static let defaultValue: ShelfBackPaint? = nil
}

extension EnvironmentValues {
    /// The back of the shelves this view stands on, or nil when they have none. Set by
    /// `shelfBack(_:)`; the rows draw it, and what stands on them reads it to stay readable.
    var shelfBackPaint: ShelfBackPaint? {
        get { self[ShelfBackPaintKey.self] }
        set { self[ShelfBackPaintKey.self] = newValue }
    }
}

private struct ShelfBacked: ViewModifier {
    let look: ShelfLook
    @Environment(\.pageTheme) private var pageTheme

    func body(content: Content) -> some View {
        // On a profile the back follows that page's theme; anywhere else your app's (read
        // here, in a body, so changing your theme redraws it).
        content.environment(\.shelfBackPaint, ShelfBackPaint(look, on: pageTheme ?? AppThemeStore.shared.theme))
    }
}

extension View {
    /// Gives the shelves inside (cover grids, rows of spines, samples) the back of this look.
    func shelfBack(_ look: ShelfLook) -> some View { modifier(ShelfBacked(look: look)) }
}

/// The Blur back: a soft shade around each thing that stands on the shelf, not a panel behind the
/// row. A panel ends somewhere, and over a colorful page any end shows as a hard edge, however it
/// fades (Connor, 2026-12-26). The shade is the thing's own outline, a little bigger and blurred,
/// so neighbors' shades run together along a full row, and an empty stretch of shelf shows the
/// page. Draw it behind the whole row or grid, so none falls on the book beside it. The website's
/// are the `--shade` rules in globals.css, with the same numbers.
enum ShelfShade {
    /// How far the shade reaches past a cover before it's blurred.
    static let spread: CGFloat = 8
    static let blur: CGFloat = 14
}

/// The shade behind the covers of a grid. Keepsakes cast their own (`shelfShade`).
private struct CoverShades: View {
    let covers: [CGRect]
    let color: Color

    var body: some View {
        ForEach(covers.indices, id: \.self) { i in
            let rect = covers[i].insetBy(dx: -ShelfShade.spread, dy: -ShelfShade.spread)
            RoundedRectangle(cornerRadius: 4 + ShelfShade.spread, style: .continuous)
                .fill(color)
                .frame(width: rect.width, height: rect.height)
                .blur(radius: ShelfShade.blur)
                .offset(x: rect.minX, y: rect.minY)
        }
    }
}

/// The shade behind one row of spines, from the size of each, left to right and 2 points apart (a
/// keepsake's height is 0: it casts its own). They stand shoulder to shoulder, so it's one outline,
/// raised a little instead of wider.
struct SpineShades: View {
    let spines: [CGSize]
    let color: Color

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(spines.indices, id: \.self) { i in
                Rectangle().fill(color).frame(width: spines[i].width, height: spines[i].height)
            }
        }
        .compositingGroup()
        .blur(radius: ShelfShade.blur)
        .offset(y: -ShelfShade.spread / 2)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A shade that follows a drawing's own outline. Twice, as thin parts cast little.
private struct DrawnShade: ViewModifier {
    @Environment(\.shelfBackPaint) private var paint

    func body(content: Content) -> some View {
        let color = paint?.shade ?? .clear
        content
            .shadow(color: color, radius: ShelfShade.spread / 2)
            .shadow(color: color, radius: ShelfShade.blur / 2)
    }
}

extension View {
    /// On a keepsake's drawing on a shelf, or all that stands on the editor's sample: its soft
    /// shade, when the shelf's back is Blur.
    func shelfShade() -> some View { modifier(DrawnShade()) }
}

/// A shelf's back behind one row, when it's a panel (Wood and Color). Give it the row's space: from
/// a little above what stands there (`ShelfBackPaint.rise`) down to the board.
struct ShelfBackView: View {
    let paint: ShelfBackPaint
    /// Under another row's board: the back goes on from there, with no top edge of its own.
    var joined = false

    var body: some View {
        let corner: CGFloat = joined ? 0 : 6
        let shape = UnevenRoundedRectangle(topLeadingRadius: corner, topTrailingRadius: corner, style: .continuous)
        let planks = paint.kind == .planks
        let side = Color.black.opacity(planks ? 0.34 : 0.26)
        return shape.fill(LinearGradient(colors: [paint.from, paint.to], startPoint: .top, endPoint: .bottom))
            .overlay {
                if planks {
                    // Planks: a seam every 58 points, and a little warm light where the books stand.
                    Canvas { context, size in
                        var x: CGFloat = 57
                        while x < size.width {
                            context.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.black.opacity(0.28)))
                            context.fill(Path(CGRect(x: x + 1, y: 0, width: 1, height: size.height)), with: .color(.white.opacity(0.04)))
                            x += 58
                        }
                    }
                    EllipticalGradient(colors: [Color(UIColor(hex: "#ffcd8c")).opacity(0.12), .clear], center: UnitPoint(x: 0.5, y: 0.7), endRadiusFraction: 0.75)
                }
            }
            // The shadow the shelf above and the sides cast on it.
            .overlay(alignment: .top) {
                LinearGradient(colors: [.black.opacity(planks ? 0.42 : 0.36), .clear], startPoint: .top, endPoint: .bottom).frame(height: 28)
            }
            .overlay(alignment: .leading) { LinearGradient(colors: [side, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 14) }
            .overlay(alignment: .trailing) { LinearGradient(colors: [.clear, side], startPoint: .leading, endPoint: .trailing).frame(width: 14) }
            .clipShape(shape)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// The panel of the shelves around it, filling the space it's given; nothing with Blur or no back.
private struct ShelfPanelHere: View {
    @Environment(\.shelfBackPaint) private var paint

    var body: some View {
        if let paint, paint.shade == nil { ShelfBackView(paint: paint) }
    }
}

// MARK: In a cover grid

/// The front of a board under a row of covers (ShelfLook.Edge). With labels: their colors, and how
/// tall both are at a text size. The labels end each tile of a cover grid, as tall as the board, so
/// the next row starts right under it and the rows make one bookcase. Thin: a slim board, with
/// stars and progress on the page under it, so rows stand apart.
struct ShelfFace: Equatable {
    let edge: ShelfLook.Edge
    let colors: ShelfLook.LabelColors
    let labelHeight: CGFloat
    /// Glass: what stands on the board is mirrored in it (`CoverReflection`).
    let mirrors: Bool

    /// The board above a label (its lit edge included) and below it.
    static let above: CGFloat = 7
    static let below: CGFloat = 5
    /// Labels and names grow with the text up to here; past it a cover's width holds no more than a few letters.
    static let largestType = DynamicTypeSize.accessibility1

    var height: CGFloat { edge == .labels ? Self.above + labelHeight + Self.below : ShelfLook.boardHeight }

    /// Between two rows of covers: only the room over the next row's covers under a board with
    /// labels, and enough for a back to clear the stars above it under a thin one.
    func rowSpacing(back: ShelfBackPaint?) -> CGFloat {
        switch edge {
        case .labels: back?.rise ?? 14
        case .thin, .names: back == nil ? 22 : 30
        }
    }

    /// Nil without a shelf style, which has no edge to put labels on.
    @MainActor
    init?(style: ShelfLook.Style, edge: ShelfLook.Edge, typeSize: DynamicTypeSize) {
        guard let colors = style.labelColors else { return nil }
        self.edge = edge
        self.colors = colors
        mirrors = style == .glass
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(min(typeSize, Self.largestType)))
        labelHeight = max(32, UIFontMetrics(forTextStyle: .caption2).scaledValue(for: 32, compatibleWith: traits).rounded())
    }
}

/// What stands under a tile on a thin edge with names: its name on the page, and a small count for
/// a stack.
struct ThinName: View {
    /// The book's number in its series, where the shelf shows them.
    var number: Double?
    let title: String
    var count: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // The largest text gets a second line, kept free under a short name too, so the row stays even.
        let large = typeSize.isAccessibilitySize
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            if let number { Text("#\(seriesNumber(number))").font(.caption).foregroundStyle(Theme.inkFaint).fixedSize() }
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(large ? 2 : 1, reservesSpace: large)
            Spacer(minLength: 0)
            if let count { Text("\(count)").font(.caption2).foregroundStyle(Theme.inkFaint).fixedSize() }
        }
        // Never wider than its cover, or its tile would grow and stand on a board of its own.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .dynamicTypeSize(...ShelfFace.largestType)
    }
}

/// A label on the shelf's edge, under what stands there: a name, then stars, how far you are, or
/// a few words. It takes the board's whole height (ShelfFace.height).
struct ShelfEdgeLabel: View {
    let label: ShelfLabel
    let face: ShelfFace

    var body: some View {
        let quiet = face.colors.quiet.color, star = face.colors.star.color
        let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
        VStack(alignment: .leading, spacing: 1) {
            Text(title).foregroundStyle(face.colors.ink.color).lineLimit(1)
            HStack(spacing: 4) {
                // Whoever has a lent or borrowed book, by their face.
                if let who = label.who {
                    AvatarImage(url: who.avatarUrl, name: who.displayName)
                        .frame(width: face.labelHeight * 0.42, height: face.labelHeight * 0.42)
                        .accessibilityHidden(true)
                }
                switch label.second {
                case .stars(let rating):
                    // As large as the words while they fit under the cover, else smaller.
                    let largest = 9 * face.labelHeight / 32
                    ViewThatFits(in: .horizontal) {
                        ForEach([largest] + [12, 9, 7].filter { $0 < largest }, id: \.self) { size in
                            Stars(rating: rating, size: size, on: star, off: quiet.opacity(0.7))
                        }
                    }
                    .layoutPriority(1)
                case .progress(let percent):
                    AuroraProgressBar(fraction: percent / 100, height: 4, fill: AnyShapeStyle(star), track: quiet.opacity(0.28))
                    Text(Percent.text(percent)).monospacedDigit().fixedSize()
                case .text(let words): Text(words).lineLimit(1)
                }
                if let end = label.end {
                    Spacer(minLength: 0)
                    Text(end).fixedSize()
                }
            }
            // One height for stars, bar and words, so the names along a shelf line up.
            .frame(height: face.labelHeight * 0.42)
            .foregroundStyle(quiet)
        }
        .font(.caption2)
        .padding(.horizontal, 6)
        // Never wider than its cover: a tile that grew would stand on a board of its own.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .frame(height: face.labelHeight)
        // Sunk into the wood: a shadow along its top edge and a little light on the one below.
        .background { shape.fill(face.colors.fill.color.shadow(.inner(color: .black.opacity(0.45), radius: 1.5, y: 1))) }
        .overlay { shape.stroke(LinearGradient(colors: [.clear, .white.opacity(0.14)], startPoint: .center, endPoint: .bottom), lineWidth: 1) }
        .padding(.top, ShelfFace.above)
        .padding(.bottom, ShelfFace.below)
        .dynamicTypeSize(...ShelfFace.largestType)
    }

    private var title: AttributedString {
        var name = AttributedString(label.title)
        name.font = .caption2.weight(.semibold)
        guard let number = label.number else { return name }
        var before = AttributedString("\(number) ")
        before.foregroundColor = face.colors.quiet.color
        return before + name
    }
}

private struct ShelfFaceKey: EnvironmentKey {
    static let defaultValue: ShelfFace? = nil
}

private struct CoverGridColumnsKey: EnvironmentKey {
    static let defaultValue = 0
}

extension EnvironmentValues {
    /// The board under each row of this cover grid. With labels its tiles end in one set into it;
    /// on a thin one, or without boards (nil), they end in a progress bar or stars on the page.
    var shelfFace: ShelfFace? {
        get { self[ShelfFaceKey.self] }
        set { self[ShelfFaceKey.self] = newValue }
    }

    /// How many columns the cover grid around a tile has (0 until it has been measured).
    var coverGridColumns: Int {
        get { self[CoverGridColumnsKey.self] }
        set { self[CoverGridColumnsKey.self] = newValue }
    }
}

// MARK: Reflections and glows

/// Whose cover to draw again: in the board under a book, or glowing behind it.
struct CoverPicture: Equatable {
    let title: String
    let image: UIImage?
    let url: URL?

    /// The art alone, at the size a cover in a grid loads, so it's the same picture from memory.
    var art: CoverArt { CoverArt(title: title, image: image, url: url, words: false) }
}

/// A book mirrored in the glass board under it: its cover again, upside down, behind the label,
/// which lets a little of it through (ShelfLook.Style.labelColors). `.shelf-reflection` on the website.
struct CoverReflection: View {
    let picture: CoverPicture
    /// The board's height (ShelfFace.height).
    let height: CGFloat

    var body: some View {
        Color.clear
            .overlay(alignment: .top) {
                picture.art
                    .aspectRatio(2.0 / 3.0, contentMode: .fill)
                    .scaleEffect(y: -1)
            }
            .frame(height: height - 2)
            .clipped()
            .mask(LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom))
            .opacity(0.8)
            .padding(.top, 2)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension View {
    /// What stands in a cover grid: on a thin board, leaves room for the board under it, and
    /// mirrors the book there on a shelf that does (glass). A board with labels is as tall as them.
    @ViewBuilder
    func stands(on face: ShelfFace?, mirroring picture: CoverPicture? = nil) -> some View {
        if let face, face.edge.isThin {
            VStack(spacing: 0) {
                self
                Color.clear.frame(height: face.height + 2).mirrors(picture, in: face)
            }
        } else {
            self
        }
    }

    /// On a book's label: mirrors the book in its board, on a shelf that does (glass).
    func mirrors(_ picture: CoverPicture?, in face: ShelfFace) -> some View {
        background(alignment: .top) {
            if face.mirrors, let picture { CoverReflection(picture: picture, height: face.height) }
        }
    }
}

/// The books being read glow in their own colors: each one's cover again, blurred, behind it.
/// Drawn by the grid, behind every tile and over the shelf's back, so no glow lies on another
/// book or on a label. A soft rim of light that stays in the gap beside the book. The art is
/// rounded and fades out toward its foot before the blur, and nothing clips the light after it,
/// so it has no corners and never ends in a line at the board. Off and Calm follow Theme > Cover
/// glow (`.book-glow` on the website, with the same numbers).
private struct BookGlows: View {
    let tiles: [ShelfTileKey.Tile]
    let proxy: GeometryProxy
    @AppStorage(AppearancePrefs.backdropStyleKey) private var style = "cover"
    @AppStorage(AppearancePrefs.backdropIntensityKey) private var intensity = 100

    /// How far the art reaches past its book before it's blurred.
    private static let spread: CGFloat = 5

    private var strength: Double {
        guard style != "plain" else { return 0 }
        return (style == "calm" ? 0.34 : 0.6) * min(1, Double(intensity) / 100)
    }

    var body: some View {
        let glowing = tiles.compactMap { tile in tile.glow.map { (picture: $0, rect: proxy[tile.bounds]) } }
        if strength > 0 {
            ForEach(glowing.indices, id: \.self) { i in
                let width = glowing[i].rect.width + Self.spread * 2
                let height = glowing[i].rect.width * 1.5 + Self.spread * 2
                Color.clear
                    .frame(width: width, height: height)
                    .overlay { glowing[i].picture.art.frame(width: width, height: height) }
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .mask(LinearGradient(stops: [.init(color: .black, location: 0.45), .init(color: .clear, location: 0.92)], startPoint: .top, endPoint: .bottom))
                    .saturation(1.25)
                    .blur(radius: 12)
                    .opacity(strength)
                    .offset(x: glowing[i].rect.minX - Self.spread, y: glowing[i].rect.minY - Self.spread)
            }
        }
    }
}

/// Where each tile of a cover grid sits, so the grid can draw a board under every row.
struct ShelfTileKey: PreferenceKey {
    struct Tile: Equatable {
        let bounds: Anchor<CGRect>
        /// The height of what stands in the tile, as a share of its width: 1.5 for a cover.
        let stand: CGFloat
        /// The cover that glows behind what stands there: a book being read.
        var glow: CoverPicture? = nil
        /// How much of that space a book or stack fills, from its bottom left corner, for the soft
        /// shade behind it. Nil for a keepsake, whose shade follows its drawing (`shelfShade`).
        var shade: CGSize? = CGSize(width: 1, height: 1)
    }

    static let defaultValue: [Tile] = []

    static func reduce(value: inout [Tile], nextValue: () -> [Tile]) {
        value.append(contentsOf: nextValue())
    }
}

extension View {
    /// Marks a tile of a cover grid: what stands in it is `stand` times as tall as the tile is wide.
    func shelfTile(stand: CGFloat = 1.5, glow: CoverPicture? = nil, shade: CGSize? = CGSize(width: 1, height: 1)) -> some View {
        anchorPreference(key: ShelfTileKey.self, value: .bounds) { [ShelfTileKey.Tile(bounds: $0, stand: stand, glow: glow, shade: shade)] }
    }
}

/// The boards under a cover grid: one per row, right under what stands there, running the
/// grid's whole width and a little past it. With a back, it goes behind everything: a soft shade
/// around each cover, or a panel from a little above the first row's tallest tile down to the last
/// board, with no gap between rows; on thin boards each row has a panel of its own, so what's
/// under them stays on the page. Between the two, the glow of the books being read. Without a
/// shelf style only that is drawn.
struct ShelfBoards: View {
    let material: ShelfLook.Material?
    /// How tall each board is (ShelfFace.height).
    let height: CGFloat
    var edge: ShelfLook.Edge = .labels
    let tiles: [ShelfTileKey.Tile]
    var back: ShelfBackPaint? = nil
    /// How far a board reaches past the grid on each side.
    var bleed: CGFloat = 6

    var body: some View {
        GeometryReader { proxy in
            let standing = tiles.map { tile in
                let rect = proxy[tile.bounds]
                return Standing(top: rect.minY, line: rect.minY + rect.width * tile.stand)
            }
            if let shade = back?.shade {
                CoverShades(covers: tiles.compactMap { tile -> CGRect? in
                    guard let share = tile.shade else { return nil }
                    let rect = proxy[tile.bounds]
                    let tall = rect.width * tile.stand
                    return CGRect(x: rect.minX, y: rect.minY + tall * (1 - share.height), width: rect.width * share.width, height: tall * share.height)
                }, color: shade)
            } else if let back {
                let rows = Self.backs(standing, rise: back.rise, board: height, joined: edge == .labels)
                ForEach(rows, id: \.line) { row in
                    // Behind its board too, so glass shows it.
                    ShelfBackView(paint: back, joined: edge == .labels && row != rows.first)
                        .frame(width: proxy.size.width + bleed * 2, height: row.line - row.top + height)
                        .offset(x: -bleed, y: row.top)
                }
            }
            BookGlows(tiles: tiles, proxy: proxy)
            if let material {
                ForEach(Self.rows(standing.map(\.line)), id: \.self) { y in
                    ShelfBoard(material: material, height: height)
                        .frame(width: proxy.size.width + bleed * 2)
                        .offset(x: -bleed, y: y)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Where one tile stands: its top, and the line its board is drawn at.
    struct Standing: Equatable {
        let top: CGFloat
        let line: CGFloat
    }

    /// One back per row, from `rise` above its tallest tile. `joined`: each one after the first
    /// starts at the bottom of the board above instead, so the rows join into one bookcase.
    static func backs(_ tiles: [Standing], rise: CGFloat, board: CGFloat, joined: Bool = true) -> [Standing] {
        grouped(tiles, by: \.line).reduce(into: []) { rows, row in
            let line = row[0].line.rounded()
            let above = joined ? rows.last.map { $0.line + board } : nil
            let top = above ?? (row.map(\.top).min() ?? line) - rise
            rows.append(Standing(top: min(top, line), line: line))
        }
    }

    /// One board per row: the highest line something stands at in it, to the nearest point.
    static func rows(_ lines: [CGFloat]) -> [CGFloat] {
        grouped(lines, by: \.self).map { $0[0].rounded() }
    }

    /// The tiles of each row, top to bottom. A book and a keepsake side by side can stand a
    /// fraction of a point apart, on either side of a rounding: lines this close are one shelf.
    private static func grouped<T>(_ tiles: [T], by line: (T) -> CGFloat) -> [[T]] {
        tiles.sorted { line($0) < line($1) }.reduce(into: []) { rows, tile in
            if let first = rows.last?.first, line(tile) - line(first) <= 2 {
                rows[rows.count - 1].append(tile)
            } else {
                rows.append([tile])
            }
        }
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
    @Environment(\.shelfFace) private var face
    @Environment(\.coverGridColumns) private var columns

    /// How tall its space is, as a share of its width.
    private var stand: CGFloat { CGFloat(ShelfLook.stand(index: index, firstKeepsake: firstKeepsake, keepsakes: all, columns: columns)) }

    var body: some View {
        VStack(spacing: 0) {
            drawing.stands(on: face)
            if let face, face.edge == .labels { ShelfEdgeLabel(label: .keepsake(keepsake), face: face) }
        }
        .contentShape(Rectangle())
        .keepsakeTap(keepsake, onTap: onTap)
        .shelfTile(stand: stand, shade: nil)
    }

    private var drawing: some View {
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
                        KeepsakeView(keepsake: keepsake, decorative: true).frame(width: width, height: width * 1.5).shelfShade()
                    }
                    .position(x: proxy.size.width / 2, y: proxy.size.height - width * 0.75)
                }
            }
    }
}

extension View {
    /// A tap on a keepsake shows it up close, and VoiceOver says what it is. A gesture, not a
    /// Button, so a cover grid's tile stays the grid's own child. Nil: it only stands there.
    func keepsakeTap(_ keepsake: Keepsake, onTap: (() -> Void)?) -> some View {
        onTapGesture { onTap?() }
            .accessibilityElement()
            .accessibilityLabel(keepsake.label)
            .accessibilityHint(onTap == nil ? "" : "Shows it up close")
            .accessibilityAddTraits(onTap == nil ? .isImage : [.isImage, .isButton])
            .accessibilityAction { onTap?() }
    }
}

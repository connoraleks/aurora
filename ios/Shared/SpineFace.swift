import SwiftUI

/// The drawing of a book's spine, shared by the Library's Spines view (SpineView) and the Bookshelf
/// widget (WidgetSpine), so both print a binding the same way. `Spines.layout` says where everything
/// goes; the website draws the same in src/components/spine-shelf.tsx and the .spine rules in
/// globals.css.

extension Spines.Binding {
    /// Printed on a smooth jacket or paperback; the rest are woven cloth or leather.
    var isSmooth: Bool { [.jacket, .block, .stripe].contains(self) }

    /// A paperback is cut square; the others round off at the head.
    var topRadius: CGFloat { self == .stripe ? 1 : 3.2 }

    var shape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: topRadius, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: topRadius, style: .continuous)
    }

    /// The colors its lettering is set in.
    func titleColor(_ paint: Spines.Paint) -> Color { Color(spine: self == .label ? paint.paperInk : paint.ink) }
    func authorColor(_ paint: Spines.Paint) -> Color { Color(spine: self == .jacket ? paint.plateInk : paint.ink) }
}

extension Color {
    /// A spine's "#rrggbb" (Spines.Paint), mixed toward white (above 0) or black (below 0).
    init(spine hex: String, _ mix: Double = 0) {
        let color = SpineColour.RGB(hex: hex) ?? .init(0.5, 0.5, 0.5)
        let mixed = color.mixed(with: mix > 0 ? .init(1, 1, 1) : .init(0, 0, 0), abs(mix))
        self.init(red: mixed.r, green: mixed.g, blue: mixed.b)
    }
}

/// What a binding prints on a spine: gilt rules, blocks of color, raised bands, a pasted label.
struct SpineMarks: View {
    let binding: Spines.Binding
    let marks: [Spines.Mark]
    let paint: Spines.Paint
    /// The shelf's height in points, which every size is a share of.
    let shelf: CGFloat
    /// On a tinted Home Screen every color becomes one, so what lettering stands on turns faint.
    var isTinted = false
    /// Whether a paper label's line goes all the way around, or only across its ends.
    var isFramed = true

    var body: some View {
        Canvas { context, _ in
            for mark in marks { draw(mark, in: &context) }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func draw(_ mark: Spines.Mark, in context: inout GraphicsContext) {
        // Jackets and blocks carry lettering or sit beside it, so they use the readable accent.
        let accent = binding == .jacket || binding == .block ? paint.plate : paint.accent
        var box = CGRect(x: mark.box.x * shelf, y: mark.box.y * shelf, width: mark.box.w * shelf, height: mark.box.h * shelf)
        switch mark.kind {
        case .rule:
            box.size.height = max(0.8, box.height)
            // Gilt catches the light left of center.
            let gilt = Gradient(stops: [
                .init(color: Color(spine: accent, -0.18), location: 0),
                .init(color: Color(spine: accent, 0.34), location: 0.3),
                .init(color: Color(spine: accent), location: 0.58),
                .init(color: Color(spine: accent, -0.2), location: 1),
            ])
            context.fill(Path(box), with: across(gilt, box))
        case .hairline:
            box.size.height = max(0.8, box.height)
            context.fill(Path(box), with: .color(Color(spine: paint.ink).opacity(0.6)))
        case .block, .stripe:
            box.size.width = max(1.6, box.width)
            context.fill(Path(box), with: .color(Color(spine: accent).opacity(isTinted ? 0.3 : 1)))
        case .band:
            let round = Gradient(stops: [
                .init(color: Color(spine: paint.base, 0.26), location: 0),
                .init(color: Color(spine: paint.base, 0.06), location: 0.45),
                .init(color: Color(spine: paint.base, -0.4), location: 1),
            ])
            context.drawLayer { layer in
                layer.addFilter(.shadow(color: .black.opacity(0.45), radius: shelf * 0.006, x: 0, y: shelf * 0.007))
                layer.opacity = isTinted ? 0.3 : 1
                layer.fill(Path(box), with: .linearGradient(round, startPoint: CGPoint(x: box.midX, y: box.minY), endPoint: CGPoint(x: box.midX, y: box.maxY)))
            }
        case .label:
            context.drawLayer { layer in
                layer.addFilter(.shadow(color: .black.opacity(0.55), radius: 0.75, x: 0, y: 0.5))
                layer.opacity = isTinted ? 0.2 : 1
                layer.fill(Path(box), with: .color(Color(spine: paint.paper)))
            }
            let (line, inset) = Spines.labelFrame(shelf: shelf)
            let frame = box.insetBy(dx: inset - line / 2, dy: inset - line / 2)
            let ends = Path { path in
                for y in [frame.minY, frame.maxY] {
                    path.move(to: CGPoint(x: frame.minX, y: y))
                    path.addLine(to: CGPoint(x: frame.maxX, y: y))
                }
            }
            context.stroke(isFramed ? Path(frame) : ends, with: .color(Color(spine: paint.paperInk).opacity(0.45)), lineWidth: line)
        case .diamond:
            context.fill(turned(box), with: .color(Color(spine: accent)))
        case .lozenge:
            let line = max(0.8, shelf * 0.0065)
            context.stroke(turned(box.insetBy(dx: line / 2, dy: line / 2)), with: .color(Color(spine: accent)), lineWidth: line)
        case .dot:
            context.fill(Path(ellipseIn: box), with: .color(Color(spine: accent)))
        }
    }

    private func across(_ gradient: Gradient, _ box: CGRect) -> GraphicsContext.Shading {
        .linearGradient(gradient, startPoint: CGPoint(x: box.minX, y: box.midY), endPoint: CGPoint(x: box.maxX, y: box.midY))
    }

    /// A square standing on its corner.
    private func turned(_ box: CGRect) -> Path {
        let half = box.width / 2 * 2.0.squareRoot()
        return Path { path in
            path.move(to: CGPoint(x: box.midX, y: box.midY - half))
            path.addLine(to: CGPoint(x: box.midX + half, y: box.midY))
            path.addLine(to: CGPoint(x: box.midX, y: box.midY + half))
            path.addLine(to: CGPoint(x: box.midX - half, y: box.midY))
            path.closeSubpath()
        }
    }
}

/// The light on a spine, over everything printed on it: from the upper left, as on a face-out cover.
/// Across: the shade the book before it casts, the joint, the shine of a round back, the far joint.
/// Down: the lit edge at the head, the caps, and a little dark toward the board.
struct SpineLight: View {
    let isSmooth: Bool
    let width: CGFloat
    let height: CGFloat
    /// The shelf's height in points.
    let shelf: CGFloat

    var body: some View {
        let joint = min(0.2, min(3, max(1.2, width * 0.07)) / max(1, width))
        let tall = max(1, height)
        ZStack {
            LinearGradient(stops: [
                .init(color: .white.opacity(0.3), location: 0),
                .init(color: .white.opacity(0.1), location: shelf * 0.008 / tall),
                .init(color: .black.opacity(0.2), location: shelf * 0.014 / tall),
                .init(color: .black.opacity(0), location: shelf * 0.034 / tall),
                .init(color: .black.opacity(0), location: 0.72),
                .init(color: .black.opacity(0.2), location: 1 - shelf * 0.012 / tall),
                .init(color: .black.opacity(0.42), location: 1),
            ], startPoint: .top, endPoint: .bottom)
            LinearGradient(stops: [
                .init(color: .black.opacity(0.42), location: 0),
                .init(color: .black.opacity(0.1), location: joint),
                .init(color: .white.opacity(isSmooth ? 0.1 : 0.2), location: 0.26),
                .init(color: .white.opacity(0.04), location: 0.46),
                .init(color: .black.opacity(0.08), location: 0.7),
                .init(color: .black.opacity(isSmooth ? 0.24 : 0.34), location: 1 - joint),
                .init(color: .black.opacity(0.5), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Lines of lettering centered in their box on a spine: down it (turned a quarter clockwise, read
/// top to bottom, the first line on the right) or level across it.
struct SpineLettering: View {
    let lines: [String]
    let font: Font
    let size: CGFloat
    let tracking: CGFloat
    let upper: Bool
    var across = false
    /// Where it stands, in points from the spine's top left corner.
    let box: CGRect

    var body: some View {
        let length = max(0, across ? box.width : box.height)
        let depth = max(0, across ? box.height : box.width)
        VStack(spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(font)
                    .tracking(tracking)
                    .textCase(upper ? .uppercase : nil)
                    .lineLimit(1)
                    // It's sized to fit from the faces' own letter widths; this only covers a letter
                    // drawn in a stand-in face.
                    .minimumScaleFactor(0.7)
                    .truncationMode(.tail)
                    // Its own height, so a tall face isn't shrunk to the line's.
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: length, height: size * Spines.lineHeight)
            }
        }
        .frame(width: length, height: depth)
        .rotationEffect(.degrees(across ? 0 : 90))
        .frame(width: max(0, box.width), height: max(0, box.height))
        .offset(x: box.minX, y: box.minY)
        .accessibilityHidden(true)
    }
}

extension Spines.Rect {
    /// The box in points, on a shelf this tall.
    func points(_ shelf: CGFloat) -> CGRect { CGRect(x: x * shelf, y: y * shelf, width: w * shelf, height: h * shelf) }
}

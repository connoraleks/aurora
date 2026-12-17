import SwiftUI

/// Someone's bookplate: their frame, ink, drawing and initials, printed the same on every
/// theme. It fills the square it's given; under 40 points a plate with both shows the
/// drawing alone. The website draws the same shapes (src/components/bookplate.tsx).
struct BookplateView: View {
    let plate: Bookplate
    /// Whose it is, for VoiceOver ("Sam's bookplate: cat, initials S R").
    var owner: String? = nil
    /// True when the name beside it already says who this is.
    var decorative = false
    /// Other words for VoiceOver, when the plate isn't a reader's (a club's emblem).
    var label: String? = nil

    var body: some View {
        Canvas { context, size in
            Self.draw(plate, in: &context, side: min(size.width, size.height))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(label ?? BookplateRules.label(plate, owner: owner))
        .accessibilityAddTraits(.isImage)
        .accessibilityHidden(decorative)
    }

    private static func color(_ tone: BookplateRules.Tone, _ plate: Bookplate) -> Color {
        Color(UIColor(hex: tone == .paper ? Bookplate.paperHex : plate.ink.hex))
    }

    /// The drawing's path in its own 24 by 24 box.
    static func path(_ motif: Bookplate.Motif) -> Path {
        var path = Path()
        for step in BookplateRules.steps(motif.path) {
            switch step {
            case .move(let p): path.move(to: p)
            case .line(let p): path.addLine(to: p)
            case .curve(let to, let c1, let c2): path.addCurve(to: to, control1: c1, control2: c2)
            case .close: path.closeSubpath()
            }
        }
        return path
    }

    private static func draw(_ plate: Bookplate, in context: inout GraphicsContext, side: CGFloat) {
        // Everything below is in the plate's 100 by 100 space.
        let unit = side / 100
        for shape in BookplateRules.frame(plate.frame, small: side < BookplateRules.small) {
            let outline: Path
            let fill: BookplateRules.Tone?
            let stroke: BookplateRules.Tone?
            let width: CGFloat
            switch shape {
            case .circle(let cx, let cy, let r, let f, let s, let w):
                outline = Path(ellipseIn: CGRect(x: (cx - r) * unit, y: (cy - r) * unit, width: r * 2 * unit, height: r * 2 * unit))
                (fill, stroke, width) = (f, s, w)
            case .rect(let x, let y, let w, let h, let rx, let f, let s, let lineWidth):
                outline = Path(roundedRect: CGRect(x: x * unit, y: y * unit, width: w * unit, height: h * unit), cornerRadius: rx * unit, style: .circular)
                (fill, stroke, width) = (f, s, lineWidth)
            }
            if let fill { context.fill(outline, with: .color(color(fill, plate))) }
            if let stroke { context.stroke(outline, with: .color(color(stroke, plate)), lineWidth: width * unit) }
        }

        let layout = BookplateRules.layout(plate, size: side)
        let ink = color(BookplateRules.contentTone(plate.frame), plate)
        if let box = layout.motif, let motif = plate.motif {
            let scale = box.size / 24 * unit
            let placed = path(motif).applying(CGAffineTransform(translationX: box.x * unit, y: box.y * unit).scaledBy(x: scale, y: scale))
            context.stroke(placed, with: .color(ink), style: StrokeStyle(lineWidth: box.stroke * scale, lineCap: .round, lineJoin: .round))
        }
        if let box = layout.initials {
            let text = Text(plate.initials)
                .font(Theme.displayFixed(box.size * unit))
                .kerning(box.spacing * unit)
                .foregroundStyle(ink)
            // Kerning also trails the last letter; half of it back keeps the word centered.
            context.draw(text, at: CGPoint(x: (50 + box.spacing / 2) * unit, y: box.y * unit), anchor: .center)
        }
    }
}

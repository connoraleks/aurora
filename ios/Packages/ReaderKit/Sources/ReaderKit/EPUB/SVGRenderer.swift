import CoreGraphics
import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Draws simple SVG images (ornaments, rules, dividers): shapes and paths with solid fills
/// and strokes, groups and transforms. Text, embedded images, `<use>` and gradients aren't
/// drawn; an SVG that needs them returns nil, so the reader shows nothing rather than a
/// half-drawn picture.
public enum SVGRenderer {
    /// The image at `scale` pixels per point, sized in points from the SVG's width and height.
    public static func image(from data: Data, scale: CGFloat = 3) -> PlatformImage? {
        guard let (cgImage, size) = render(data, scale: scale) else { return nil }
        #if canImport(UIKit)
        return UIImage(cgImage: cgImage, scale: scale, orientation: .up)
        #else
        return NSImage(cgImage: cgImage, size: size)
        #endif
    }

    static func looksLikeSVG(_ data: Data) -> Bool {
        let head = String(decoding: data.prefix(1024), as: UTF8.self).lowercased()
        return head.contains("<svg")
    }

    /// A bitmap with rows top-down in premultiplied RGBA, and the size in points.
    static func render(_ data: Data, scale: CGFloat) -> (CGImage, CGSize)? {
        guard let root = try? XMLDocumentParser.parseLenient(data), let svg = root.first(where: { $0.name == "svg" }) else { return nil }
        let viewBox = numbers(svg.attribute("viewBox") ?? "")
        let box = viewBox.count == 4 && viewBox[2] > 0 && viewBox[3] > 0
            ? CGRect(x: viewBox[0], y: viewBox[1], width: viewBox[2], height: viewBox[3]) : nil
        var width = dimension(svg.attribute("width"))
        var height = dimension(svg.attribute("height"))
        if let box {
            if width == nil, height == nil { width = box.width; height = box.height }
            if width == nil, let h = height { width = h * box.width / box.height }
            if height == nil, let w = width { height = w * box.height / box.width }
        }
        let size = CGSize(width: width ?? 300, height: height ?? 150)
        let pixelsWide = Int((size.width * scale).rounded(.up))
        let pixelsHigh = Int((size.height * scale).rounded(.up))
        guard pixelsWide > 0, pixelsHigh > 0, pixelsWide <= 4096, pixelsHigh <= 4096,
              let context = CGContext(data: nil, width: pixelsWide, height: pixelsHigh, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        // SVG's y axis points down.
        context.translateBy(x: 0, y: CGFloat(pixelsHigh))
        context.scaleBy(x: scale, y: -scale)
        if let box {
            let fit = min(size.width / box.width, size.height / box.height)
            context.translateBy(x: (size.width - box.width * fit) / 2, y: (size.height - box.height * fit) / 2)
            context.scaleBy(x: fit, y: fit)
            context.translateBy(x: -box.minX, y: -box.minY)
        }
        var drawer = Drawer(context: context)
        drawer.draw(svg, inherited: Paint())
        guard drawer.supported, let image = context.makeImage() else { return nil }
        return (image, size)
    }

    private static func dimension(_ value: String?) -> CGFloat? {
        guard let value, !value.hasSuffix("%"), let length = CSSLength.parse(value) else { return nil }
        let points = length.points(fontSize: 16, rootFontSize: 16)
        return points > 0 ? CGFloat(points) : nil
    }

    static func numbers(_ text: String) -> [CGFloat] {
        var scanner = NumberScanner(text)
        var result: [CGFloat] = []
        while let n = scanner.number() { result.append(n) }
        return result
    }

    // MARK: - Drawing

    struct Paint {
        var fill: RGBA? = RGBA(r: 0, g: 0, b: 0)
        var stroke: RGBA?
        var strokeWidth: CGFloat = 1
        var evenOdd = false
        var opacity: CGFloat = 1
        var fillOpacity: CGFloat = 1
        var strokeOpacity: CGFloat = 1
        var hidden = false
    }

    private struct Drawer {
        let context: CGContext
        var supported = true

        mutating func draw(children node: XMLNode, paint: Paint) {
            for child in node.elementChildren { draw(child, inherited: paint) }
        }

        mutating func draw(_ node: XMLNode, inherited: Paint) {
            switch node.name {
            case "title", "desc", "metadata", "defs", "style":
                return
            case "text", "image", "use", "foreignobject", "pattern", "lineargradient", "radialgradient", "mask", "clippath", "filter":
                supported = false
                return
            default:
                break
            }
            var paint = inherited
            paint.opacity = 1
            guard apply(node, to: &paint), !paint.hidden else { return }
            context.saveGState()
            defer { context.restoreGState() }
            if let transform = node.attribute("transform") { context.concatenate(SVGRenderer.transform(transform)) }
            if paint.opacity < 1 { context.setAlpha(paint.opacity) }
            switch node.name {
            case "g", "svg", "a", "switch":
                if paint.opacity < 1 { context.beginTransparencyLayer(auxiliaryInfo: nil) }
                draw(children: node, paint: paint)
                if paint.opacity < 1 { context.endTransparencyLayer() }
            default:
                if let path = shape(node) { fillAndStroke(path, paint: paint, strokeOnly: node.name == "line") }
            }
        }

        /// Applies presentation attributes and `style`; false when a paint isn't drawable.
        mutating func apply(_ node: XMLNode, to paint: inout Paint) -> Bool {
            var properties: [(String, String)] = []
            for name in ["fill", "stroke", "stroke-width", "fill-rule", "opacity", "fill-opacity", "stroke-opacity", "display", "visibility"] {
                if let value = node.attribute(name) { properties.append((name, value)) }
            }
            if let style = node.attribute("style") {
                properties += CSSStylesheet.parseDeclarations(style).map { ($0.property, $0.value) }
            }
            for (name, raw) in properties {
                let value = raw.trimmingCharacters(in: .whitespaces).lowercased()
                switch name {
                case "fill", "stroke":
                    if value.hasPrefix("url(") {
                        supported = false
                        return false
                    }
                    let color: RGBA? = value == "none" ? nil : (value == "currentcolor" ? RGBA(r: 0, g: 0, b: 0) : CSSColor.parse(value))
                    if name == "fill" { paint.fill = color } else { paint.stroke = color }
                case "stroke-width":
                    if let w = SVGRenderer.numbers(value).first { paint.strokeWidth = w }
                case "fill-rule":
                    paint.evenOdd = value == "evenodd"
                case "opacity":
                    if let o = SVGRenderer.numbers(value).first { paint.opacity = min(1, max(0, o)) }
                case "fill-opacity":
                    if let o = SVGRenderer.numbers(value).first { paint.fillOpacity = min(1, max(0, o)) }
                case "stroke-opacity":
                    if let o = SVGRenderer.numbers(value).first { paint.strokeOpacity = min(1, max(0, o)) }
                case "display":
                    if value == "none" { paint.hidden = true }
                case "visibility":
                    if value == "hidden" || value == "collapse" { paint.hidden = true }
                default:
                    break
                }
            }
            return true
        }

        func fillAndStroke(_ path: CGPath, paint: Paint, strokeOnly: Bool) {
            if !strokeOnly, let fill = paint.fill, fill.a > 0 {
                context.addPath(path)
                context.setFillColor(red: CGFloat(fill.r), green: CGFloat(fill.g), blue: CGFloat(fill.b), alpha: CGFloat(fill.a) * paint.fillOpacity)
                context.fillPath(using: paint.evenOdd ? .evenOdd : .winding)
            }
            if let stroke = paint.stroke, stroke.a > 0, paint.strokeWidth > 0 {
                context.addPath(path)
                context.setStrokeColor(red: CGFloat(stroke.r), green: CGFloat(stroke.g), blue: CGFloat(stroke.b), alpha: CGFloat(stroke.a) * paint.strokeOpacity)
                context.setLineWidth(paint.strokeWidth)
                context.strokePath()
            }
        }

        func shape(_ node: XMLNode) -> CGPath? {
            func number(_ name: String) -> CGFloat { SVGRenderer.numbers(node.attribute(name) ?? "").first ?? 0 }
            switch node.name {
            case "rect":
                let rect = CGRect(x: number("x"), y: number("y"), width: number("width"), height: number("height"))
                guard rect.width > 0, rect.height > 0 else { return nil }
                var rx = number("rx"), ry = number("ry")
                if rx == 0 { rx = ry }
                if ry == 0 { ry = rx }
                rx = min(rx, rect.width / 2)
                ry = min(ry, rect.height / 2)
                return rx > 0 ? CGPath(roundedRect: rect, cornerWidth: rx, cornerHeight: ry, transform: nil) : CGPath(rect: rect, transform: nil)
            case "circle":
                let r = number("r")
                guard r > 0 else { return nil }
                return CGPath(ellipseIn: CGRect(x: number("cx") - r, y: number("cy") - r, width: r * 2, height: r * 2), transform: nil)
            case "ellipse":
                let rx = number("rx"), ry = number("ry")
                guard rx > 0, ry > 0 else { return nil }
                return CGPath(ellipseIn: CGRect(x: number("cx") - rx, y: number("cy") - ry, width: rx * 2, height: ry * 2), transform: nil)
            case "line":
                let path = CGMutablePath()
                path.move(to: CGPoint(x: number("x1"), y: number("y1")))
                path.addLine(to: CGPoint(x: number("x2"), y: number("y2")))
                return path
            case "polyline", "polygon":
                let values = SVGRenderer.numbers(node.attribute("points") ?? "")
                guard values.count >= 4 else { return nil }
                let path = CGMutablePath()
                path.move(to: CGPoint(x: values[0], y: values[1]))
                var i = 2
                while i + 1 < values.count {
                    path.addLine(to: CGPoint(x: values[i], y: values[i + 1]))
                    i += 2
                }
                if node.name == "polygon" { path.closeSubpath() }
                return path
            case "path":
                return SVGRenderer.path(node.attribute("d") ?? "")
            default:
                return nil
            }
        }
    }

    // MARK: - Path data

    static func path(_ d: String) -> CGPath? {
        var scanner = NumberScanner(d)
        let path = CGMutablePath()
        var current = CGPoint.zero
        var start = CGPoint.zero
        var lastControl: CGPoint?
        var lastQuad: CGPoint?
        var command: Character?

        while true {
            if let c = scanner.command() {
                command = c
            } else if command == nil || scanner.atEnd {
                break
            }
            guard let cmd = command else { break }
            let relative = cmd.isLowercase
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { relative ? CGPoint(x: current.x + x, y: current.y + y) : CGPoint(x: x, y: y) }
            var nextControl: CGPoint?
            var nextQuad: CGPoint?
            switch cmd.lowercased().first! {
            case "m":
                guard let x = scanner.number(), let y = scanner.number() else { return finish(path) }
                current = point(x, y)
                start = current
                path.move(to: current)
                command = relative ? "l" : "L" // further pairs are line-tos
            case "l":
                guard let x = scanner.number(), let y = scanner.number() else { return finish(path) }
                current = point(x, y)
                path.addLine(to: current)
            case "h":
                guard let x = scanner.number() else { return finish(path) }
                current = CGPoint(x: relative ? current.x + x : x, y: current.y)
                path.addLine(to: current)
            case "v":
                guard let y = scanner.number() else { return finish(path) }
                current = CGPoint(x: current.x, y: relative ? current.y + y : y)
                path.addLine(to: current)
            case "c":
                guard let x1 = scanner.number(), let y1 = scanner.number(), let x2 = scanner.number(), let y2 = scanner.number(),
                      let x = scanner.number(), let y = scanner.number() else { return finish(path) }
                let c1 = point(x1, y1), c2 = point(x2, y2)
                current = point(x, y)
                path.addCurve(to: current, control1: c1, control2: c2)
                nextControl = c2
            case "s":
                guard let x2 = scanner.number(), let y2 = scanner.number(), let x = scanner.number(), let y = scanner.number() else { return finish(path) }
                let c1 = lastControl.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                let c2 = point(x2, y2)
                current = point(x, y)
                path.addCurve(to: current, control1: c1, control2: c2)
                nextControl = c2
            case "q":
                guard let x1 = scanner.number(), let y1 = scanner.number(), let x = scanner.number(), let y = scanner.number() else { return finish(path) }
                let c = point(x1, y1)
                current = point(x, y)
                path.addQuadCurve(to: current, control: c)
                nextQuad = c
            case "t":
                guard let x = scanner.number(), let y = scanner.number() else { return finish(path) }
                let c = lastQuad.map { CGPoint(x: 2 * current.x - $0.x, y: 2 * current.y - $0.y) } ?? current
                current = point(x, y)
                path.addQuadCurve(to: current, control: c)
                nextQuad = c
            case "a":
                guard let rx = scanner.number(), let ry = scanner.number(), let angle = scanner.number(),
                      let large = scanner.flag(), let sweep = scanner.flag(),
                      let x = scanner.number(), let y = scanner.number() else { return finish(path) }
                let end = point(x, y)
                addArc(to: path, from: current, to: end, rx: rx, ry: ry, angle: angle, large: large, sweep: sweep)
                current = end
            case "z":
                path.closeSubpath()
                current = start
                command = nil
            default:
                return finish(path)
            }
            lastControl = nextControl
            lastQuad = nextQuad
        }
        return finish(path)
    }

    private static func finish(_ path: CGMutablePath) -> CGPath? {
        path.isEmpty ? nil : path
    }

    /// SVG's endpoint arc, converted to a centre arc (SVG 1.1 appendix F.6.5).
    private static func addArc(to path: CGMutablePath, from p0: CGPoint, to p1: CGPoint, rx: CGFloat, ry: CGFloat, angle: CGFloat, large: Bool, sweep: Bool) {
        var rx = abs(rx), ry = abs(ry)
        guard rx > 0, ry > 0, p0 != p1 else {
            path.addLine(to: p1)
            return
        }
        let phi = angle * .pi / 180
        let cosPhi = cos(phi), sinPhi = sin(phi)
        let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
        let x1 = cosPhi * dx + sinPhi * dy
        let y1 = -sinPhi * dx + cosPhi * dy
        let lambda = (x1 * x1) / (rx * rx) + (y1 * y1) / (ry * ry)
        if lambda > 1 {
            rx *= sqrt(lambda)
            ry *= sqrt(lambda)
        }
        let numerator = rx * rx * ry * ry - rx * rx * y1 * y1 - ry * ry * x1 * x1
        let denominator = rx * rx * y1 * y1 + ry * ry * x1 * x1
        var factor = denominator == 0 ? 0 : sqrt(max(0, numerator / denominator))
        if large == sweep { factor = -factor }
        let cx1 = factor * rx * y1 / ry
        let cy1 = -factor * ry * x1 / rx
        let center = CGPoint(x: cosPhi * cx1 - sinPhi * cy1 + (p0.x + p1.x) / 2, y: sinPhi * cx1 + cosPhi * cy1 + (p0.y + p1.y) / 2)
        func angleOf(_ ux: CGFloat, _ uy: CGFloat) -> CGFloat { atan2(uy, ux) }
        let start = angleOf((x1 - cx1) / rx, (y1 - cy1) / ry)
        var delta = angleOf((-x1 - cx1) / rx, (-y1 - cy1) / ry) - start
        if sweep, delta < 0 { delta += 2 * .pi }
        if !sweep, delta > 0 { delta -= 2 * .pi }
        let transform = CGAffineTransform(translationX: center.x, y: center.y).rotated(by: phi).scaledBy(x: rx, y: ry)
        path.addRelativeArc(center: .zero, radius: 1, startAngle: start, delta: delta, transform: transform)
    }

    // MARK: - Transforms

    static func transform(_ text: String) -> CGAffineTransform {
        var result = CGAffineTransform.identity
        let pattern = try! NSRegularExpression(pattern: "(matrix|translate|scale|rotate|skewX|skewY)\\s*\\(([^)]*)\\)", options: .caseInsensitive)
        let ns = text as NSString
        for match in pattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            let name = ns.substring(with: match.range(at: 1)).lowercased()
            let v = numbers(ns.substring(with: match.range(at: 2)))
            var t = CGAffineTransform.identity
            switch name {
            case "matrix" where v.count == 6: t = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
            case "translate" where !v.isEmpty: t = CGAffineTransform(translationX: v[0], y: v.count > 1 ? v[1] : 0)
            case "scale" where !v.isEmpty: t = CGAffineTransform(scaleX: v[0], y: v.count > 1 ? v[1] : v[0])
            case "rotate" where !v.isEmpty:
                let r = v[0] * .pi / 180
                if v.count == 3 {
                    t = CGAffineTransform(translationX: v[1], y: v[2]).rotated(by: r).translatedBy(x: -v[1], y: -v[2])
                } else {
                    t = CGAffineTransform(rotationAngle: r)
                }
            case "skewx" where !v.isEmpty: t = CGAffineTransform(a: 1, b: 0, c: tan(v[0] * .pi / 180), d: 1, tx: 0, ty: 0)
            case "skewy" where !v.isEmpty: t = CGAffineTransform(a: 1, b: tan(v[0] * .pi / 180), c: 0, d: 1, tx: 0, ty: 0)
            default: break
            }
            // Listed transforms apply right to left: the first is the outermost.
            result = t.concatenating(result)
        }
        return result
    }
}

/// Reads SVG number lists and path data: "M0 30h144v3H0z", "1.5.5", "-1-2", "1e-3".
struct NumberScanner {
    private let chars: [UInt8]
    private var i = 0

    init(_ text: String) {
        chars = Array(text.utf8)
    }

    var atEnd: Bool {
        var j = i
        while j < chars.count, Self.isSeparator(chars[j]) { j += 1 }
        return j >= chars.count
    }

    private static func isSeparator(_ c: UInt8) -> Bool {
        c == 32 || c == 9 || c == 10 || c == 13 || c == 12 || c == 44 // space, tab, newlines, comma
    }

    private mutating func skipSeparators() {
        while i < chars.count, Self.isSeparator(chars[i]) { i += 1 }
    }

    /// The next path command letter, if one comes next.
    mutating func command() -> Character? {
        skipSeparators()
        guard i < chars.count else { return nil }
        let c = chars[i]
        let letters: Set<UInt8> = Set("MmLlHhVvCcSsQqTtAaZz".utf8)
        guard letters.contains(c) else { return nil }
        i += 1
        return Character(UnicodeScalar(c))
    }

    /// An arc flag: a single 0 or 1, which may run into the next number ("a1 1 0 01 5 5").
    mutating func flag() -> Bool? {
        skipSeparators()
        guard i < chars.count, chars[i] == 48 || chars[i] == 49 else { return nil }
        defer { i += 1 }
        return chars[i] == 49
    }

    mutating func number() -> CGFloat? {
        skipSeparators()
        let begin = i
        var j = i
        if j < chars.count, chars[j] == 43 || chars[j] == 45 { j += 1 } // + -
        var digits = false
        while j < chars.count, chars[j] >= 48, chars[j] <= 57 { j += 1; digits = true }
        if j < chars.count, chars[j] == 46 { // .
            j += 1
            while j < chars.count, chars[j] >= 48, chars[j] <= 57 { j += 1; digits = true }
        }
        guard digits else { return nil }
        if j < chars.count, chars[j] == 101 || chars[j] == 69 { // e E
            var k = j + 1
            if k < chars.count, chars[k] == 43 || chars[k] == 45 { k += 1 }
            if k < chars.count, chars[k] >= 48, chars[k] <= 57 {
                while k < chars.count, chars[k] >= 48, chars[k] <= 57 { k += 1 }
                j = k
            }
        }
        i = j
        return Double(String(decoding: chars[begin ..< j], as: UTF8.self)).map { CGFloat($0) }
    }
}

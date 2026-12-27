import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Maps between offsets in the rendered attributed string and the chapter's canonical text.
public struct OffsetMap: Hashable {
    private let rendered: [Int]
    private let canonical: [Int]
    private let lengths: [Int]
    private let renderedLength: Int
    private let canonicalLength: Int

    public init(pairs: [(rendered: Int, canonical: Int, length: Int)], renderedLength: Int? = nil, canonicalLength: Int? = nil) {
        let sorted = pairs.sorted { $0.rendered < $1.rendered }
        rendered = sorted.map(\.rendered)
        canonical = sorted.map(\.canonical)
        lengths = sorted.map(\.length)
        self.renderedLength = renderedLength ?? sorted.last.map { $0.rendered + $0.length } ?? 0
        self.canonicalLength = canonicalLength ?? sorted.last.map { $0.canonical + $0.length } ?? 0
    }

    /// The rendered offset showing canonical offset `c`, or the next shown one if `c` is hidden.
    public func rendered(fromCanonical c: Int) -> Int {
        guard !canonical.isEmpty else { return 0 }
        let i = Self.lastIndex(in: canonical, atMost: c)
        if let i, c < canonical[i] + lengths[i] { return rendered[i] + (c - canonical[i]) }
        let next = (i ?? -1) + 1
        return next < rendered.count ? rendered[next] : renderedLength
    }

    /// The canonical offset of rendered offset `r`, or the next real one if `r` is generated text.
    public func canonical(fromRendered r: Int) -> Int {
        guard !rendered.isEmpty else { return 0 }
        let i = Self.lastIndex(in: rendered, atMost: r)
        if let i, r < rendered[i] + lengths[i] { return canonical[i] + (r - rendered[i]) }
        let next = (i ?? -1) + 1
        return next < canonical.count ? canonical[next] : canonicalLength
    }

    private static func lastIndex(in values: [Int], atMost target: Int) -> Int? {
        var low = 0
        var high = values.count - 1
        var found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if values[mid] <= target {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return found
    }
}

/// A typeset chapter, ready for pagination.
public struct ChapterText {
    public let attributed: NSAttributedString
    public let offsetMap: OffsetMap
    /// Rendered offsets that must start a new page.
    public let pageBreaksBefore: [Int]
    /// Element id -> canonical offset.
    public let anchors: [String: Int]
    public let footnotes: [String: NSAttributedString]
    /// Space above the first line of a page that starts at this rendered offset (the chapter
    /// start or a forced break). TextKit drops paragraph spacing at the top of its text, so
    /// the layout reserves this space itself.
    public var topSpacing: [Int: Double] = [:]
}

/// Turns `ChapterContent` into attributed text in either layout mode.
public struct Typesetter {
    public let style: TextStyle
    public let theme: ReaderTheme
    public let fonts: FontRegistry
    public let images: ImageProvider?

    public init(style: TextStyle, theme: ReaderTheme, fonts: FontRegistry, images: ImageProvider?) {
        self.style = style
        self.theme = theme
        self.fonts = fonts
        self.images = images
    }

    public func typeset(_ content: ChapterContent, contentSize: CGSize) -> ChapterText {
        let main = build(content.blocks, contentSize: contentSize)
        var notes: [String: NSAttributedString] = [:]
        for (id, note) in content.footnotes {
            notes[id] = build(note.blocks, contentSize: contentSize).string
        }
        return ChapterText(
            attributed: main.string,
            offsetMap: OffsetMap(pairs: main.pairs, renderedLength: main.string.length, canonicalLength: content.canonicalLength),
            pageBreaksBefore: main.breaks,
            anchors: content.anchors,
            footnotes: notes,
            topSpacing: main.topSpacing
        )
    }

    private struct Built {
        let string: NSAttributedString
        let pairs: [(rendered: Int, canonical: Int, length: Int)]
        let breaks: [Int]
        let topSpacing: [Int: Double]
    }

    private func build(_ blocks: [Block], contentSize: CGSize) -> Built {
        let out = NSMutableAttributedString()
        var pairs: [(rendered: Int, canonical: Int, length: Int)] = []
        var breaks: [Int] = []
        var topSpacing: [Int: Double] = [:]
        var previous: Block?
        var previousFullPage = false

        for (index, block) in blocks.enumerated() {
            let start = out.length
            let fullPage = isFullPageImage(block, contentSize: contentSize)
            let startsPage = start == 0 || block.breakBefore || previous?.breakAfter == true || fullPage || previousFullPage
            if start > 0, startsPage { breaks.append(start) }
            var paragraph = fitted(paragraphStyle(for: block, previous: previous, fullPage: fullPage), pageHeight: contentSize.height)
            if startsPage, paragraph.paragraphSpacingBefore > 0 {
                topSpacing[start] = Double(paragraph.paragraphSpacingBefore)
                let moved = paragraph.mutableCopy() as! NSMutableParagraphStyle
                moved.paragraphSpacingBefore = 0
                paragraph = moved
            }

            if case .listItem(let marker) = block.kind, !marker.isEmpty {
                let attrs = attributes(for: block.runs.first?.style ?? block.style, block: block, paragraph: paragraph, link: nil, noteRef: false)
                out.append(NSAttributedString(string: marker + "\t", attributes: attrs))
            }
            if block.kind == .rule {
                var attrs = attributes(for: block.style, block: block, paragraph: paragraph, link: nil, noteRef: false)
                attrs[.foregroundColor] = theme.text.mixed(with: theme.background, amount: 0.5).platformColor
                out.append(NSAttributedString(string: "*\u{2003}*\u{2003}*", attributes: attrs))
            }
            for run in block.runs {
                let location = out.length
                if let image = run.image {
                    // An image that can't be drawn shows nothing, not the system's file icon.
                    guard let picture = images?.image(href: image.href) else { continue }
                    let attachment = NSTextAttachment()
                    attachment.image = picture
                    attachment.bounds = CGRect(origin: .zero, size: imageSize(picture.size, ref: image, block: block, contentSize: contentSize, fullPage: fullPage, lineHeightMultiple: paragraph.lineHeightMultiple))
                    let piece = NSMutableAttributedString(attributedString: NSAttributedString(attachment: attachment))
                    piece.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: piece.length))
                    if let link = run.link { piece.addAttribute(.link, value: link, range: NSRange(location: 0, length: piece.length)) }
                    out.append(piece)
                } else {
                    var text = run.text
                    if block.kind == .preformatted { text = text.replacingOccurrences(of: "\n", with: "\u{2028}") }
                    text = transformed(text, run.style.textTransform)
                    let attrs = attributes(for: run.style, block: block, paragraph: paragraph, link: run.link, noteRef: run.isNoteRef)
                    if run.style.smallCaps, let font = attrs[.font] as? PlatformFont, !fonts.hasSmallCaps(font) {
                        out.append(Self.syntheticSmallCaps(text, attributes: attrs, font: font))
                    } else {
                        out.append(NSAttributedString(string: text, attributes: attrs))
                    }
                }
                if !run.isGenerated {
                    pairs.append((rendered: location, canonical: run.canonicalRange.location, length: run.canonicalRange.length))
                }
            }
            if index < blocks.count - 1 {
                let attrs: [NSAttributedString.Key: Any] = out.length > start
                    ? out.attributes(at: out.length - 1, effectiveRange: nil).filter { $0.key != .attachment && $0.key != .link && $0.key != .readerNoteRef }
                    : [.paragraphStyle: paragraph]
                out.append(NSAttributedString(string: "\n", attributes: attrs))
            }
            previous = block
            previousFullPage = fullPage
        }
        return Built(string: out, pairs: pairs, breaks: breaks, topSpacing: topSpacing)
    }

    // MARK: - Paragraphs

    private func headingScale(_ level: Int) -> Double {
        switch level {
        case 1: return 1.6
        case 2: return 1.35
        case 3: return 1.2
        case 4: return 1.1
        default: return 1
        }
    }

    /// Keeps a block's spacing from pushing a single line off the page.
    private func fitted(_ style: NSParagraphStyle, pageHeight: CGFloat) -> NSParagraphStyle {
        let cap = pageHeight * 0.25
        guard style.paragraphSpacingBefore > cap || style.paragraphSpacing > cap else { return style }
        let p = style.mutableCopy() as! NSMutableParagraphStyle
        p.paragraphSpacingBefore = min(p.paragraphSpacingBefore, cap)
        p.paragraphSpacing = min(p.paragraphSpacing, cap)
        return p
    }

    private func paragraphStyle(for block: Block, previous: Block?, fullPage: Bool) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        let s = block.style
        let isHeading: Bool
        if case .heading = block.kind { isHeading = true } else { isHeading = false }
        p.hyphenationFactor = style.hyphenate && block.kind != .preformatted ? 0.9 : 0
        p.headIndent = s.marginLeft
        p.tailIndent = -s.marginRight

        if block.kind == .image || block.kind == .rule {
            p.alignment = .center
            p.firstLineHeadIndent = s.marginLeft
            if fullPage {
                p.paragraphSpacingBefore = 0
                p.paragraphSpacing = 0
            } else if style.mode == .publisher {
                p.paragraphSpacingBefore = max(0, s.marginTop - (previous?.style.marginBottom ?? 0)) * style.sizeScale
                p.paragraphSpacing = s.marginBottom * style.sizeScale
            } else {
                p.paragraphSpacingBefore = 6
                p.paragraphSpacing = 6
            }
            p.lineHeightMultiple = 1
            return p
        }

        switch style.mode {
        case .publisher:
            switch s.textAlign {
            case .start: p.alignment = .natural
            case .center: p.alignment = .center
            case .end: p.alignment = .right
            case .justify: p.alignment = .justified
            }
            if style.justified, s.textAlign == .start { p.alignment = .justified }
            p.firstLineHeadIndent = max(0, s.marginLeft + s.textIndent)
            if s.textIndent < 0 { p.headIndent = s.marginLeft } // hanging indents keep the block's indent
            let previousBottom = previous?.style.marginBottom ?? 0
            p.paragraphSpacingBefore = max(0, s.marginTop - previousBottom) * style.sizeScale
            p.paragraphSpacing = s.marginBottom * style.sizeScale
            p.lineHeightMultiple = s.lineHeight.map { max(0.8, $0 / 1.2) } ?? style.lineHeight
        case .aurora:
            let size = style.baseSize * style.sizeScale
            if isHeading || s.textAlign == .center {
                p.alignment = s.textAlign == .center || isHeading && s.textAlign != .start ? .center : .natural
            } else {
                p.alignment = style.justified ? .justified : .natural
            }
            var indentFirstLine = false
            if block.kind == .paragraph, let previous, previous.kind == .paragraph, !block.breakBefore, s.textAlign != .center {
                indentFirstLine = true
            }
            p.firstLineHeadIndent = s.marginLeft + (indentFirstLine ? size * 1.5 : 0)
            if isHeading {
                p.paragraphSpacingBefore = size * 1.5
                p.paragraphSpacing = size * 0.75
            } else if case .listItem = block.kind {
                p.paragraphSpacingBefore = size * 0.25
            } else if block.kind == .preformatted {
                p.paragraphSpacingBefore = size * 0.5
                p.paragraphSpacing = size * 0.5
            }
            p.lineHeightMultiple = style.lineHeight
        }

        if case .listItem = block.kind {
            let size = style.mode == .aurora ? style.baseSize * style.sizeScale : s.fontSize * style.sizeScale
            p.firstLineHeadIndent = max(0, s.marginLeft - size * 1.5)
            p.tabStops = [NSTextTab(textAlignment: .left, location: s.marginLeft, options: [:])]
            p.defaultTabInterval = size * 2
        }
        return p
    }

    // MARK: - Runs

    private func attributes(for run: ComputedStyle, block: Block, paragraph: NSParagraphStyle, link: String?, noteRef: Bool) -> [NSAttributedString.Key: Any] {
        var attrs: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraph]
        var size: Double
        var weight: Int
        let families: [String]
        switch style.mode {
        case .publisher:
            families = run.fontFamilies
            size = run.fontSize * style.sizeScale
            weight = run.fontWeight
        case .aurora:
            families = [style.fontFamily ?? "serif"]
            size = style.baseSize * style.sizeScale
            if case .heading(let level) = block.kind {
                size *= headingScale(level)
                weight = 700
            } else {
                weight = run.fontWeight >= 600 ? 700 : 400
            }
            if block.kind == .preformatted { size *= 0.9 }
            if run.verticalAlign != .baseline { size *= 0.75 }
        }
        if style.bold { weight = max(weight, 700) }
        let monospace = run.fontFamilies.first?.lowercased() == "monospace"
        let font = fonts.font(
            families: style.mode == .aurora && monospace ? ["monospace"] : families,
            size: size,
            weight: weight,
            italic: run.italic,
            smallCaps: run.smallCaps
        )
        attrs[.font] = font
        if case .heading = block.kind { attrs[.readerHeading] = true }
        switch run.verticalAlign {
        case .sup: attrs[.baselineOffset] = size * 0.33
        case .sub: attrs[.baselineOffset] = -size * 0.2
        case .baseline: break
        }
        attrs[.foregroundColor] = textColor(for: run).platformColor
        if run.underline { attrs[.underlineStyle] = NSUnderlineStyle.single.rawValue }
        if run.strikethrough { attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        if run.letterSpacing != 0, style.mode == .publisher { attrs[.kern] = run.letterSpacing * style.sizeScale }
        if let link {
            attrs[.link] = link
            attrs[.foregroundColor] = theme.link.platformColor
            if noteRef, let hash = link.firstIndex(of: "#") {
                attrs[.readerNoteRef] = String(link[link.index(after: hash)...])
            }
        }
        return attrs
    }

    private func textColor(for run: ComputedStyle) -> RGBA {
        guard style.mode == .publisher, let color = run.color, color.a > 0.1 else { return theme.text }
        // Near-black or near-white grey text is the publisher assuming a page colour; follow the
        // theme instead. Coloured text (a dark red, say) keeps its hue.
        let chroma = max(color.r, color.g, color.b) - min(color.r, color.g, color.b)
        if chroma < 0.12, color.luminance < 0.25 || color.luminance > 0.85 { return theme.text }
        return color.mixed(with: theme.text, amount: 0.3)
    }

    /// Small caps for a font without them: lowercase letters as capitals at 70% size, as
    /// browsers do. Each character keeps its UTF-16 length so offsets still line up.
    static func syntheticSmallCaps(_ text: String, attributes: [NSAttributedString.Key: Any], font: PlatformFont) -> NSAttributedString {
        var smallAttributes = attributes
        smallAttributes[.font] = FontRegistry.resized(font, to: font.pointSize * 0.7)
        let out = NSMutableAttributedString()
        var piece = ""
        var pieceIsSmall = false
        func emit() {
            guard !piece.isEmpty else { return }
            out.append(NSAttributedString(string: piece, attributes: pieceIsSmall ? smallAttributes : attributes))
            piece = ""
        }
        for character in text {
            let original = String(character)
            let upper = original.uppercased()
            let small = character.isLowercase && upper != original && upper.utf16.count == original.utf16.count
            if small != pieceIsSmall {
                emit()
                pieceIsSmall = small
            }
            piece += small ? upper : original
        }
        emit()
        return out
    }

    private func transformed(_ text: String, _ transform: TextTransform) -> String {
        let result: String
        switch transform {
        case .none: return text
        case .uppercase: result = text.uppercased()
        case .lowercase: result = text.lowercased()
        case .capitalize: result = text.capitalized
        }
        // Offsets must keep lining up with the canonical text.
        return result.utf16.count == text.utf16.count ? result : text
    }

    // MARK: - Images

    private func availableWidth(_ block: Block, contentSize: CGSize) -> Double {
        max(40, contentSize.width - block.style.marginLeft - block.style.marginRight)
    }

    private func isFullPageImage(_ block: Block, contentSize: CGSize) -> Bool {
        guard block.kind == .image, let ref = block.runs.first(where: { $0.image != nil })?.image,
              let picture = images?.image(href: ref.href)
        else { return false }
        let natural = picture.size
        guard natural.width > 0, natural.height > 0 else { return false }
        let fitted = natural.height * min(1, availableWidth(block, contentSize: contentSize) / natural.width)
        // A page break before a big image (a cover, a map) makes it a page of its own; a small
        // ornament after a break just opens the chapter.
        return fitted >= contentSize.height * (block.breakBefore ? 0.5 : 0.7)
    }

    private func imageSize(_ natural: CGSize, ref: ImageRef, block: Block, contentSize: CGSize, fullPage: Bool, lineHeightMultiple: CGFloat) -> CGSize {
        guard natural.width > 0, natural.height > 0 else { return .zero }
        let maxWidth = availableWidth(block, contentSize: contentSize)
        var width = natural.width
        var height = natural.height
        if let w = ref.width {
            width = w.points(fontSize: block.style.fontSize, rootFontSize: 16, percentOf: maxWidth)
            height = ref.height?.points(fontSize: block.style.fontSize, rootFontSize: 16, percentOf: contentSize.height) ?? width * natural.height / natural.width
        } else if let h = ref.height {
            height = h.points(fontSize: block.style.fontSize, rootFontSize: 16, percentOf: contentSize.height)
            width = height * natural.width / natural.height
        }
        // The line holding the image is taller than the image by the line-height multiple, and
        // that whole line has to fit on one page.
        let multiple = max(1, Double(lineHeightMultiple))
        let maxHeight = contentSize.height * (fullPage ? 0.9 : 0.7) / multiple
        let scale = min(1, maxWidth / width, maxHeight / height)
        return CGSize(width: (width * scale).rounded(.down), height: (height * scale).rounded(.down))
    }
}

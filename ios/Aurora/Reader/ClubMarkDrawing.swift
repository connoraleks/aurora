import ReaderKit
import UIKit

/// Something clubmates said about a spot in the book, as the pages need it.
struct ClubMarkSpan: Equatable {
    /// The passage.
    let id: UUID
    /// Canonical offsets in the chapter. No length: a chip beside that line, with nothing
    /// underlined (whole pages, a chapter, a spot in the audiobook, words this copy words
    /// differently).
    let range: NSRange
    let chip: ClubMarkChip
}

/// A club mark on one page.
struct PageClubMark: Equatable {
    let id: UUID
    /// Rendered offsets in the chapter's text; no length for a chip on its own.
    let range: NSRange
    let chip: ClubMarkChip
}

/// The small chip in the margin beside a marked spot: a bubble and how many comments, or an
/// emoji and how many reactions. It sits in the page, so page-curl pictures show it.
final class ClubMarkChipView: UIView {
    let id: UUID
    static let height: CGFloat = 30
    private static let minWidth: CGFloat = 38
    private static let pad: CGFloat = 7
    private static let gap: CGFloat = 3
    private let picture = UIImageView()
    private let label = UILabel()
    private let onTap: () -> Void

    /// `onTap` is for VoiceOver; a finger goes through the reader's own tap (a chip can be
    /// smaller than what a finger needs, and sits where a tap turns the page).
    init(mark: PageClubMark, theme: ReaderTheme, onTap: @escaping () -> Void) {
        id = mark.id
        self.onTap = onTap
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.cornerRadius = Self.height / 2
        layer.cornerCurve = .continuous
        // A step up from the page, whatever its colour, and solid: with narrow margins the chip
        // lies over the ends of lines.
        backgroundColor = theme.background.mixed(with: theme.text, amount: 0.13).platformColor
        let ink = theme.text.platformColor
        // It has a margin to fit in, so it doesn't grow with the text size.
        let font = UIFont.systemFont(ofSize: 13, weight: .semibold)
        let count = mark.chip.count > 99 ? "99+" : "\(mark.chip.count)"
        if let emoji = mark.chip.emoji {
            label.text = "\(emoji) \(count)"
        } else {
            picture.image = UIImage(systemName: "bubble.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
            picture.tintColor = ink
            addSubview(picture)
            label.text = count
        }
        label.font = font
        label.textColor = ink
        addSubview(label)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = mark.chip.spoken
        accessibilityHint = "Opens what your club said here"
        frame.size = fittingSize
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func accessibilityActivate() -> Bool {
        onTap()
        return true
    }

    private var pictureSize: CGSize { picture.image?.size ?? .zero }

    private var fittingSize: CGSize {
        let text = label.sizeThatFits(CGSize(width: 100, height: Self.height)).width.rounded(.up)
        let picture = pictureSize.width > 0 ? pictureSize.width + Self.gap : 0
        return CGSize(width: max(Self.minWidth, text + picture + Self.pad * 2), height: Self.height)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let text = label.sizeThatFits(CGSize(width: 100, height: bounds.height))
        let picture = pictureSize
        let whole = text.width + (picture.width > 0 ? picture.width + Self.gap : 0)
        var x = (bounds.width - whole) / 2
        if picture.width > 0 {
            self.picture.frame = CGRect(x: x, y: (bounds.height - picture.height) / 2, width: picture.width, height: picture.height)
            x += picture.width + Self.gap
        }
        label.frame = CGRect(x: x, y: (bounds.height - text.height) / 2, width: text.width.rounded(.up), height: text.height)
    }
}

/// Where a page's chips go.
enum ClubMarkLayout {
    static let edge: CGFloat = 4
    static let between: CGFloat = 4

    /// How far up and down a page `width` wide its chips can go: as far as its text, less the
    /// folded Duo's camera. Text narrow enough to pass the camera starts beside it, but the
    /// chips are at the very edge of the screen, under it.
    static func room(text: CGRect, width: CGFloat, chip: CGFloat, camera: CGRect?) -> ClosedRange<CGFloat> {
        let top = text.minY, foot = max(text.minY, text.maxY)
        guard let camera, camera.minX < width, camera.maxX > width - edge - chip else { return top ... foot }
        if camera.midY < text.midY { return min(foot, max(top, camera.maxY + between)) ... foot }
        return top ... max(top, min(foot, camera.minY - between))
    }

    /// Chips in the right margin, each centered on the lines it's about, moved apart where two
    /// would touch and kept between the top and bottom of the page's text. `centers` is where
    /// each wants to be; answers the same number of middles, in the same order.
    static func spread(_ centers: [CGFloat], height: CGFloat, within range: ClosedRange<CGFloat>) -> [CGFloat] {
        guard !centers.isEmpty else { return [] }
        let order = centers.indices.sorted { centers[$0] < centers[$1] }
        let step = height + between
        let low = range.lowerBound + height / 2
        let high = max(low, range.upperBound - height / 2)
        var placed = centers
        var last = -CGFloat.infinity
        for i in order {
            placed[i] = max(min(max(centers[i], low), high), last + step)
            last = placed[i]
        }
        // The last ones ran off the foot: push back up from there.
        var limit = high
        for i in order.reversed() {
            guard placed[i] > limit else { break }
            placed[i] = limit
            limit -= step
        }
        return placed
    }
}

/// The dotted line under marked words, just under the letters' tails.
enum ClubMarkUnderline {
    static func draw(under rects: [CGRect], colour: UIColor) {
        colour.setStroke()
        for rect in rects {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: rect.minX + 1, y: rect.maxY))
            path.addLine(to: CGPoint(x: rect.maxX - 1, y: rect.maxY))
            path.lineWidth = 2
            path.lineCapStyle = .round
            path.setLineDash([0, 4], count: 2, phase: 0)
            path.stroke()
        }
    }
}

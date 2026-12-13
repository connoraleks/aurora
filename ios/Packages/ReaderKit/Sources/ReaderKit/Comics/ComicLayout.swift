import CoreGraphics
import Foundation

/// How pages are grouped on screen: one at a time, or side by side like an open comic.
public enum ComicLayout {
    /// Groups pages into what's shown together, in reading order. With `twoUp`, facing
    /// pages pair up; a wide page (a two-page spread already) stands alone, and so does
    /// the cover when `coverAlone`, so the pages after it pair the way the print book does.
    public static func spreads(pageCount: Int, twoUp: Bool, coverAlone: Bool = true, widePages: Set<Int> = []) -> [[Int]] {
        guard pageCount > 0 else { return [] }
        guard twoUp else { return (0 ..< pageCount).map { [$0] } }
        var result: [[Int]] = []
        var index = 0
        if coverAlone {
            result.append([0])
            index = 1
        }
        while index < pageCount {
            if widePages.contains(index) || index + 1 >= pageCount || widePages.contains(index + 1) {
                result.append([index])
                index += 1
            } else {
                result.append([index, index + 1])
                index += 2
            }
        }
        return result
    }

    /// The spread that shows `page`.
    public static func spreadIndex(of page: Int, in spreads: [[Int]]) -> Int {
        spreads.firstIndex { $0.contains(page) } ?? max(0, min(spreads.count - 1, page))
    }

    /// Whether a screen this shape shows two pages at a time ("Auto", like Panels): when
    /// it's wider than tall, such as landscape or the unfolded Duo.
    public static func prefersTwoUp(viewSize: CGSize) -> Bool {
        viewSize.width > viewSize.height * 1.05
    }

    /// Reading progress, 0–100, when `page` is showing: reaching the last page is 100.
    public static func percent(page: Int, pageCount: Int) -> Double {
        guard pageCount > 1 else { return pageCount == 1 ? 100 : 0 }
        return min(100, max(0, Double(page) / Double(pageCount - 1) * 100))
    }

    /// The page a percent lands on (the inverse of `percent`).
    public static func page(atPercent percent: Double, pageCount: Int) -> Int {
        guard pageCount > 1 else { return 0 }
        return min(pageCount - 1, max(0, Int((percent / 100 * Double(pageCount - 1)).rounded())))
    }
}

/// Finds the plain margins around a scanned page (white or black), so they can be
/// trimmed and the art fills more of the screen.
public enum ComicBorders {
    /// The part of the image to keep, in unit coordinates (origin top left). The whole
    /// image when there's no clear margin.
    public static func contentRect(of image: CGImage) -> CGRect {
        let full = CGRect(x: 0, y: 0, width: 1, height: 1)
        let side = 200
        let aspect = CGFloat(image.width) / CGFloat(max(1, image.height))
        let width = aspect >= 1 ? side : max(8, Int(CGFloat(side) * aspect))
        let height = aspect >= 1 ? max(8, Int(CGFloat(side) / aspect)) : side
        var pixels = [UInt8](repeating: 0, count: width * height)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return full }
        // Row 0 of the buffer is the top of the image.
        func value(_ x: Int, _ y: Int) -> Int { Int(pixels[y * width + x]) }
        let corners = [value(0, 0), value(width - 1, 0), value(0, height - 1), value(width - 1, height - 1)]
        let background = corners.sorted()[1 ... 2].reduce(0, +) / 2
        // Only near-white or near-black margins count; a coloured edge is part of the art.
        guard background > 225 || background < 30 else { return full }

        func isPlain(_ count: Int, _ sample: (Int) -> Int) -> Bool {
            var off = 0
            for i in 0 ..< count where abs(sample(i) - background) > 28 {
                off += 1
                if off > max(1, count / 100) { return false }
            }
            return true
        }
        let maxTrimX = width / 5
        let maxTrimY = height / 5
        var top = 0
        while top < maxTrimY, isPlain(width, { value($0, top) }) { top += 1 }
        var bottom = 0
        while bottom < maxTrimY, isPlain(width, { value($0, height - 1 - bottom) }) { bottom += 1 }
        var left = 0
        while left < maxTrimX, isPlain(height, { value(left, $0) }) { left += 1 }
        var right = 0
        while right < maxTrimX, isPlain(height, { value(width - 1 - right, $0) }) { right += 1 }

        // Leave a sliver of margin, and skip trims too small to notice.
        let pad = 1
        top = max(0, top - pad); bottom = max(0, bottom - pad); left = max(0, left - pad); right = max(0, right - pad)
        guard top + bottom + left + right > 2 else { return full }
        return CGRect(
            x: CGFloat(left) / CGFloat(width),
            y: CGFloat(top) / CGFloat(height),
            width: CGFloat(width - left - right) / CGFloat(width),
            height: CGFloat(height - top - bottom) / CGFloat(height)
        )
    }
}

/// Vertical scroll ("webtoon") reading: every page at the screen's width, stacked into
/// one long strip. Positions are in the strip's own points, before any zoom.
public struct ComicStripLayout: Equatable, Sendable {
    public let width: CGFloat
    /// Where each page starts, plus the strip's end: `pageCount + 1` values.
    public let tops: [CGFloat]

    /// A typical comic page (height over width), for pages whose size isn't known yet.
    public static let typicalAspect: CGFloat = 1.5

    /// `aspects` is each page's height over its width.
    public init(aspects: [CGFloat], width: CGFloat, gap: CGFloat = 0) {
        self.width = width
        var tops: [CGFloat] = [0]
        tops.reserveCapacity(aspects.count + 1)
        var y: CGFloat = 0
        for (index, aspect) in aspects.enumerated() {
            let usable = aspect.isFinite && aspect > 0 ? aspect : Self.typicalAspect
            // Whole points, so neighbouring pages meet without a hairline between them.
            y += (width * usable).rounded()
            tops.append(y)
            if index < aspects.count - 1 { y += gap }
        }
        self.tops = tops
        self.gap = gap
    }

    private let gap: CGFloat

    public var pageCount: Int { tops.count - 1 }
    public var height: CGFloat { tops.last ?? 0 }

    public func frame(of page: Int) -> CGRect {
        guard page >= 0, page < pageCount else { return .zero }
        let trailingGap = page < pageCount - 1 ? gap : 0
        return CGRect(x: 0, y: tops[page], width: width, height: tops[page + 1] - tops[page] - trailingGap)
    }

    /// The page at `y` (the nearest one when `y` is off either end).
    public func page(at y: CGFloat) -> Int {
        guard pageCount > 0 else { return 0 }
        var low = 0
        var high = pageCount - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if tops[mid] <= y { low = mid } else { high = mid - 1 }
        }
        return low
    }

    /// The pages that touch `top ..< bottom`.
    public func pages(from top: CGFloat, to bottom: CGFloat) -> Range<Int> {
        guard pageCount > 0, bottom > top else { return 0 ..< 0 }
        let first = page(at: max(0, top))
        let last = page(at: min(height - 0.5, max(0, bottom - 0.5)))
        return first ..< (max(first, last) + 1)
    }

    /// A place in the strip that survives a relayout: the page at `y` and how far down it.
    public func position(at y: CGFloat) -> (page: Int, fraction: CGFloat) {
        guard pageCount > 0 else { return (0, 0) }
        let page = page(at: y)
        let span = tops[page + 1] - tops[page]
        guard span > 0 else { return (page, 0) }
        return (page, min(1, max(0, (y - tops[page]) / span)))
    }

    public func offset(page: Int, fraction: CGFloat = 0) -> CGFloat {
        guard pageCount > 0 else { return 0 }
        let page = min(max(0, page), pageCount - 1)
        return tops[page] + (tops[page + 1] - tops[page]) * min(1, max(0, fraction))
    }

    /// The page being read with the screen's top at `top`: the one a quarter of the way
    /// down the screen (so a page opened at its top is that page, and the next one counts
    /// once it has taken over most of the screen), or the last page at the strip's end.
    public func currentPage(top: CGFloat, viewportHeight: CGFloat) -> Int {
        guard pageCount > 0 else { return 0 }
        if top + viewportHeight >= height - 1 { return pageCount - 1 }
        if top <= 0 { return 0 }
        return page(at: top + viewportHeight / 4)
    }

    /// Whether pages this shape are a webtoon's long strips, read by scrolling down:
    /// most of them are at least twice as tall as wide.
    public static func looksLikeWebtoon(sizes: [CGSize]) -> Bool {
        let ratios = sizes.filter { $0.width > 0 && $0.height > 0 }.map { $0.height / $0.width }.sorted()
        guard ratios.count >= 2 else { return false }
        return ratios[ratios.count / 2] >= 2.0
    }
}

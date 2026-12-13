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

import CoreGraphics
import Foundation

/// Finds the panels on a comic page, for reading one panel at a time (guided view).
///
/// It looks for gutters: the plain white (or black) bands between panels. The page is cut
/// along gutters that run all the way across, then each strip is cut the other way, and
/// so on, which also gives the reading order: rows top to bottom, panels along each row.
/// Pages without clear gutters (full-bleed art, splash pages, overlapping panels) come
/// back empty, and the reader shows the whole page instead.
public enum ComicPanels {
    /// The panels in reading order, in unit coordinates (origin top left). Empty when the
    /// page isn't a clear grid of at least two panels.
    public static func detect(in image: CGImage, rightToLeft: Bool = false) -> [CGRect] {
        guard let page = Raster(image) else { return [] }
        var found: [Box] = []
        split(Box(x0: 0, y0: 0, x1: page.width, y1: page.height), in: page, rightToLeft: rightToLeft, depth: 0, into: &found)
        // Small boxes are stray art outside the panels (a figure in the margin, a logo).
        let pageArea = page.width * page.height
        found = found.filter { $0.width * $0.height * 40 >= pageArea }
        // One panel is just the page; dozens means text or noise, not panels; and panels
        // that leave most of the page out mean a text or credits page, not a comic page.
        let covered = found.reduce(0) { $0 + $1.width * $1.height }
        guard found.count >= 2, found.count <= 16, covered * 2 >= pageArea else { return [] }
        let pad = 2
        return found.map { box in
            let x0 = max(0, box.x0 - pad), y0 = max(0, box.y0 - pad)
            let x1 = min(page.width, box.x1 + pad), y1 = min(page.height, box.y1 + pad)
            return CGRect(
                x: CGFloat(x0) / CGFloat(page.width),
                y: CGFloat(y0) / CGFloat(page.height),
                width: CGFloat(x1 - x0) / CGFloat(page.width),
                height: CGFloat(y1 - y0) / CGFloat(page.height)
            )
        }
    }

    /// A rectangle of pixels: `x0 ..< x1`, `y0 ..< y1`.
    private struct Box {
        var x0: Int, y0: Int, x1: Int, y1: Int
        var width: Int { x1 - x0 }
        var height: Int { y1 - y0 }
    }

    private static func split(_ start: Box, in page: Raster, rightToLeft: Bool, depth: Int, into found: inout [Box]) {
        guard let box = page.trimmed(start) else { return }
        if depth < 6 {
            let rows = page.gutters(in: box, acrossRows: true)
            if !rows.isEmpty {
                for band in pieces(of: box.y0 ..< box.y1, cutBy: rows) {
                    split(Box(x0: box.x0, y0: band.lowerBound, x1: box.x1, y1: band.upperBound), in: page, rightToLeft: rightToLeft, depth: depth + 1, into: &found)
                }
                return
            }
            let columns = page.gutters(in: box, acrossRows: false)
            if !columns.isEmpty {
                let strips = pieces(of: box.x0 ..< box.x1, cutBy: columns)
                for strip in rightToLeft ? strips.reversed() : strips {
                    split(Box(x0: strip.lowerBound, y0: box.y0, x1: strip.upperBound, y1: box.y1), in: page, rightToLeft: rightToLeft, depth: depth + 1, into: &found)
                }
                return
            }
        }
        // Too small to be a panel: a caption, a page number, a stray mark.
        guard box.width * 100 >= page.width * 8, box.height * 100 >= page.height * 6 else { return }
        found.append(box)
    }

    /// What's left of `range` once the gutters are cut out.
    private static func pieces(of range: Range<Int>, cutBy gutters: [Range<Int>]) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start = range.lowerBound
        for gutter in gutters {
            if gutter.lowerBound > start { result.append(start ..< gutter.lowerBound) }
            start = gutter.upperBound
        }
        if range.upperBound > start { result.append(start ..< range.upperBound) }
        return result
    }

    /// The page, small and reduced to "is this pixel gutter-coloured or not", with running
    /// totals so any rectangle's ink can be counted at once.
    private struct Raster {
        let width: Int
        let height: Int
        /// `(width + 1) * (height + 1)` running totals of non-background pixels.
        private let totals: [Int32]
        private let minGutter: Int

        init?(_ image: CGImage) {
            guard image.width >= 16, image.height >= 16 else { return nil }
            // Big enough that a scan's gutters (often under 1% of the page's width) survive.
            let longest = 960
            let scale = Double(longest) / Double(max(image.width, image.height))
            let width = max(16, Int((Double(image.width) * scale).rounded()))
            let height = max(16, Int((Double(image.height) * scale).rounded()))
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
            guard drawn else { return nil }

            // The gutter colour is the colour of the page's edge: white or black, or no go.
            var edge: [UInt8] = []
            edge.reserveCapacity(2 * (width + height))
            for x in 0 ..< width {
                edge.append(pixels[x])
                edge.append(pixels[(height - 1) * width + x])
            }
            for y in 0 ..< height {
                edge.append(pixels[y * width])
                edge.append(pixels[y * width + width - 1])
            }
            edge.sort()
            let background = Int(edge[edge.count / 2])
            guard background >= 215 || background <= 40 else { return nil }

            var totals = [Int32](repeating: 0, count: (width + 1) * (height + 1))
            for y in 0 ..< height {
                var row: Int32 = 0
                for x in 0 ..< width {
                    if abs(Int(pixels[y * width + x]) - background) > 32 { row += 1 }
                    totals[(y + 1) * (width + 1) + x + 1] = totals[y * (width + 1) + x + 1] + row
                }
            }
            self.width = width
            self.height = height
            self.totals = totals
            minGutter = max(3, longest / 300)
        }

        /// Non-background pixels in the box.
        func ink(_ box: Box) -> Int {
            let stride = width + 1
            return Int(totals[box.y1 * stride + box.x1] - totals[box.y0 * stride + box.x1] - totals[box.y1 * stride + box.x0] + totals[box.y0 * stride + box.x0])
        }

        /// A line of the box (a row, or a column) that's all gutter, give or take specks.
        private func isBlank(_ box: Box, line: Int, row: Bool) -> Bool {
            let slice = row ? Box(x0: box.x0, y0: line, x1: box.x1, y1: line + 1) : Box(x0: line, y0: box.y0, x1: line + 1, y1: box.y1)
            let length = row ? box.width : box.height
            return ink(slice) * 100 <= length
        }

        /// The box shrunk to its contents; nil when it's all gutter.
        func trimmed(_ start: Box) -> Box? {
            var box = start
            while box.y0 < box.y1, isBlank(box, line: box.y0, row: true) { box.y0 += 1 }
            while box.y1 > box.y0, isBlank(box, line: box.y1 - 1, row: true) { box.y1 -= 1 }
            while box.x0 < box.x1, isBlank(box, line: box.x0, row: false) { box.x0 += 1 }
            while box.x1 > box.x0, isBlank(box, line: box.x1 - 1, row: false) { box.x1 -= 1 }
            return box.width > 0 && box.height > 0 ? box : nil
        }

        /// Runs of blank rows (or columns) inside the box, wide enough to be gutters.
        func gutters(in box: Box, acrossRows: Bool) -> [Range<Int>] {
            let range = acrossRows ? box.y0 ..< box.y1 : box.x0 ..< box.x1
            var result: [Range<Int>] = []
            var runStart: Int?
            for line in range {
                if isBlank(box, line: line, row: acrossRows) {
                    if runStart == nil { runStart = line }
                } else if let start = runStart {
                    if line - start >= minGutter { result.append(start ..< line) }
                    runStart = nil
                }
            }
            return result
        }
    }
}

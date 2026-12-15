import Foundation
import UIKit

/// Whether a bigger picture is the same cover art as a smaller one.
///
/// A book file a reader imported often holds the cover far larger than Open Library's copy
/// (about 500px tall), and a widget tile draws it ~1600px tall. The bigger picture is only
/// used when it IS the same picture: same shape, and the two look alike when both are shrunk
/// to a few pixels. So a reader's chosen edition art is never swapped for a different design.
enum SamePicture {
    /// Bigger, about the same shape (stores trim covers a little differently), and alike when both
    /// are shrunk to 8x12 pixels.
    static func isSame(_ candidate: UIImage, as cover: UIImage) -> Bool {
        let c = candidate.size, o = cover.size
        guard c.height * candidate.scale >= o.height * cover.scale * 1.4, o.width > 0, c.width > 0 else { return false }
        guard abs(c.height / c.width - o.height / o.width) < 0.12 else { return false }
        guard let a = fingerprint(candidate), let b = fingerprint(cover) else { return false }
        return difference(a, b) < 0.12
    }

    /// Mean colour difference (0...1) of two fingerprints.
    static func difference(_ a: [UInt8], _ b: [UInt8]) -> Double {
        guard a.count == b.count, !a.isEmpty else { return 1 }
        let total = zip(a, b).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
        return Double(total) / Double(a.count) / 255
    }

    /// The picture squeezed to 8x12 pixels, as RGB bytes.
    static func fingerprint(_ image: UIImage) -> [UInt8]? {
        guard let cg = image.cgImage else { return nil }
        let w = 8, h = 12
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }
        return pixels.enumerated().filter { $0.offset % 4 != 3 }.map(\.element)
    }
}

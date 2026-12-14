import Foundation
import UIKit

/// Sharper art for a cover that is too small to fill a widget tile.
///
/// Open Library's biggest covers are about 500px tall, and the Cover widget draws the art
/// ~1600px tall, so many books looked soft. Apple Books keeps the same art far larger
/// (The Butcher's Masquerade: 331x500 on Open Library, 1883x3000 on Apple Books), and its public
/// iTunes Search API finds it by title and author with no key.
///
/// The bigger picture is only used when it IS the same picture: same shape, and the two look
/// alike when both are shrunk to a few pixels. So a reader's chosen edition art is never
/// swapped for a different design.
enum AppleArtwork {
    /// Covers shorter than this (in pixels) get a look-up.
    static let smallHeight: CGFloat = 1000

    /// A sharper copy of `cover`, or nil when Apple has none that matches.
    static func sharper(than cover: UIImage, title: String, authors: [String]) async -> UIImage? {
        guard cover.size.height * cover.scale < smallHeight else { return nil }
        for media in ["ebook", "audiobook"] {
            for url in await candidates(title: title, authors: authors, media: media) {
                guard let (data, _) = try? await URLSession.shared.data(from: url),
                      let image = UIImage(data: data) else { continue }
                if isSamePicture(image, as: cover) { return image }
            }
        }
        return nil
    }

    // MARK: Search

    private struct Response: Decodable {
        struct Item: Decodable {
            let trackName: String?
            let collectionName: String?
            let artistName: String?
            let artworkUrl100: String?
        }
        let results: [Item]
    }

    private static func candidates(title: String, authors: [String], media: String) async -> [URL] {
        let author = authors.first ?? ""
        var components = URLComponents(string: "https://itunes.apple.com/search")!
        components.queryItems = [
            .init(name: "term", value: "\(title) \(author)".trimmingCharacters(in: .whitespaces)),
            .init(name: "media", value: media),
            .init(name: "limit", value: "8"),
            .init(name: "country", value: Locale.current.region?.identifier ?? "US"),
        ]
        guard let url = components.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let response = try? JSONDecoder().decode(Response.self, from: data) else { return [] }
        return response.results.compactMap { item in
            guard let name = item.trackName ?? item.collectionName,
                  titleMatches(name, title),
                  authorMatches(item.artistName, authors),
                  let small = item.artworkUrl100 else { return nil }
            return largeArtworkURL(small)
        }
    }

    /// "The Butcher's Masquerade: Dungeon Crawler Carl, Book 5" matches "The Butcher's Masquerade".
    static func titleMatches(_ found: String, _ wanted: String) -> Bool {
        let a = key(found), b = key(wanted)
        guard !a.isEmpty, !b.isEmpty else { return false }
        return a.hasPrefix(b) || b.hasPrefix(a)
    }

    /// Matches on the first author's surname ("Matt Dinniman" in "Matt Dinniman & Jeff Hays").
    static func authorMatches(_ found: String?, _ authors: [String]) -> Bool {
        guard let surname = authors.first?.split(separator: " ").last.map(String.init) else { return true }
        let found = (found ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        return found.contains(surname.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil))
    }

    private static func key(_ text: String) -> String {
        var t = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        if t.hasPrefix("the ") { t.removeFirst(4) } else if t.hasPrefix("a ") { t.removeFirst(2) }
        return String(t.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// Apple's artwork links name their size ("…/100x100bb.jpg"); asking for 2000x2000 returns the
    /// art fitted inside that box, at its own shape.
    static func largeArtworkURL(_ small: String) -> URL? {
        guard let range = small.range(of: #"/\d+x\d+bb\.(jpg|png|webp)$"#, options: .regularExpression) else {
            return URL(string: small)
        }
        return URL(string: small.replacingCharacters(in: range, with: "/2000x2000bb.jpg"))
    }

    // MARK: Same picture?

    /// Bigger, about the same shape (stores trim covers a little differently), and alike when both
    /// are shrunk to 8x12 pixels.
    static func isSamePicture(_ candidate: UIImage, as cover: UIImage) -> Bool {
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

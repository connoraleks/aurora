import ImageIO
import UIKit

/// Remote book covers, downloaded once and decoded at the size they're drawn.
///
/// SwiftUI's AsyncImage keeps nothing in memory and decodes the full image on the main
/// thread, so every scroll or tab switch re-downloaded each cover, flashed the placeholder
/// and decoded 500-1000px JPEGs for 40pt thumbnails. Here covers come from a disk-backed
/// URL cache, are decoded to a thumbnail off the main thread, and stay in a bounded
/// memory cache so a cover seen once draws instantly the next time.
enum CoverImages {
    private static let memory: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    /// The biggest copy of each cover loaded so far, whatever size it was asked at: a stand-in
    /// for a bigger load of the same cover (the reader's full-screen cover starts with the
    /// one Home or the Library already drew). Holds the same images as `memory`, no copies.
    private static let anySize: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.countLimit = 300
        return cache
    }()

    /// The biggest copy of this cover already in memory, at any size, for drawing it at once
    /// while the size wanted loads.
    @MainActor static func cachedAnySize(_ url: URL) -> UIImage? {
        anySize.object(forKey: url.absoluteString as NSString) ?? provisional[url]
    }

    private static func noteAnySize(_ image: UIImage, for url: URL) {
        let key = url.absoluteString as NSString
        if let old = anySize.object(forKey: key), old.size.width * old.scale >= image.size.width * image.scale { return }
        anySize.setObject(image, forKey: key)
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("CoverImages", isDirectory: true)
        config.urlCache = URLCache(memoryCapacity: 4 * 1024 * 1024, diskCapacity: 200 * 1024 * 1024, directory: directory)
        // Cover URLs never change content (a new cover gets a new URL), so a cached copy is
        // always good.
        config.requestCachePolicy = .returnCacheDataElseLoad
        #if DEBUG
        // The showcase harness's made-up covers (`-showcaseCovers`) are served in-process.
        if Showcase.covers { config.protocolClasses = [ShowcaseURLProtocol.self] }
        #endif
        return URLSession(configuration: config)
    }()

    /// Longest side in pixels for a cover drawn `width` points wide (covers are 2:3).
    static func maxPixels(forWidth width: CGFloat?) -> Int {
        guard let width else { return 900 }
        return Int((width * 1.5 * 3).rounded(.up))
    }

    /// Open Library covers are stored at -L (often 1000px+). -M is about 180x270, plenty
    /// for small thumbnails.
    static func sourceURL(_ url: URL, maxPixels: Int) -> URL {
        guard maxPixels <= 280, url.host == "covers.openlibrary.org", url.path.hasSuffix("-L.jpg") else { return url }
        let path = String(url.path.dropLast("-L.jpg".count)) + "-M.jpg"
        var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        components?.path = path
        return components?.url ?? url
    }

    /// Open Library covers load from the website's own copy of the picture
    /// (/covers/ol/<id>-<size>.jpg, src/lib/stored-covers.ts) instead of from Open Library on
    /// every phone. Covers keep their Open Library address everywhere else; anything that
    /// isn't an Open Library cover id comes back unchanged.
    static func storedURL(_ url: URL) -> URL {
        guard url.scheme == "https", url.host == "covers.openlibrary.org", url.path.hasPrefix("/b/id/") else { return url }
        let file = url.lastPathComponent
        guard file.range(of: #"^[0-9]{1,12}-[SML]\.jpg$"#, options: .regularExpression) != nil else { return url }
        return AppConfig.webURL.appending(path: "covers/ol/\(file)")
    }

    /// The picture at `url`, or nil when the request fails or answers with an error page.
    private static func download(_ url: URL) async -> Data? {
        guard let (data, response) = try? await session.data(from: url) else { return nil }
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) { return nil }
        return data
    }

    /// How far a cover load goes beyond the catalog's own copy.
    enum Detail: Sendable {
        /// The catalog's copy, decoded at the size asked for: no lookup for bigger art and no
        /// sharpening. For grids, rows and anywhere else many covers load at once (a Library
        /// of 67 books started 66 lookups and about 39 sharpening passes together).
        case catalog
        /// Big displays (Home's Continue reading cover, the reader's full-screen cover,
        /// widgets): the full-size art when the website knows one, and small art sharpened
        /// on the phone.
        case full
    }

    /// A cover drawn at a stated width is one of a few on screen and gets the full treatment
    /// when it is big enough; one that takes whatever space its grid cell gives it does not.
    static func detail(forWidth width: CGFloat?) -> Detail {
        width == nil ? .catalog : .full
    }

    /// Whether loading this cover asks the website for bigger art first.
    static func usesLargeArt(_ url: URL, maxPixels: Int, detail: Detail) -> Bool {
        detail == .full && LargeCoverArt.wantsLarge(url, maxPixels: maxPixels)
    }

    /// Whether a decoded cover this tall is then sharpened on the phone.
    static func sharpens(pixelHeight: Int, maxPixels: Int, detail: Detail, upscale: Bool = true) -> Bool {
        detail == .full && upscale && CoverUpscaler.shouldUpscale(pixelHeight: pixelHeight, maxPixels: maxPixels)
    }

    /// Each kind of load keeps its own copy in memory, so a caller gets what it asked for.
    private static func key(_ url: URL, _ maxPixels: Int, detail: Detail = .full, upscale: Bool = true) -> NSString {
        let kind = detail == .catalog ? "#catalog" : upscale ? "" : "#plain"
        return "\(url.absoluteString)#\(maxPixels)\(kind)" as NSString
    }

    /// Stand-ins for covers still downloading: the small thumbnail the reader just tapped in
    /// Choose cover art, shown at once until the full-size art arrives.
    @MainActor private static var provisional: [URL: UIImage] = [:]

    /// Shows `image` for `url` everywhere until the real art for it has loaded.
    @MainActor static func seed(_ url: URL, with image: UIImage) {
        provisional[url] = image
    }

    /// Whether the real art for `url` at this size is in memory (not just a stand-in).
    static func isLoaded(_ url: URL, maxPixels: Int, detail: Detail = .full) -> Bool {
        memory.object(forKey: key(url, maxPixels, detail: detail)) != nil
    }

    /// A cover already in memory, for drawing it on the first frame.
    @MainActor static func cached(_ url: URL, maxPixels: Int, detail: Detail = .full) -> UIImage? {
        memory.object(forKey: key(url, maxPixels, detail: detail)) ?? provisional[url]
    }

    /// `upscale: false` leaves a small cover as it is, for callers that try other sources
    /// first and upscale last (the widget: an imported file's or Apple Books' real art wins).
    /// `detail: .catalog` skips both the bigger-art lookup and the sharpening.
    /// `sharpened` keeps the sharpened copies on the phone (tests pass their own).
    static func image(for url: URL, maxPixels: Int, upscale: Bool = true, detail: Detail = .full,
                      sharpened: SharpenedCovers = .shared) async -> UIImage? {
        // Kept apart from the upscaled copies, so each caller gets what it asked for.
        let cacheKey = key(url, maxPixels, detail: detail, upscale: upscale)
        if let hit = memory.object(forKey: cacheKey) { return hit }
        // Big displays get the full-size art for the same cover when there is one.
        var source = sourceURL(url, maxPixels: maxPixels)
        if usesLargeArt(url, maxPixels: maxPixels, detail: detail) {
            source = await LargeCoverArt.shared.url(for: url)
        }
        // Our copy first, then Open Library itself, then the cover as saved.
        var tries: [URL] = []
        for candidate in [storedURL(source), source, storedURL(url), url] where !tries.contains(candidate) { tries.append(candidate) }
        var fetched: Data?
        for candidate in tries {
            fetched = await download(candidate)
            if fetched != nil { break }
        }
        guard let data = fetched else { return nil }
        var image = await Task.detached(priority: .userInitiated) { downsample(data, maxPixels: maxPixels) }.value
        // Still small with nowhere bigger to get it: sharpen it on the phone (iOS 26+).
        if let small = image, let cg = small.cgImage, sharpens(pixelHeight: cg.height, maxPixels: maxPixels, detail: detail, upscale: upscale),
           let big = await sharpened.image(for: url, small: small)
        {
            image = fit(big, maxPixels: maxPixels)
        }
        if let image {
            let cost = Int(image.size.width * image.size.height * image.scale * image.scale * 4)
            memory.setObject(image, forKey: cacheKey, cost: cost)
            noteAnySize(image, for: url)
        }
        return image
    }

    /// `image` shrunk so its longer side is at most `maxPixels` (unchanged when it already fits).
    static func fit(_ image: UIImage, maxPixels: Int) -> UIImage {
        guard let cg = image.cgImage, max(cg.width, cg.height) > maxPixels else { return image }
        let ratio = CGFloat(maxPixels) / CGFloat(max(cg.width, cg.height))
        let size = CGSize(width: (CGFloat(cg.width) * ratio).rounded(), height: (CGFloat(cg.height) * ratio).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
    }

    /// Decodes straight to a thumbnail, never holding the full-size bitmap.
    static func downsample(_ data: Data, maxPixels: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary) else {
            return nil
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}

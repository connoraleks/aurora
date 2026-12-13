import CoreGraphics
import Foundation
import ImageIO

/// An open comic: a zip of page images (CBZ, or a CBR converted at import) or a PDF.
/// Pages come back as `CGImage`s decoded at the size they'll be drawn, so a 4,000-pixel
/// scan doesn't sit in memory at full size. Safe to use from any thread.
public final class ComicDocument: @unchecked Sendable {
    public let url: URL
    public let format: ComicFormat
    /// Zip paths of the pages, in reading order (empty for a PDF).
    public let pagePaths: [String]
    public let pageCount: Int
    public let info: ComicInfo?

    private let zip: ZipContainer?
    private let pdf: CGPDFDocument?
    private let lock = NSLock()
    private var sizes: [Int: CGSize] = [:]

    public static func open(url: URL) throws -> ComicDocument {
        switch ComicFormat.sniff(url) {
        case .zip:
            let zip: ZipContainer
            do { zip = try ZipContainer(url: url) } catch { throw ComicImportError.unreadable }
            let pages = ComicPageOrder.pages(from: zip.paths)
            guard !pages.isEmpty else { throw ComicImportError.noPages }
            let infoPath = zip.paths.first { ($0 as NSString).lastPathComponent.lowercased() == "comicinfo.xml" }
            let info = infoPath.flatMap { try? zip.data(at: $0) }.flatMap(ComicInfo.parse)
            return ComicDocument(url: url, format: .zip, pagePaths: pages, pageCount: pages.count, info: info, zip: zip, pdf: nil)
        case .pdf:
            guard let pdf = CGPDFDocument(url as CFURL) else { throw ComicImportError.unreadable }
            if pdf.isEncrypted, !pdf.unlockWithPassword("") { throw ComicImportError.encrypted }
            guard pdf.numberOfPages > 0 else { throw ComicImportError.noPages }
            return ComicDocument(url: url, format: .pdf, pagePaths: [], pageCount: pdf.numberOfPages, info: nil, zip: nil, pdf: pdf)
        case .rar, nil:
            // RARs are converted to zips when they're imported.
            throw ComicImportError.unreadable
        }
    }

    private init(url: URL, format: ComicFormat, pagePaths: [String], pageCount: Int, info: ComicInfo?, zip: ZipContainer?, pdf: CGPDFDocument?) {
        self.url = url
        self.format = format
        self.pagePaths = pagePaths
        self.pageCount = pageCount
        self.info = info
        self.zip = zip
        self.pdf = pdf
    }

    /// A stable key for this file (for thumbnails and per-book settings).
    public var bookKey: String {
        let attributes = try? FileManager.default.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        return "comic-\(pageCount)-\(size)"
    }

    /// The page, decoded so its longer side is at most `maxPixels`.
    public func image(at index: Int, maxPixels: Int) -> CGImage? {
        guard index >= 0, index < pageCount else { return nil }
        if let pdf {
            return render(pdf, page: index + 1, maxPixels: maxPixels)
        }
        guard let zip, let data = try? zip.data(at: pagePaths[index]),
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        if let size = Self.pixelSize(source) { remember(size, at: index) }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(64, maxPixels),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// The page's size in pixels (points for a PDF), reading only its header where it can.
    public func pageSize(at index: Int) -> CGSize? {
        guard index >= 0, index < pageCount else { return nil }
        lock.lock()
        let known = sizes[index]
        lock.unlock()
        if let known { return known }
        var size: CGSize?
        if let pdf, let page = pdf.page(at: index + 1) {
            let box = page.getBoxRect(.cropBox)
            let rotated = page.rotationAngle % 180 != 0
            size = rotated ? CGSize(width: box.height, height: box.width) : box.size
        } else if let zip, let data = try? zip.data(at: pagePaths[index]),
                  let source = CGImageSourceCreateWithData(data as CFData, nil) {
            size = Self.pixelSize(source)
        }
        if let size { remember(size, at: index) }
        return size
    }

    /// Which pages are wider than tall: two-page spreads, shown on their own.
    public func widePages() -> Set<Int> {
        var wide = info?.doublePages ?? []
        for index in 0 ..< pageCount {
            if let size = pageSize(at: index), size.width > size.height * 1.15 { wide.insert(index) }
        }
        return wide
    }

    /// Whether this reads as a webtoon (long vertical strips), from a few pages spread
    /// through the file. Skips the cover, which is often a normal page.
    public func looksLikeWebtoon(sampling limit: Int = 6) -> Bool {
        guard pageCount >= 3 else { return false }
        let candidates = Array(1 ..< pageCount)
        let step = max(1, candidates.count / max(1, limit))
        let sample = stride(from: 0, to: candidates.count, by: step).prefix(limit).map { candidates[$0] }
        return ComicStripLayout.looksLikeWebtoon(sizes: sample.compactMap { pageSize(at: $0) })
    }

    private func remember(_ size: CGSize, at index: Int) {
        lock.lock()
        sizes[index] = size
        lock.unlock()
    }

    private static func pixelSize(_ source: CGImageSource) -> CGSize? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let orientation = props[kCGImagePropertyOrientation] as? Int ?? 1
        // EXIF orientations 5-8 turn the image on its side.
        return orientation >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    private func render(_ pdf: CGPDFDocument, page number: Int, maxPixels: Int) -> CGImage? {
        guard let page = pdf.page(at: number) else { return nil }
        let box = page.getBoxRect(.cropBox)
        guard box.width > 0, box.height > 0 else { return nil }
        let rotated = page.rotationAngle % 180 != 0
        let size = rotated ? CGSize(width: box.height, height: box.width) : box.size
        let scale = CGFloat(max(64, maxPixels)) / max(size.width, size.height)
        let width = max(1, Int((size.width * scale).rounded()))
        let height = max(1, Int((size.height * scale).rounded()))
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        // getDrawingTransform never scales up, so draw at the page's own size, scaled.
        context.scaleBy(x: CGFloat(width) / size.width, y: CGFloat(height) / size.height)
        context.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage()
    }
}
